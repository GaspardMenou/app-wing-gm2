// Linux, from the project root (Swift 6):
// { sed '/^import Network/d; /^import SwiftUI/d' Wing.swiftpm/Link.swift; cat Wing.swiftpm/Playback.swift Tests/Reconnect.swift; } | swiftc -frontend -interpret -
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
    desk.connect(endpoint: endpoint, code: code)
    await NWConnection.opened.last!.deliver(nil)
    assert(!desk.canDisconnect && !desk.connected)

    desk.connect(endpoint: endpoint, code: code)
    let first = NWConnection.opened.last!
    await first.deliver(snapshot)
    assert(desk.ready && !desk.armed)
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
    await second.deliver(snapshot)
    await first.deliver(nil) // Late callback from the previous connection.
    assert(desk.ready && !desk.armed)
    let handshake = second.sent.filter { $0 != OSC.packet("ping", []) }
    assert(handshake == [OSC.packet("hello", [.s(code)]), OSC.packet("bank", [.i(0), .i(0), .i(6)]),
                         OSC.packet("group", [.s("Position")])])

    desk.arm()
    desk.suspend()
    desk.suspend()
    assert(!desk.connected && desk.canDisconnect && !desk.armed)
    desk.resume()
    desk.resume()
    assert(NWConnection.opened.count == 4)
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
        await link.deliver(nil)
        if simulate { desk.simulate() } else { desk.close() }
        desk.resume()
        assert(!desk.canDisconnect && desk.demo == simulate)
    }
    try await Task.sleep(for: .seconds(2))
    assert(NWConnection.opened.count == 7 && !desk.connected)
    print("Reconnexion, suspension, arrêt et lecture seule OK")
}

try await checkReconnect()
