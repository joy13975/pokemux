import XCTest
@testable import Pokemux

/// Answers each request from `answer`, which maps a path to a status and a JSON body.
final class StubServer: URLProtocol {
    nonisolated(unsafe) static var answer: (String) -> (Int, String) = { _ in (404, "{}") }
    nonisolated(unsafe) static var paths = [String]()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let path = request.url!.path
        Self.paths.append(path)
        let (status, body) = Self.answer(path)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// A tab closed on the Mac answers its stream with 404; only the tree can tell the app where to go next (terminal.md TERM-34a).
@MainActor
final class ClosedTabStreamTests: XCTestCase {
    func testAStreamAnswered404ReloadsTheTreeInsteadOfRetryingForever() async throws {
        StubServer.paths = []
        StubServer.answer = { path in
            path == "/api/events" ? (404, #"{"error":"Terminal is no longer in this workspace"}"#) : (200, #"{"windows":[{"id":"win","workspaces":[]}]}"#)
        }
        let reloaded = expectation(description: "the tree is reloaded")
        var toasts = [String]()
        let sizing = PhoneSizing()
        sizing.known = StreamFit(columns: 55, rows: 34)
        let tab = TerminalSession(client: PokemuxClient(origin: URL(string: "http://localhost:1")!, protocolClasses: [StubServer.self]), sizing: sizing, workspace: "w", surface: "s",
                                  onTree: { tree in if tree.windows.first?.id == "win" { reloaded.fulfill() } }, onSignedOut: {})
        tab.onToast = { toasts.append($0) }
        tab.activate()
        await fulfillment(of: [reloaded], timeout: 5)
        tab.deactivate()
        XCTAssertFalse(toasts.contains { $0.contains("Stream interrupted") }, "a closed tab is not a dropped connection: \(toasts)")
    }
}
