import XCTest
@testable import Pokemux

/// The web client's Scratchpad history rules (scratchpad.md SCRATCH-69 to SCRATCH-73).
final class ScratchpadHistoryTests: XCTestCase {
    func testANewDeviceStartsWithOneEmptyDraft() {
        XCTAssertEqual(ScratchpadHistory(), ScratchpadHistory(entries: [""], index: 0))
    }

    func testSendingTheDraftKeepsItAndOpensAFreshOneAndOnlyTenRemain() {
        var history = ScratchpadHistory()
        for n in 1...12 { history.recordSend("m\(n)", from: history.index, draft: "") }
        XCTAssertEqual(history.entries, ["m4", "m5", "m6", "m7", "m8", "m9", "m10", "m11", "m12", ""])
        XCTAssertEqual(history.index, 9)
    }

    func testSendingAnOlderEntryAppendsItAndLeavesTheOlderEntryInPlace() {
        var history = ScratchpadHistory(entries: ["a", "b", "draft"], index: 0)
        history.recordSend("a2", from: 0, draft: "typed meanwhile")
        XCTAssertEqual(history, ScratchpadHistory(entries: ["a", "b", "draft", "a2", "typed meanwhile"], index: 4))
    }

    func testBrowsingSavesTheEditorTextIntoTheEntryItLeavesAndStopsAtEitherEnd() {
        var history = ScratchpadHistory(entries: ["a", "b", ""], index: 2)
        XCTAssertEqual(history.browse(by: -1, saving: "unsent"), "b")
        XCTAssertEqual(history.entries, ["a", "b", "unsent"])
        XCTAssertEqual(history.browse(by: -1, saving: "b"), "a")
        XCTAssertFalse(history.canBrowse(by: -1))
        XCTAssertTrue(history.canBrowse(by: 1))
    }

    func testHistoryRoundTripsThroughTheWebClientsJSONShape() throws {
        let history = ScratchpadHistory(entries: ["x", ""], index: 1)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(history)) as? [String: Any]
        XCTAssertEqual(json?["entries"] as? [String], ["x", ""])
        XCTAssertEqual(json?["index"] as? Int, 1)
    }
}
