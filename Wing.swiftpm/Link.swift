import Foundation
import Network
import SwiftUI

enum DeskLine {
    static let direct: Set<String> = ["Clear", "Previous", "Next", "Highlight", "Solo", "Blind", "Freeze", "Preview", "Align", "Full", "Set"]
    static let names = ["GoBack":"GO_MINUS", "Go":"GO_PLUS", "Sequence":"SEQU", "Previous":"PREV",
                        "Highlight":"HIGH", "Please":"ENTER", ".":"PUNKT", "+":"PLUS", "-":"MINUS"]
    static func key(_ token: String) -> String {
        return names[token] ?? token.uppercased()
    }

    static let cycles = [
        "Assign":["Assign","Label","Appearance"], "Goto":["Goto","Load"],
        "Group":["Group","World","Filter"], "Fixture":["Fixture","Selection"],
        "Time":["Fade","Delay","Value"], "Cue":["Cue","Part"],
        "Preset":["Preset","Attribute","Gel"], "Exec":["Exec","SpecialMaster"],
        "Select":["Select","SelFix"], "Temp":["Temp","Toggle"],
        "Page":["Page","ChannelPage","FaderPage","ButtonPage"],
        "Channel":["Channel","Dmx","DmxUniverse"], "On":["On","Call"],
        "If":["IfOutput","IfActive","IfProg","If"], "Learn":["Learn","Rate1"]
    ]
    static func preview(_ token: String, _ line: String) -> String {
        if token == "Please" || token == "Esc" || token == "Clear" { return "" }
        if line.isEmpty && direct.contains(token) { return "" }
        let last = line.split(separator: " ").last.map(String.init) ?? ""
        let prefix = String(line.dropLast(last.count))
        if last == token {
            if token == "At" { return prefix + "At 100" }
            if token == "." { return prefix + "At 0" }
            if token == "+" || token == "-" { return prefix + "At " + token + " 10" }
        }
        if let cycle = cycles[token] {
            if let i = cycle.firstIndex(of: last == "Executor" ? "Exec" : last) {
                return prefix + cycle[(i + 1) % cycle.count]
            }
            return appending(cycle[0], to: line)
        }
        return appending(token, to: line)
    }

    static let number = #"[0-9]{1,5}(?:\.[0-9]{1,5}){0,2}"#
    static let object = "(?:Group|Preset|Exec|Executor|Sequence|Cue|Effect|View)"
    static func editor(_ line: String) -> Bool {
        line.range(of: "^(?:Label (?:\(object)|Fixture|Channel|Macro)|Appearance (?:\(object)|Macro)) \(number)$", options: .regularExpression) != nil
    }
    static func validName(_ name: String) -> Bool {
        name.range(of: #"^[\p{L}\p{N}_ .()+’'-]{1,48}\z"#, options: .regularExpression) != nil
            && !name.trimmingCharacters(in: .whitespaces).isEmpty
    }
    static func isEdit(_ line: String) -> Bool {
        ["Store","Update","Delete","Macro","Copy","Move","Assign","Label","Appearance"].contains(line.components(separatedBy: " ")[0])
    }
    static func validEdit(_ line: String) -> Bool {
        let n = number, obj = object
        let pattern = "^(?:(?:Store|Update|Delete) \(obj) \(n)|Update|Macro \(n)|Assign (?:Exec|Executor) \(n)|(?:Assign|Copy|Move) \(obj) \(n) At (?:\(obj) )?\(n))$"
        return line.range(of: pattern, options: .regularExpression) != nil
    }
    static func targeting(_ kind: String, _ id: String, after line: String) -> String {
        let last = line.split(separator: " ").last.map(String.init)
        let hasKind = last == kind || (kind == "Exec" && last == "Executor")
        let needsAt = ["Assign","Copy","Move"].contains(line.components(separatedBy: " ")[0])
            && line.last?.isNumber == true && !line.contains(" At ")
        return line + (needsAt ? " At" : "") + (hasKind ? "" : " " + kind) + " " + id
    }
    static func appending(_ token: String, to line: String) -> String {
        if token == "Esc" { return "" }
        if token == "⌫" {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.last?.isLetter == true {
                return text.split(separator: " ").dropLast().joined(separator: " ")
            }
            return String(text.dropLast()).trimmingCharacters(in: .whitespaces)
        }
        let join = (token.first?.isNumber == true || token == ".")
            && (line.last?.isNumber == true || line.last == ".")
        let updated = line + (line.isEmpty || join ? "" : " ") + token
        return updated.count <= 120 ? updated : line
    }
}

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

