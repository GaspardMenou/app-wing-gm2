import Foundation
import Network
import SwiftUI

enum OSC {
    enum Arg {
        case i(Int), f(Double), s(String)
    }

    static func word(_ bits: UInt32) -> Data {
        withUnsafeBytes(of: bits.bigEndian) { Data($0) }
    }

    static func padded(_ string: String) -> Data {
        let bytes = Data(string.utf8)
        return bytes + Data(repeating: 0, count: 4 - bytes.count % 4)
    }

    static func packet(_ path: String, _ arguments: [Arg]) -> Data {
        var tags = ","
        var payload = Data()
        for arg in arguments {
            switch arg {
            case .i(let n): tags += "i"; payload += word(UInt32(truncatingIfNeeded: n))
            case .f(let v): tags += "f"; payload += word(Float(v).bitPattern)
            case .s(let s): tags += "s"; payload += padded(s)
            }
        }
        let body = padded("/wing/" + path) + padded(tags) + payload
        return word(UInt32(body.count)) + body
    }

    static func string(_ frame: Data, path: String) -> Data? {
        let prefix = padded("/wing/" + path) + padded(",s")
        guard frame.starts(with: prefix) else { return nil }
        return Data(frame.dropFirst(prefix.count).prefix { $0 != 0 })
    }
}

struct EncoderState: Identifiable, Decodable, Equatable {
    let id: Int
    let name: String
    var value: String
    let token: String

    static func sample(_ group: String) -> [EncoderState] {
        let labels = ["Position": ["Pan", "Tilt", "Pan Fine", "Tilt Fine"],
                      "Color": ["Red", "Green", "Blue", "White"], "Dimmer": ["Dimmer"],
                      "Focus": ["Focus", "Zoom"], "Beam": ["Iris", "Frost", "Prism", "Shutter"]]
        let names = labels[group] ?? (1...4).map { "\(group) \($0)" }
        return names.enumerated().map { index, name in
            EncoderState(id: index, name: name, value: "50.00%", token: name)
        }
    }
}

struct Snapshot: Decodable {
    let page, first, count: Int
    let strips: [Strip]
    let group: String?
    let encoders: [EncoderState]?
    let simulated: Bool?
    let layer: String?
    let library: PoolSnapshot?
}

struct LibraryItem: Identifiable, Codable, Equatable {
    let slot: Int
    let number: String
    let name: String
    let selected: Bool
    var id: Int { slot }
}

struct PoolSnapshot: Decodable {
    let kind: String
    let page, category: Int
    let items: [LibraryItem]
    let status: String
}

@MainActor
final class Desk: ObservableObject {
    @Published private(set) var bank = Bank()
    @Published private(set) var strips = (0..<6).map(Strip.demo)
    @Published private(set) var status = "Démo"
    @Published private(set) var canDisconnect = false
    @Published private(set) var demo = true
    @Published private(set) var armed = true
    @Published var line = ""
    @Published var last = ""
    @Published private(set) var encoders = EncoderState.sample("Position")
    @Published private(set) var encoderGroup = "Position"
    @Published private(set) var layer = "Value"
    @Published var libraryKind = "fixture"
    @Published var libraryPage = 0
    @Published var libraryCategory = 2
    @Published var libraryItems = [LibraryItem]()
    @Published var libraryStatus = ""
    private var browsing = false
    private var selection = Set<String>()
    private let categories = ["All", "Dimmer", "Position", "Gobo", "Color", "Beam", "Focus", "Control", "Shapers", "Video"]
    private var wheelKey: String { encoderGroup + "-" + layer }

