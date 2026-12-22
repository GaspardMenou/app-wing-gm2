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
}

@MainActor
final class Desk: ObservableObject {
    @Published private(set) var bank = Bank()
    @Published private(set) var strips = (0..<6).map(Strip.demo)
    @Published private(set) var status = "Démo"
    @Published private(set) var demo = true
    @Published private(set) var armed = true
    @Published var line = ""
    @Published var last = ""
    @Published private(set) var encoders = EncoderState.sample("Position")
    @Published private(set) var encoderGroup = "Position"
    private var simulatedWheels = [String: [EncoderState]]()
    private var turns = [String: (steps: Int, fine: Bool)]()

    func selectEncoderGroup(_ group: String) {
        turns.removeAll()
        encoderGroup = group
        encoders = demo ? (simulatedWheels[group] ?? EncoderState.sample(group)) : []
        if connected { send("group", .s(group)) }
    }

    func turn(_ id: Int, steps: Int, fine: Bool) {
        guard ready, armed, steps != 0, let index = encoders.firstIndex(where: { $0.id == id }) else { return }
        let wheel = encoders[index]
        if demo {
            let old = Double(wheel.value.dropLast()) ?? 50
            let new = min(100, max(0, old + Double(steps) * (fine ? 0.04 : 0.4)))
            encoders[index].value = String(format: "%.2f%%", new)
            simulatedWheels[encoderGroup] = encoders
        } else {
            let previous = turns[wheel.token]
            let delta = (previous?.fine == fine ? previous?.steps ?? 0 : 0) + steps
            turns[wheel.token] = (max(-256, min(256, delta)), fine)
        }
    }
    private var socket: NWConnection?
    private var timer: Task<Void, Never>?
    private var deadline = ContinuousClock.now
    private var held = Set<Int>()
    private var pending = [Int: Double]()
    private var simulated = [Int: Strip]()
    var connected: Bool { socket != nil }
    var ready: Bool { demo || (connected && !strips.isEmpty && ContinuousClock.now < deadline) }

    func close(_ message: String = "Déconnecté") {
        lock()
        socket?.cancel()
        socket = nil
        timer?.cancel()
        timer = nil
        demo = false
        encoders = []
        strips = []
        status = message
        line = ""
        last = ""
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
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let link = NWConnection(to: endpoint, using: NWParameters(tls: nil, tcp: tcp))
        socket = link
        deadline = .now + .seconds(8)
        link.start(queue: .main)
        send("hello", .s(code))
        subscribe()
        send("group", .s(encoderGroup))
        receive(link, size: nil)
        timer = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(32)) } catch { return }
                guard let self, self.socket === link else { return }
                if ContinuousClock.now >= self.deadline {
                    self.close("Retour perdu")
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
                    self.close("Relais indisponible")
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
                    self.close(String(decoding: failure, as: UTF8.self))
                    return
                }
                if let body = OSC.string(data, path: "state"),
                   let state = try? JSONDecoder().decode(Snapshot.self, from: body),
                   self.bank == Bank(page: state.page, first: state.first, count: state.count),
                   !state.strips.isEmpty,
                   state.strips.allSatisfy({ self.bank.indices.contains($0.id) && $0.keys.count == 3 }) {
                    if self.strips != state.strips { self.strips = state.strips }
                    let status = state.simulated == true ? "Test réseau" : "En ligne"
                    if self.status != status { self.status = status }
                    if state.group == self.encoderGroup, let encoders = state.encoders, self.encoders != encoders {
                        self.encoders = encoders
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

    func submit() {
        let command = line.trimmingCharacters(in: .whitespaces)
        guard ready, armed, !command.isEmpty, command.count <= 120 else { return }
        if !demo { send("command", .s(command)) }
        last = (demo ? "Simulation · " : "Envoyé · ") + command
        line = ""
    }
}
