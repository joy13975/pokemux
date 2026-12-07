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

    /// What the sidebar logo's dialog says about the run (navigation.md NAV-9b).
    private let now = ISO8601DateFormatter().date(from: "2026-12-07T13:32:00Z")!

    func testThePassedRunReportIsTheCountTheCommitWhetherItIsThisBuildTheScopeAndTheAge() throws {
        let passed = try XCTUnwrap(status(#"{"state":"passed","commit":"c93a8eef","scope":"affected since c276c4c6: ScratchpadTests","startedAt":"2026-12-07T13:20:00Z","finishedAt":"2026-12-07T13:30:00Z","total":265,"failed":[]}"#))
        XCTAssertEqual(passed.report(installed: "c93a8eef", now: now), [
            "Passed: 265 tests on c93a8eef", "The installed build is the tested commit.", "Scope: affected since c276c4c6: ScratchpadTests", "Finished 2 minutes ago"])
        XCTAssertEqual(passed.report(installed: "c93a8eef-dirty", now: now)[1], "The installed build is the tested commit, with changes the test did not see.")
        XCTAssertEqual(passed.report(installed: "7b805ac1", now: now)[1], "The installed build is 7b805ac1, not the tested commit.")
        XCTAssertEqual(passed.report(installed: nil, now: now)[1], "This build's commit is not recorded.")
    }

    func testAFailedRunListsEachFailureAndARunningOneSaysWhenItStarted() throws {
        let failed = try XCTUnwrap(status(#"{"state":"failed","commit":"abc12345","startedAt":"2026-12-07T13:00:00Z","finishedAt":"2026-12-07T13:20:00Z","total":65,"failed":["ScratchpadTests.testA","KeysPanelTests.testB"]}"#))
        XCTAssertEqual(failed.report(installed: "abc12345", now: now), [
            "Failed: 2 failures in 65 tests on abc12345", "The installed build is the tested commit.", "Finished 12 minutes ago", "ScratchpadTests.testA", "KeysPanelTests.testB"])
        let running = try XCTUnwrap(status(#"{"state":"running","commit":"abc12345","startedAt":"2026-12-07T13:31:00Z","total":0,"failed":[]}"#))
        XCTAssertEqual(running.report(installed: "abc12345", now: now), ["Running on abc12345", "The installed build is the tested commit.", "Started 1 minute ago"])
    }
}
