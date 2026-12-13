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