    func browse(_ kind: String, page: Int, category: Int) {
        guard (0...415).contains(page), categories.indices.contains(category) else { return }
        browsing = true
        libraryKind = kind
        libraryPage = page
        libraryCategory = category
        libraryItems = []
        if demo {
            let names = ["fixture": ["Spot", "Wash", "Beam", "PAR"], "group": ["Face", "Pont", "Sol", "Contre"],
                         "preset": ["Centre", "Jardin", "Cour", "Public"], "effect": ["Cercle", "Vague", "Chase", "Pulse"]]
            libraryStatus = "Démo"
            for slot in 0..<24 {
                let id = page * 24 + slot + 1
                let name = names[kind]?[slot % 4] ?? kind
                libraryItems.append(LibraryItem(slot: slot, number: String(id), name: "\(name) \(id)",
                    selected: selection.contains(itemKey(id))))
            }
        } else {
            libraryStatus = "Chargement…"
            send("browse", .s(kind), .i(page), .i(category))
        }
    }

    private func itemKey(_ id: Int) -> String {
        libraryKind + (libraryKind == "preset" ? "\(libraryCategory)." : " ") + String(id)
    }

    func endBrowsing() {
        browsing = false
        libraryItems = []
        if connected { send("browse") }
    }

    func pick(_ slot: Int) {
        guard ready, armed, let item = libraryItems.first(where: { $0.slot == slot }) else { return }
        if demo { pickNumber(libraryPage * 24 + slot + 1); return }
        send("pick", .s(libraryKind), .i(libraryPage), .i(libraryCategory), .i(slot))
        last = "Envoyé · \(libraryKind) \(item.number)"
    }

    func pickNumber(_ number: Int) {
        guard ready, armed, (1...9999).contains(number) else { return }
        if demo {
            selection.formSymmetricDifference([itemKey(number)])
            if libraryKind == "effect" { selectLayer("EffectSpeed") }
            if libraryKind == "preset", libraryCategory > 0 { selectEncoderGroup(categories[libraryCategory]) }
            browse(libraryKind, page: libraryPage, category: libraryCategory)
            updateDemoWheels()
        } else {
            send("number", .s(libraryKind), .i(libraryPage), .i(libraryCategory), .i(number))
        }
        last = (demo ? "Démo · " : "Envoyé · ") + itemKey(number)
    }

    func clearSelection() {
        guard ready, armed else { return }
        if demo {
            selection.removeAll()
            browse(libraryKind, page: libraryPage, category: libraryCategory)
            updateDemoWheels()
        } else { send("clearSelection") }
    }

    private func updateDemoWheels() {
        let fixtures = selection.filter { $0.hasPrefix("fixture ") }
        if !fixtures.isEmpty, encoderGroup == "Position",
           fixtures.allSatisfy({ (Int($0.dropFirst(8)) ?? 1) % 4 == 0 }) {
            encoders = []
            return
        }
        encoders = simulatedWheels[wheelKey] ?? EncoderState.sample(encoderGroup)
    }

    func selectLayer(_ name: String) {
        guard armed, ready else { return }
        turns.removeAll()
        layer = name
        if demo { updateDemoWheels() }
        else { encoders = []; send("layer", .s(name)) }
    }
    private var simulatedWheels = [String: [EncoderState]]()
    private var turns = [String: (steps: Int, fine: Bool)]()

    func selectEncoderGroup(_ group: String) {
        guard demo || (armed && ready) else { return }
        turns.removeAll()
        encoderGroup = group
        layer = "Value"
        if demo { updateDemoWheels() }
        else { encoders = []; send("selectGroup", .s(group)) }
    }

    func turn(_ id: Int, steps: Int, fine: Bool) {
        guard ready, armed, steps != 0, let index = encoders.firstIndex(where: { $0.id == id }) else { return }
        let wheel = encoders[index]
        if demo {
            let old = Double(wheel.value.dropLast()) ?? 50
            let new = min(100, max(0, old + Double(steps) * (fine ? 0.04 : 0.4)))
            encoders[index].value = String(format: "%.2f%%", new)
            simulatedWheels[wheelKey] = encoders
        } else {
            let previous = turns[wheel.token]
            let delta = (previous?.fine == fine ? previous?.steps ?? 0 : 0) + steps
            turns[wheel.token] = (max(-256, min(256, delta)), fine)
        }
    }
    private var socket: NWConnection?
    private var timer: Task<Void, Never>?
    // Kept only in memory. An unauthenticated attempt must never be retried.
    private var target: (endpoint: NWEndpoint, code: String)?
    private var validated = false
    private var suspended = false
    private var retrySeconds = 1
    private var deadline = ContinuousClock.now
    private var held = Set<Int>()
    private var pending = [Int: Double]()
    private var simulated = [Int: Strip]()
    var connected: Bool { socket != nil }
    var ready: Bool { demo || (connected && !strips.isEmpty && ContinuousClock.now < deadline) }