    static func steps(_ distance: Double, fine: Bool) -> Double {
        fine ? distance / 5 : distance
    }

    func accepts(_ value: String, group: String) -> Bool {
        guard token.range(of: #"^[a-zA-Z0-9_][a-zA-Z0-9_ .-]{0,62}\z"#, options: .regularExpression) != nil,
              value.range(of: #"^-?[0-9]{1,5}(?:\.[0-9]{1,3})?\z"#, options: .regularExpression) != nil,
              let number = Double(value), abs(number) <= 65535 else { return false }
        return group != "Dimmer" || (0...100).contains(number)
    }
}

struct Snapshot: Decodable {
    let page, first, count: Int
    let strips: [Strip]
    let group: String?
    let encoders: [EncoderState]?
    let simulated: Bool?
    let followPresets: Bool?
    let directValues: Bool?
    let presetType: Int?
    let layer: String?
    let library: PoolSnapshot?
    let panelVersion, textRevision: Int?
    let keyText: String?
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

struct Assignment: Identifiable {
    let page: Int
    let index: Int
    var key: Int?
    var function: String?
    var id: String { "\(page + 1).\(index + 1)" }
    static let buttons = ["Go", "GoBack", "Pause", "Off", "On", "Flash", "Toggle", "Temp", "Load",
                          "Goto", "Top", "Fix", "Learn", "Black", "ToFull", "ToZero", "Empty"]
    static let faders = ["Master", "Rate", "Speed", "Crossfade", "CrossfadeA", "CrossfadeB",
                         "StepFade", "MasterFade", "TempFade", "Empty"]
    static let objects = ["Sequence", "Group", "Effect", "Macro"]
    func command(part: Int, function: String, number: String) -> String? {
        switch part {
        case 0 where Self.objects.contains(function):
            guard number.range(of: #"^[1-9][0-9]{0,4}\z"#, options: .regularExpression) != nil else { return nil }
            return "Assign \(function) \(number) At Executor \(id)"
        case 1...3 where Self.buttons.contains(function):
            return "Assign \(function) ExecButton\(part) \(id)"
        case 4 where Self.faders.contains(function):
            return "Assign \(function) Fader \(id)"
        default: return nil
        }
    }
}

@MainActor
final class Desk: ObservableObject {
    @Published var assignment: Assignment? = nil
    @Published private(set) var bank = Bank()
    @Published private(set) var strips = [Strip]()
    @Published private(set) var status = ""
    @Published private(set) var canDisconnect = false
    @Published private(set) var validated = false
    @Published private(set) var followPresets = false
    @Published private(set) var presetType: Int? = nil
    @Published private(set) var directValues = false
    @Published private(set) var masterRequest: Int? = nil
    @Published var fine = false
    private var pendingMaster: Int?
    private var pauseNotice: Task<Void, Never>?
    @Published private(set) var fresh = false
    private var freshUntil = ContinuousClock.now
    var connectionLabel: String {
        if ready { return modeTitle }
        return status == "En ligne" || status == "Simulation" ? "En pause" : status
    }
    private var simulatedRelay: Bool?
    var modeTitle: String {
        guard ready else { return "Hors ligne" }
        return simulatedRelay == true ? "Simulation" : "onPC"
    }
    @Published private(set) var armed = false
    @Published var line = ""
    @Published var last = ""
    @Published private(set) var encoders = [EncoderState]()
    @Published private(set) var encoderGroup = "Position"
    @Published private(set) var layer = "Value"
    @Published var libraryKind = "group"
    @Published var libraryPage = 0
    @Published var libraryCategory = 2
    @Published var libraryItems = [LibraryItem]()
    @Published var libraryStatus = ""
    private var browsing = false
    static let categories = ["All", "Dimmer", "Position", "Gobo", "Color", "Beam", "Focus", "Control", "Shapers", "Video"]

    func browse(_ kind: String, page: Int, category: Int) {
        guard ready, (0...415).contains(page), Self.categories.indices.contains(category) else { return }
        browsing = true
        libraryKind = kind
        libraryPage = page
        libraryCategory = category
        libraryItems = []
        libraryStatus = "Chargement…"
        subscribeLibrary()
    }

    private func subscribeLibrary() {
        if libraryKind == "preset" {
            if followPresets {
                send("follow", .i(libraryPage))
                return
            }
            // Legacy relays turn an armed browse into a PT command.
            if armed { lock() }
            libraryStatus = "Suivi automatique disponible avec Wing Relay 0.5.2."
        }
        send("browse", .s(libraryKind), .i(libraryPage), .i(libraryCategory))
    }

    func choosePresetType(_ category: Int) {
        guard ready, armed, browsing, libraryKind == "preset",
              Self.categories.indices.contains(category) else { return }
        libraryPage = 0
        libraryItems = []
        libraryStatus = "Chargement…"
        if followPresets {
            send("selectPreset", .i(category))
        } else {
            libraryCategory = category
            send("browse", .s("preset"), .i(0), .i(category))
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
        guard browsing, ready, armed, let item = libraryItems.first(where: { $0.slot == slot }) else { return }
        send("pick", .s(libraryKind), .i(libraryPage), .i(libraryCategory), .i(slot))
        last = "Envoyé · \(libraryKind) \(item.number)"
    }

    func pickNumber(_ number: Int) {
        guard browsing, ready, armed, (1...9999).contains(number),
              libraryKind != "preset" || !followPresets || presetType != nil else { return }
        send("number", .s(libraryKind), .i(libraryPage), .i(libraryCategory), .i(number))
        last = "Envoyé · " + itemKey(number)
    }

    func clearSelection() {
        guard ready, armed else { return }
        send("clearSelection")
    }

    func selectLayer(_ name: String) {
        guard armed, ready else { return }
        turns.removeAll()
        layer = name
        encoders = []
        send("layer", .s(name))
    }
    private var turns = [String: (steps: Int, fine: Bool)]()

    func selectEncoderGroup(_ group: String) {
        guard armed, ready else { return }
        turns.removeAll()
        encoderGroup = group
        layer = "Value"
        encoders = []
        send("selectGroup", .s(group))
    }

    func turn(_ id: Int, steps: Int, fine: Bool) {
        guard ready, armed, steps != 0, let index = encoders.firstIndex(where: { $0.id == id }) else { return }
        let wheel = encoders[index]
        let previous = turns[wheel.token]
        let delta = (previous?.fine == fine ? previous?.steps ?? 0 : 0) + steps
        turns[wheel.token] = (max(-256, min(256, delta)), fine)
    }

    func setValue(_ value: String, for token: String, group: String) {
        guard ready, armed, directValues, group == encoderGroup, line.isEmpty,
              layer == "Value" || layer == "Suivi MA",
              let item = encoders.first(where: { $0.token == token }),
              item.accepts(value, group: group) else { return }
        turns.removeValue(forKey: token)
        send("value", .s(group), .s(token), .s(value))
        last = "Demandé · \(item.name) \(value)"
    }

    func setMaster(_ percent: Int, initial: Bool = false) {
        guard ready, armed, directValues, line.isEmpty, (0...100).contains(percent),
              initial || masterRequest != nil else { return }
        if initial {
            pendingMaster = nil
            send("master", .i(percent))
        } else if masterRequest != percent { pendingMaster = percent }
        masterRequest = percent
    }

    func dimmer(_ number: String) {
        guard ready, armed, line.isEmpty, Self.validDimmer(number) else { return }
        send("command", .s("At " + number))
        last = "Demandé · At " + number
    }

    static func validDimmer(_ number: String) -> Bool {
        guard number.range(of: #"^[0-9]{1,3}(?:\.[0-9]{1,3})?\z"#, options: .regularExpression) != nil,
              let value = Double(number) else { return false }
        return (0...100).contains(value)
    }

    func nudgeDimmer(_ delta: Int) {
        guard ready, armed, line.isEmpty, delta != 0 else { return }
        let line = "At \(delta > 0 ? "+" : "-") \(min(100, abs(delta)))"
        send("command", .s(line))
        last = "Demandé · " + line
    }

    private var assignFunction: String? {
        Assignment.buttons.first { line == "Assign " + $0 }
    }
    var canAssignKey: Bool {
        directValues && (["Assign", "Assign Exec", "Assign Executor"].contains(line) || assignFunction != nil)
    }

    func openAssignment(_ index: Int, key: Int? = nil) {
        guard ready, armed, directValues, bank.indices.contains(index),
              strips.contains(where: { $0.id == index }) else { return }
        let function = assignFunction
        if !line.isEmpty { press("Esc") }
        assignment = Assignment(page: bank.page, index: index, key: key, function: function)
    }

    func resolveAssignment() -> Bool {
        guard directValues, line.range(of: #"^Assign (?:Executor|Exec) [1-9][0-9]{0,2}(?:\.[1-9][0-9]?)?$"#,
                                      options: .regularExpression) != nil else { return false }
        let address = line.split(separator: " ").last!.split(separator: ".").compactMap { Int($0) }
        let page = address.count == 2 ? address[0] - 1 : bank.page
        let index = address.last! - 1
        guard page == bank.page, bank.indices.contains(index), strips.contains(where: { $0.id == index }) else {
            press("Esc")
            last = "Choisis la banque de cet exécuteur"
            return true
        }
        openAssignment(index)
        return true
    }

    func applyAssignment(_ target: Assignment, part: Int, function: String, number: String) {
        guard ready, armed, assignment?.id == target.id, bank.page == target.page,
              strips.contains(where: { $0.id == target.index }),
              let command = target.command(part: part, function: function, number: number) else { return }
        send("program", .s(command))
        last = "Envoyé · " + command
        assignment = nil
    }

    private var socket: NWConnection?
    private var timer: Task<Void, Never>?
    // Kept only in memory. An unauthenticated attempt must never be retried.
    private var target: (endpoint: NWEndpoint, code: String)?
    private var wantsControl = false
    private var textRevision: Int?
    private var lineFeedback: Task<Void, Never>?
    private var lastKeyTime = ContinuousClock.now
    private var localEntry = false
    var usingPanel: Bool { nativeKeys && !localEntry }
    @Published private(set) var nativeKeys = false
    private(set) var panelVersion = 0
    private var suspended = false
    private var inactive = false
    private var retrySeconds = 1
    private var deadline = ContinuousClock.now
    private var held = Set<Int>()
    private var pending = [Int: Double]()
    var connected: Bool { socket != nil }
    var ready: Bool { connected && fresh && !strips.isEmpty && ContinuousClock.now < freshUntil }

    func close(_ message: String = "Déconnecté") {
        wantsControl = false
        target = nil
        canDisconnect = false
        validated = false
        inactive = false
        simulatedRelay = nil
        suspended = false
        retrySeconds = 1
        browsing = false
        stopTransport(message)
    }

    private func stopTransport(_ message: String) {
        fresh = false
        disarm()
        nativeKeys = false
        textRevision = nil
        panelVersion = 0
        socket?.cancel()
        socket = nil
        timer?.cancel()
        timer = nil
        if validated && !suspended {
            deferNotice()
        } else {
            pauseNotice?.cancel()
            pauseNotice = nil
            clearReadings()
            status = message
        }
        line = ""
        last = ""
    }

    private func clearReadings() {
        presetType = nil
        libraryItems = []
        libraryStatus = browsing ? "En attente du relais…" : ""
        layer = "Suivi MA"
        encoders = []
        strips = []
    }

    private func deferNotice() {
        guard pauseNotice == nil else { return }
        pauseNotice = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(1800)) } catch { return }
            guard let self, !self.fresh else { return }
            self.clearReadings()
            self.status = "En attente du relais…"
        }
    }

    func pauseInput() {
        inactive = true
        disarm()
    }

    func suspend() {
        guard !suspended else { return }
        guard canDisconnect else { lock(); return }
        guard validated else { close("Session suspendue"); return }
        suspended = true
        stopTransport("Session suspendue")
    }

    func resume() {
        inactive = false
        guard suspended else { return }
        suspended = false
        openTransport()
    }

    private func interrupted(_ message: String) {
        guard validated else { close(message); return }
        let delay = retrySeconds
        retrySeconds = min(delay * 2, 8)
        stopTransport(message)
        timer = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(delay == 1 ? 250 : delay * 1000)) } catch { return }
            guard !Task.isCancelled else { return }
            self?.openTransport()
        }
    }

