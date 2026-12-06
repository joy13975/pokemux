import Network
import XCTest
@testable import Pokemux

/// A local server whose event streams each answer with the next scripted body, then stay open.
private final class StreamServer: @unchecked Sendable {
    private let lock = NSLock()
    private var scripts: [String]
    private var count = 0
    private let listener: NWListener
    var port: UInt16 { listener.port!.rawValue }
    var streams: Int { lock.lock(); defer { lock.unlock() }; return count }

    init(scripts: [String]) throws {
        self.scripts = scripts
        listener = try NWListener(using: .tcp, on: .any)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if $0 == .ready { ready.signal() } }
        listener.newConnectionHandler = { [unowned self] connection in serve(connection) }
        listener.start(queue: .global())
        ready.wait()
    }

    deinit { listener.cancel() }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: .global())
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [self] _, _, _, _ in
            lock.lock(); count += 1; let body = scripts.isEmpty ? "" : scripts.removeFirst(); lock.unlock()
            let head = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-cache\r\n\r\n"
            connection.send(content: Data((head + body).utf8), completion: .contentProcessed { _ in })
        }
    }
}

/// terminal.md TERM-37: a frame that fails to apply disconnects the tab. The tab must come back without the user leaving the app, because
/// a disconnected tab disables Send and every key, which are the inputs that would otherwise reopen it (TERM-39).
@MainActor
final class StreamRecoveryTests: XCTestCase {
    func testATabWhoseFrameFailedReopensItsStreamByItself() async throws {
        let server = try StreamServer(scripts: ["event: terminal.render_grid\ndata: {not json\n\n", ": still open\n\n"])
        let sizing = PhoneSizing()
        sizing.known = StreamFit(columns: 55, rows: 34)
        var toasts = [String]()
        let tab = TerminalSession(client: PokemuxClient(origin: URL(string: "http://127.0.0.1:\(server.port)")!), sizing: sizing, workspace: "w", surface: "s", onTree: { _ in }, onSignedOut: {})
        tab.onToast = { toasts.append($0) }
        tab.activate()
        let started = ContinuousClock.now
        while !(server.streams >= 2 && tab.connected), ContinuousClock.now - started < .seconds(4) { try await Task.sleep(for: .milliseconds(50)) }
        tab.deactivate()
        XCTAssertGreaterThanOrEqual(server.streams, 2, "the tab opened a second stream after the bad frame")
        XCTAssertEqual(toasts.count, 1, "the bad frame was announced once: \(toasts)")
    }
}
