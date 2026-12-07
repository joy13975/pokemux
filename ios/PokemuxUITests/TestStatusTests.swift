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

    /// NAV-9b: the logo and name open a dialog with this build's version and the newest run.
    func testTappingTheLogoShowsTheVersionAndTheNewestRun() throws {
        try record("failed", failed: ["ScratchpadTests.testA", "KeysPanelTests.testB"])
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.openSidebar(app)
        let brand = app.buttons["About Pokemux"]
        XCTAssertTrue(brand.waitForExistence(timeout: 5), "the logo and name are a button")
        // The dot reaches the app on its poll; the dialog reads the same state.
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Tests ")).firstMatch.waitForExistence(timeout: 20))
        brand.tap()
        XCTAssertTrue(app.staticTexts["Version"].waitForExistence(timeout: 3), "the dialog opens")
        XCTAssertTrue(app.staticTexts["Failed: 2 failures in 65 tests on abc12345"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["ScratchpadTests.testA"].exists && app.staticTexts["KeysPanelTests.testB"].exists, "each failure is named")
        XCTAssertTrue(app.staticTexts["This build's commit is not recorded."].exists, "a build made by the test runner records no commit")
        try shot("about-dialog")
    }
}
