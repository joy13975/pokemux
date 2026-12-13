import XCTest
@testable import Pokemux

final class ReaderTests: XCTestCase {
    func testLateRefreshKeepsEarlierPagesAndUpdatesTheLastAnswer() throws {
        let old = ReaderPage(session: "a", agent: "Claude", messages: [message("1"),message("2")], before: "earlier")
        let update = ReaderPage(session: "a", agent: "Claude", messages: [message("2","done"),message("3")], before: "middle")
        let result = try old.refresh(with: update)
        XCTAssertEqual(result.messages, [message("1"),message("2","done"),message("3")])
        XCTAssertEqual(result.before, "earlier")
        let other = ReaderPage(session: "b", agent: "Claude", messages: [], before: nil)
        XCTAssertThrowsError(try old.refresh(with: other))
    }

    func testRefreshWithoutThePreviousAnchorFailsInsteadOfDroppingHistory() {
        let old = ReaderPage(session: "a", agent: "Claude", messages: [message("1"), message("2")], before: nil)
        let latest = ReaderPage(session: "a", agent: "Claude", messages: [message("3"), message("4")], before: nil)
        XCTAssertThrowsError(try old.refresh(with: latest)) {
            guard case PokemuxError.server(409, _) = $0 else { return XCTFail("Expected a changed conversation, got \($0)") }
        }
    }

    func testRefreshStitchesEveryGapPageBackToTheLoadedHistory() async throws {
        let history = (1...245).map { message(String($0)) }
        let old = ReaderPage(session: "a", agent: "Claude", messages: Array(history[0..<80]), before: "earlier", revision: "old")
        let latest = ReaderPage(session: "a", agent: "Claude", messages: Array(history[165...]), before: "166", revision: "latest")
        let gaps = [
            "166": ReaderPage(session: "a", agent: "Claude", messages: Array(history[85..<165]), before: "86"),
            "86": ReaderPage(session: "a", agent: "Claude", messages: Array(history[5..<85]), before: "6")
        ]
        let refreshed = try await old.refresh(with: latest) { cursor in try XCTUnwrap(gaps[cursor]) }
        XCTAssertEqual(refreshed.messages, history)
        XCTAssertEqual(refreshed.before, "earlier")
        XCTAssertEqual(refreshed.revision, "latest")
    }

    @MainActor func testUnavailableReaderDeliveryStaysBlockedAcrossModeChange() async throws {
        let terminal = TerminalSession(client: PokemuxClient(origin: try XCTUnwrap(URL(string: "http://localhost:1"))),
                                       sizing: PhoneSizing(), workspace: "w", surface: "s", onTree: { _ in }, onSignedOut: {})
        var notices = [String]()
        terminal.onToast = { notices.append($0) }
        try terminal.handle(SSEEvent(name: "open", data: "{}"))
        terminal.reading = true
        let deliver = terminal.pinDelivery()
        terminal.reading = false
        let sent = await deliver([.key("Enter")])
        XCTAssertFalse(sent)
        XCTAssertTrue(terminal.connected)
        XCTAssertEqual(notices, ["Wait for the agent to reconnect before sending."])
    }

    private func message(_ id: String, _ text: String = "") -> ReaderMessage {
        ReaderMessage(id: id, role: "assistant", text: text, images: nil)
    }

    @MainActor func testQuotePreservesOtherDraftAndFormatsMultipleParagraphs() throws {
        let key = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: key))
        defer { defaults.removePersistentDomain(forName: key) }
        let pad = Scratchpad(defaults: defaults)
        pad.show(tab: "source")
        pad.text = "unfinished"
        pad.show(tab: "target")
        pad.text = "first"
        pad.appendDraft("one\n\ntwo", quoting: true)
        XCTAssertEqual(pad.text, "first\n\n> one\n> \n> two\n\n")
        pad.show(tab: "source")
        XCTAssertEqual(pad.text, "unfinished")
        pad.show(tab: "target")
        pad.appendDraft("idea", quoting: false)
        XCTAssertTrue(pad.text.hasSuffix("> two\n\nidea"))
    }
}
