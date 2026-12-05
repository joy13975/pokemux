import XCTest
@testable import Pokemux

/// The dot on the sidebar logo that shows how the newest iOS test run went (navigation.md NAV-9a).
final class TestStatusTests: XCTestCase {
    private func status(_ json: String) throws -> TestStatus? {
        try JSONDecoder().decode(TestStatus?.self, from: Data(json.utf8))
    }

    func testNoRunRecordedShowsNoDot() throws {
        XCTAssertNil(try status("null"))
    }

    func testAPassedRunShowsGreenAndSaysSo() throws {
        let passed = try XCTUnwrap(status(#"{"state":"passed","commit":"abc12345","startedAt":"2026-12-05T13:00:00Z","finishedAt":"2026-12-05T13:20:00Z","total":65,"failed":[]}"#))
        XCTAssertEqual(passed.state, .passed)
        XCTAssertEqual(passed.summary, "Tests passed: 65 on abc12345")
    }

    func testAFailedRunShowsRedAndNamesTheFailures() throws {
        let failed = try XCTUnwrap(status(#"{"state":"failed","commit":"abc12345","startedAt":"s","finishedAt":"f","total":65,"failed":["ScratchpadTests.testA","KeysPanelTests.testB"]}"#))
        XCTAssertEqual(failed.state, .failed)
        XCTAssertEqual(failed.summary, "Tests failed on abc12345: ScratchpadTests.testA, KeysPanelTests.testB")
    }

    func testARunInProgressSaysWhichCommitItIsTesting() throws {
        let running = try XCTUnwrap(status(#"{"state":"running","commit":"abc12345","startedAt":"s","total":0,"failed":[]}"#))
        XCTAssertEqual(running.state, .running)
        XCTAssertEqual(running.summary, "Testing abc12345")
    }

    func testAStateTheAppDoesNotKnowIsAnErrorNotAGuess() {
        XCTAssertThrowsError(try status(#"{"state":"green","commit":"c","startedAt":"s","total":1,"failed":[]}"#))
    }
}
