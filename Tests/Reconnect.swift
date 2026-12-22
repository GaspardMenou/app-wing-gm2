// Linux, from the project root (Swift 6):
// { sed '/^import Network/d; /^import SwiftUI/d' Wing.swiftpm/Link.swift; cat Wing.swiftpm/Playback.swift Tests/Reconnect.swift; } | swiftc -frontend -interpret -
#if LOOPBACK
// Tests/loopback.py starts a fresh, isolated Python simulator on this Mac.
@MainActor func checkLoopback() async throws {
    let desk = Desk()
    let port = NWEndpoint.Port(rawValue: UInt16(CommandLine.arguments[1])!)!
    desk.connect(endpoint: .hostPort(host: .ipv4(.loopback), port: port), code: "12345678")
    defer { desk.close() }

    func waitFor(_ step: String, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            if ContinuousClock.now >= deadline { fatalError("Délai dépassé · " + step) }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    try await waitFor("banque initiale") { desk.ready && desk.strips.count == 6 }
    assert(!desk.armed && desk.modeTitle == "Simulation")
    desk.arm()
    desk.move(1, to: 0.75)
    try await waitFor("fader 2") { desk.strips[1].level == 0.75 }
    desk.button(1, 0, down: true)
    try await waitFor("appui") { desk.strips[1].keys[0].active }
    desk.button(1, 0, down: false)
    try await waitFor("relâchement") { !desk.strips[1].keys[0].active }
    desk.browse("group", page: 0, category: 2)
    try await waitFor("grille") { desk.libraryItems.count == 24 }
    desk.pick(0)
    try await waitFor("groupe sélectionné") { desk.libraryItems.first?.selected == true }
    desk.endBrowsing()
    desk.select(Bank(count: 15))
    try await waitFor("Live 15") { desk.strips.count == 15 && desk.armed }
    desk.lock()
    desk.suspend()
    desk.resume()
    try await waitFor("reprise verrouillée") { desk.ready && desk.strips.count == 15 }
    assert(!desk.armed)
    print("Swift ↔ relais simulé · 6 et 15 faders, appui, sélection et reprise verrouillée OK")
}

try await checkLoopback()
#else
// Exercise the real Desk with a local, manually driven transport. Never open a socket.
protocol ObservableObject {}
@propertyWrapper struct Published<T> { var wrappedValue: T }
enum NWEndpoint: Equatable {
    case service(name: String, type: String, domain: String, interface: Int?)
}
enum NWProtocolTCP { class Options { var noDelay = false } }
struct NWParameters { init(tls: Bool?, tcp: NWProtocolTCP.Options) {} }

final class NWConnection {
    enum Completion { case contentProcessed((Error?) -> Void) }
    static var opened = [NWConnection]()
    let endpoint: NWEndpoint
    var sent = [Data]()
    var callback: ((Data?, String?, Bool, Error?) -> Void)?
    init(to: NWEndpoint, using: NWParameters) { endpoint = to }
    func start(queue: DispatchQueue) { Self.opened.append(self) }
    func cancel() {}
    func send(content: Data, completion: Completion) { sent.append(content) }
    func receive(minimumIncompleteLength: Int, maximumLength: Int,
                 completion: @escaping (Data?, String?, Bool, Error?) -> Void) {
        callback = completion
    }

    @MainActor func deliver(_ packet: Data?) async {
        callback!(packet?.prefix(4), nil, false, nil)
        await Task { @MainActor in }.value
        if let packet { callback!(Data(packet.dropFirst(4)), nil, false, nil) }
        await Task { @MainActor in }.value
    }
}

@MainActor func checkReconnect() async throws {
    let endpoint = NWEndpoint.service(name: "Test", type: "_wing-gm2._tcp", domain: "local.", interface: 7)
    let code = "12345678"
    let strip = String(decoding: try JSONEncoder().encode(Strip.demo(0)), as: UTF8.self)
    let wheel = #"{"id":0,"name":"Pan","token":"Pan","value":"20"}"#
    let snapshot = OSC.packet("state", [.s(#"{"page":0,"first":0,"count":6,"strips":[\#(strip)],"encoders":[\#(wheel)]}"#)])
    let desk = Desk()
    assert(desk.modeTitle == "Démo")
    desk.lock()
    desk.select(Bank(count: 15))
    assert(!desk.armed && desk.strips.count == 15)
    desk.select(Bank())
    desk.connect(endpoint: endpoint, code: "abcdefgh")
    assert(!desk.canDisconnect && NWConnection.opened.isEmpty)
    desk.connect(endpoint: endpoint, code: code)
    await NWConnection.opened.last!.deliver(nil)
    assert(!desk.canDisconnect && !desk.connected)

    desk.connect(endpoint: endpoint, code: code)
    let first = NWConnection.opened.last!
    await first.deliver(snapshot)
    assert(desk.ready && !desk.armed && desk.modeTitle == "onPC")
    desk.arm()
    desk.move(0, to: 0.9)
    desk.turn(0, steps: 3, fine: false)
    desk.button(0, 0, down: true)
    desk.line = "Go"
    await first.deliver(nil)
    assert(!desk.ready && !desk.armed && !desk.connected && desk.canDisconnect && desk.line.isEmpty)
    try await Task.sleep(for: .seconds(2))
    let second = NWConnection.opened.last!
    assert(second !== first && desk.connected && !desk.ready)
    assert(second.endpoint == .service(name: "Test", type: "_wing-gm2._tcp", domain: "local.", interface: nil))
    let panel = OSC.packet("state", [.s(#"{"page":0,"first":0,"count":6,"strips":[\#(strip)],"panelVersion":1,"keyText":"","textRevision":0}"#)])
    await second.deliver(OSC.packet("state", [.s(#"{"page":1,"first":0,"count":6,"strips":[\#(strip)]}"#)]))
    assert(!desk.armed)
    await second.deliver(panel)
    await second.deliver(panel)
    await first.deliver(nil) // Late callback from the previous connection.
    assert(desk.ready && desk.armed && desk.usingPanel)
    let handshake = second.sent.filter { $0 != OSC.packet("ping", []) }
    assert(handshake == [OSC.packet("hello", [.s(code)]), OSC.packet("bank", [.i(0), .i(0), .i(6)]),
                         OSC.packet("group", [.s("Position")]), OSC.packet("arm", [.i(1)])])
    desk.press("Assign")
    desk.press("Assign")
    assert(desk.line == "Label")
    assert(second.sent.filter { $0 == OSC.packet("press", [.s("ASSIGN")]) }.count == 2)
    desk.press("Assign")
    await second.deliver(OSC.packet("state", [.s(#"{"page":0,"first":0,"count":6,"strips":[\#(strip)],"panelVersion":1,"keyText":"Label","textRevision":2}"#)]))
    assert(desk.line == "Appearance")
    await second.deliver(OSC.packet("state", [.s(#"{"page":0,"first":0,"count":6,"strips":[\#(strip)],"panelVersion":1,"keyText":"Appearance","textRevision":3}"#)]))
    assert(desk.line == "Appearance")
    desk.press("Esc")
    desk.press("At")
    desk.press("At")
    assert(second.sent.filter { $0 == OSC.packet("press", [.s("AT")]) }.count == 2)
    assert(!second.sent.contains(OSC.packet("press", [.s("ENTER")])))
    assert(desk.line.isEmpty)
    desk.select(Bank())
    assert(!desk.armed && desk.line.isEmpty)
    await second.deliver(panel)
    assert(desk.armed)
    desk.lock()
    desk.select(Bank())
    await second.deliver(panel)
    assert(!desk.armed)
    desk.press("Full")
    assert(!second.sent.contains(OSC.packet("press", [.s("FULL")])))

    desk.arm()
    desk.suspend()
    desk.suspend()
    assert(!desk.connected && desk.canDisconnect && !desk.armed)
    desk.resume()
    desk.resume()
    assert(NWConnection.opened.count == 4)
    await NWConnection.opened.last!.deliver(panel)
    assert(desk.armed && desk.line.isEmpty)
    desk.lock()
    desk.suspend()
    desk.resume()
    await NWConnection.opened.last!.deliver(panel)
    assert(!desk.armed)
    await NWConnection.opened.last!.deliver(OSC.packet("error", [.s("Relais occupé")]))
    assert(desk.canDisconnect && !desk.connected)
    desk.suspend()
    desk.resume()
    await NWConnection.opened.last!.deliver(OSC.packet("error", [.s("Code incorrect ou relais occupé")]))
    assert(!desk.canDisconnect && !desk.armed)
    for simulate in [false, true] {
        desk.connect(endpoint: endpoint, code: code)
        let link = NWConnection.opened.last!
        await link.deliver(snapshot)
        assert(!desk.armed)
        await link.deliver(nil)
        if simulate { desk.simulate() } else { desk.close() }
        desk.resume()
        assert(!desk.canDisconnect && desk.demo == simulate)
    }
    try await Task.sleep(for: .seconds(2))
    assert(NWConnection.opened.count == 8 && !desk.connected)
    let simulated = OSC.packet("state", [.s(#"{"page":0,"first":0,"count":6,"strips":[\#(strip)],"simulated":true}"#)])
    desk.connect(endpoint: endpoint, code: code)
    await NWConnection.opened.last!.deliver(simulated)
    assert(desk.modeTitle == "Simulation" && !desk.armed)
    desk.arm()
    desk.suspend()
    assert(desk.modeTitle == "Hors ligne")
    desk.resume()
    let live = NWConnection.opened.last!
    await live.deliver(panel)
    assert(desk.modeTitle == "onPC" && !desk.armed)
    assert(!live.sent.contains(OSC.packet("arm", [.i(1)])))
    desk.close()
    print("Reconnexion, retour MA2, touches, suspension et verrouillage OK")
}

try await checkReconnect()
#endif
