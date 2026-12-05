import XCTest

/// The dot on the sidebar logo follows the status file the Mac serves, and a later run replaces it without relaunching (NAV-9a).
final class TestStatusDotTests: XCTestCase {
    private func shot(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(try Fixture.env("PMX_SHOT_DIR"))/\(name).png"))
    }

    private func record(_ state: String, failed: [String] = []) throws {
        let run: [String: Any] = ["state": state, "commit": "abc12345", "startedAt": "2026-12-05T13:00:00Z", "total": 65, "failed": failed]
        try JSONSerialization.data(withJSONObject: run).write(to: URL(fileURLWithPath: try Fixture.env("PMX_TEST_STATUS_FILE")))
    }

    func testTheDotShowsTheNewestRunAndFollowsTheNextOne() throws {
        try record("failed", failed: ["ScratchpadTests.testA", "KeysPanelTests.testB"])
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.openSidebar(app)
        // The sidebar's own identifier replaces its children's, so the dot is found by its label.
        let dot = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Tests ")).firstMatch
        XCTAssertTrue(dot.waitForExistence(timeout: 5), "a recorded run shows a dot")
        XCTAssertEqual(dot.label, "Tests failed on abc12345: ScratchpadTests.testA, KeysPanelTests.testB")
        try shot("status-dot-failed")
        try record("passed")
        let updated = NSPredicate(format: "label == %@", "Tests passed: 65 on abc12345")
        expectation(for: updated, evaluatedWith: dot)
        waitForExpectations(timeout: 25)
        try shot("status-dot-passed")
    }
}