    func close(_ message: String = "Déconnecté") {
        target = nil
        canDisconnect = false
        validated = false
        suspended = false
        retrySeconds = 1
        browsing = false
        stopTransport(message)
    }

    private func stopTransport(_ message: String) {
        lock()
        socket?.cancel()
        socket = nil
        timer?.cancel()
        timer = nil
        demo = false
        libraryItems = []
        libraryStatus = browsing ? "En attente du relais…" : ""
        layer = "Suivi MA"
        encoders = []
        strips = []
        status = message
        line = ""
        last = ""
    }

    func suspend() {
        guard !suspended else { return }
        guard canDisconnect else { lock(); return }
        guard validated else { close("Session suspendue"); return }
        suspended = true
        stopTransport("Session suspendue")
    }

    func resume() {
        guard suspended else { return }
        suspended = false
        openTransport()
    }

    private func interrupted(_ message: String) {
        guard validated else { close(message); return }
        let delay = retrySeconds
        retrySeconds = min(delay * 2, 8)
        stopTransport("Reconnexion dans \(delay) s…")
        timer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Task.isCancelled else { return }
            self?.openTransport()
        }
    }

    func simulate() {
        close("Démo")
        demo = true
        selectEncoderGroup(encoderGroup)
        select(bank)
        armed = true
    }

    func select(_ next: Bank) {
        lock()
        bank = next
        line = ""
        if demo {
            strips = next.indices.map { simulated[next.page * 100 + $0] ?? Strip.demo($0) }
            armed = true
        } else {
            strips = []
            if connected {
                status = "Lecture…"
                deadline = .now + .seconds(3)
                subscribe()
            }
        }
    }

    private func subscribe() {
        send("bank", .i(bank.page), .i(bank.first), .i(bank.count))
    }

    func connect(endpoint: NWEndpoint, code: String) {
        close("Connexion…")
        guard code.count == 8 else {
            status = "IP ou code invalide"
            return
        }
        target = (endpoint, code)
        canDisconnect = true
        openTransport()
    }

    private func openTransport() {
        guard let target, !suspended, socket == nil else { return }
        var endpoint = target.endpoint
        // A Bonjour interface returned by discovery may no longer exist after sleep.
        if validated, case .service(let name, let type, let domain, _) = endpoint {
            endpoint = .service(name: name, type: type, domain: domain, interface: nil)
        }
        status = validated ? "Reconnexion…" : "Connexion…"
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let link = NWConnection(to: endpoint, using: NWParameters(tls: nil, tcp: tcp))
        socket = link
        deadline = .now + .seconds(8)
        link.start(queue: .main)
        send("hello", .s(target.code))
        subscribe()
        send("group", .s(encoderGroup))
        if browsing { send("browse", .s(libraryKind), .i(libraryPage), .i(libraryCategory)) }
        receive(link, size: nil)
        timer = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(32)) } catch { return }
                guard let self, self.socket === link else { return }
                if ContinuousClock.now >= self.deadline {
                    self.interrupted("Retour perdu")
                    return
                }
                tick += 1
                if tick % 15 == 0 { self.send("ping") }
                for (id, value) in self.pending where self.armed {
                    self.send("fader", .i(self.bank.page), .i(id), .f(value))
                }
                self.pending.removeAll(keepingCapacity: true)
                for (token, turn) in self.turns where self.armed && turn.steps != 0 {
                    self.send("turn", .s(self.encoderGroup), .s(token),
                              .i(turn.steps), .i(turn.fine ? 1 : 0))
                }
                self.turns.removeAll(keepingCapacity: true)
            }
        }
    }

    private func send(_ path: String, _ args: OSC.Arg...) {
        socket?.send(content: OSC.packet(path, args), completion: .contentProcessed { _ in })
    }

    private func receive(_ link: NWConnection, size: Int?) {
        let n = size ?? 4
        link.receive(minimumIncompleteLength: n, maximumLength: n) { [weak self] data, _, _, error in
            Task { @MainActor in
                guard let self, self.socket === link else { return }
                guard error == nil, let data, data.count == n else {
                    self.interrupted("Relais indisponible")
                    return
                }
                if size == nil {
                    let length = data.reduce(0) { ($0 << 8) | Int($1) }
                    guard (4...65536).contains(length), length % 4 == 0 else {
                        self.close("Trame invalide")
                        return
                    }
                    self.receive(link, size: length)
                    return
                }
                if let failure = OSC.string(data, path: "error") {
                    let reason = String(decoding: failure, as: UTF8.self)
                    if reason == "Relais occupé" || reason == "Connexion interrompue · vérifier IP et Web Remote" {
                        self.interrupted(reason)
                    } else {
                        self.close(reason)
                    }
                    return
                }
                if let body = OSC.string(data, path: "state"),
                   let state = try? JSONDecoder().decode(Snapshot.self, from: body),
                   self.bank == Bank(page: state.page, first: state.first, count: state.count),
                   !state.strips.isEmpty,
                   state.strips.allSatisfy({ self.bank.indices.contains($0.id) && $0.keys.count == 3 }) {
                    self.validated = true
                    self.retrySeconds = 1
                    if self.strips != state.strips { self.strips = state.strips }
                    let status = state.simulated == true ? "Test réseau" : "En ligne"
                    if self.status != status { self.status = status }
                    if let group = state.group, group != self.encoderGroup {
                        self.turns.removeAll()
                        self.encoderGroup = group
                    }
                    if let layer = state.layer, layer != self.layer { self.layer = layer }
                    if let encoders = state.encoders, self.encoders != encoders { self.encoders = encoders }
                    if self.browsing, let pool = state.library, pool.kind == self.libraryKind,
                       pool.page == self.libraryPage, pool.category == self.libraryCategory {
                        if self.libraryItems != pool.items { self.libraryItems = pool.items }
                        if self.libraryStatus != pool.status { self.libraryStatus = pool.status }
                    }
                    self.deadline = .now + .milliseconds(800)
                }
                self.receive(link, size: nil)
            }
        }
    }

    func lock() {
        if armed && !demo { send("arm", .i(0)) }
        for token in held {
            send("key", .i(bank.page), .i(token / 3), .i(token % 3), .i(0))
        }
        held.removeAll()
        pending.removeAll()
        turns.removeAll()
        armed = false
    }

    func arm() {
        if ready {
            if !demo { send("arm", .i(1)) }
            armed = true
        }
    }

    func move(_ id: Int, to value: Double) {
        guard ready, armed, let i = strips.firstIndex(where: { $0.id == id }) else { return }
        if demo {
            strips[i].level = value
            simulated[bank.page * 100 + id] = strips[i]
        } else {
            pending[id] = value
        }
    }

    func button(_ id: Int, _ key: Int, down: Bool) {
        let token = id * 3 + key
        if down {
            guard armed, ready, held.insert(token).inserted else { return }
        } else if held.remove(token) == nil { return }
        if demo {
            if let i = strips.firstIndex(where: { $0.id == id }), down {
                strips[i].running = key != 2
                simulated[bank.page * 100 + id] = strips[i]
            }
        } else {
            send("key", .i(bank.page), .i(id), .i(key), .i(down ? 1 : 0))
        }
    }

    func submit(program: Bool = false) {
        let command = line.trimmingCharacters(in: .whitespaces)
        guard ready, armed, !command.isEmpty, command.count <= 120 else { return }
        if !demo { send(program ? "program" : "command", .s(command)) }
        last = (demo ? "Simulation · " : "Envoyé · ") + command
        line = ""
    }
}