    func select(_ next: Bank) {
        fresh = false
        disarm()
        bank = next
        strips = []
        if connected {
            status = "Lecture…"
            deadline = .now + .seconds(3)
            subscribe()
        }
    }

    private func subscribe() {
        send("bank", .i(bank.page), .i(bank.first), .i(bank.count))
    }

    func connect(endpoint: NWEndpoint, code: String) {
        close("Connexion…")
        guard code.utf8.count == 8, code.utf8.allSatisfy({ (48...57).contains($0) }) else {
            status = "IP ou code invalide"
            return
        }
        bank = Bank()
        encoderGroup = "Position"
        libraryCategory = 2
        followPresets = false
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
        if !validated { status = "Connexion…" }
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let link = NWConnection(to: endpoint, using: NWParameters(tls: nil, tcp: tcp))
        socket = link
        deadline = .now + .seconds(8)
        link.start(queue: .main)
        send("hello", .s(target.code))
        subscribe()
        send("group", .s(encoderGroup == "All" ? "Position" : encoderGroup))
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
                if self.fresh && !self.ready {
                    self.fresh = false
                    self.disarm()
                    self.deferNotice()
                }
                if let level = self.pendingMaster, self.armed {
                    self.send("master", .i(level))
                    self.pendingMaster = nil
                }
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
                    // A change of relay mode always needs fresh consent, even after sleep.
                    let simulated = state.simulated == true
                    if let previous = self.simulatedRelay, previous != simulated { self.lock() }
                    self.simulatedRelay = simulated
                    if self.fresh && ContinuousClock.now >= self.freshUntil {
                        self.fresh = false
                        self.disarm()
                    }
                    let firstSnapshot = !self.fresh
                    self.pauseNotice?.cancel()
                    self.pauseNotice = nil
                    self.freshUntil = .now + .milliseconds(800)
                    if firstSnapshot { self.fresh = true }
                    if self.directValues != (state.directValues == true) { self.directValues = state.directValues == true }
                    if !self.validated { self.validated = true }
                    self.retrySeconds = 1
                    self.panelVersion = state.panelVersion ?? 0
                    if self.nativeKeys != (state.keyText != nil) { self.nativeKeys = state.keyText != nil }
                    if let revision = state.textRevision, revision != self.textRevision {
                        self.textRevision = revision
                        if self.armed && !self.localEntry { self.reflect(state.keyText ?? "") }
                    }
                    if self.strips != state.strips { self.strips = state.strips }
                    let status = simulated ? "Simulation" : "En ligne"
                    if self.status != status { self.status = status }
                    self.deadline = .now + .seconds(3)
                    self.reflectPresets(state)
                    if firstSnapshot && self.browsing { self.subscribeLibrary() }
                    if self.browsing, let pool = state.library, pool.kind == self.libraryKind,
                       pool.kind != "preset" || !self.followPresets || self.presetType != nil,
                       pool.page == self.libraryPage, pool.category == self.libraryCategory {
                        if self.libraryItems != pool.items { self.libraryItems = pool.items }
                        if self.libraryStatus != pool.status { self.libraryStatus = pool.status }
                    }
                    if self.wantsControl && !self.armed { self.arm() }
                }
                self.receive(link, size: nil)
            }
        }
    }

    private func reflectPresets(_ state: Snapshot) {
        let supportsFollow = state.followPresets == true
        if followPresets != supportsFollow { followPresets = supportsFollow }
        let category = state.presetType.flatMap { Self.categories.indices.contains($0) ? $0 : nil }
        if presetType != category { presetType = category }
        if supportsFollow && category == nil && browsing && libraryKind == "preset" {
            if !libraryItems.isEmpty { libraryItems = [] }
            if libraryStatus != "En attente du type MA2" { libraryStatus = "En attente du type MA2" }
        }
        let group = category.map { Self.categories[$0] } ?? state.group
        if let group, group != encoderGroup {
            turns.removeAll()
            encoderGroup = group
        }
        if let category, category != libraryCategory, !browsing || libraryKind == "preset" {
            libraryCategory = category
            libraryItems = []
            if browsing { libraryStatus = "Chargement…" }
        }
        if let next = state.layer, layer != next { layer = next }
        let next = state.encoders ?? []
        if encoders != next {
            if encoders.map(\.token) != next.map(\.token) { turns.removeAll() }
            encoders = next
        }
    }

    func lock() {
        wantsControl = false
        disarm()
    }

    private func disarm() {
        assignment = nil
        lineFeedback?.cancel()
        line = ""
        localEntry = false
        if armed { send("arm", .i(0)) }
        for token in held {
            send("key", .i(bank.page), .i(token / 3), .i(token % 3), .i(0))
        }
        held.removeAll()
        pending.removeAll()
        pendingMaster = nil
        masterRequest = nil
        turns.removeAll()
        armed = false
    }

    func arm() {
        if ready && !armed && !inactive {
            wantsControl = true
            send("arm", .i(1))
            armed = true
        }
    }

    func move(_ id: Int, to value: Double) {
        guard ready, armed, strips.contains(where: { $0.id == id && $0.level != nil }) else { return }
        pending[id] = value
    }

    func button(_ id: Int, _ key: Int, down: Bool) {
        let token = id * 3 + key
        if down {
            guard armed, ready, held.insert(token).inserted else { return }
        } else if held.remove(token) == nil { return }
        send("key", .i(bank.page), .i(id), .i(key), .i(down ? 1 : 0))
    }

    private func reflect(_ text: String) {
        lineFeedback?.cancel()
        guard text != line else { return }
        // Don't replace a triple-tap prediction with a slower echo of tap one or two.
        let settle = lastKeyTime + .milliseconds(160)
        if ["Assign","Label","Appearance"].contains(line) &&
            ["Assign","Label","Appearance"].contains(text) && ContinuousClock.now < settle {
            lineFeedback = Task { [weak self] in
                do { try await Task.sleep(until: settle, clock: .continuous) } catch { return }
                guard let self, self.armed, self.usingPanel else { return }
                self.line = text
            }
        } else { line = text }
    }

    func editLocally(_ text: String) {
        guard ready, armed else { return }
        lineFeedback?.cancel()
        if nativeKeys && !localEntry { send("press", .s("ESC")) }
        localEntry = !text.isEmpty
        line = text
    }

    func press(_ token: String) {
        guard ready, armed else { return }
        if token == "Please", resolveAssignment() { return }
        if token == "⌫" {
            editLocally(DeskLine.appending(token, to: line))
            return
        }
        if token == "Esc" { localEntry = false }
        if usingPanel {
            lineFeedback?.cancel()
            lastKeyTime = .now
            send("press", .s(DeskLine.key(token)))
            last = "MA2 · " + token
            // Only a preview while waiting for the authoritative MA2 text.
            line = token == "At" && line.split(separator: " ").last == "At" ? "" : DeskLine.preview(token, line)
            return
        }
        if token == "Please" { submit(); return }
        if token == "Clear" && !line.isEmpty { editLocally(""); return }
        let next = DeskLine.preview(token, line)
        line = next
        if DeskLine.direct.contains(token) || ["At 100", "At 0", "At + 10", "At - 10"].contains(next) ||
            next.hasSuffix(" At 100") {
            if line.isEmpty { line = token }
            submit()
        }
    }

    func submit(program: Bool = false) {
        let command = line.trimmingCharacters(in: .whitespaces)
        guard ready, armed, !command.isEmpty, command.count <= 120 else { return }
        send(program ? "program" : "command", .s(command))
        last = "Envoyé · " + command
        localEntry = false
        line = ""
    }
}
