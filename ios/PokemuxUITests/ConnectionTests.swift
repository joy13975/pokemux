import XCTest

/// Waits for the server to go away (the caller stops the fixture once /tmp/pmx/connection-ready exists) and checks what the app does
/// while the stream is lost (terminal.md TERM-31, TERM-32; input.md INPUT-48, INPUT-100).
final class ConnectionTests: XCTestCase {
    func testLosingTheStreamShowsTheNoticeAndDisablesInputButNotNavigation() throws {
        let shotDir = try Fixture.env("PMX_SHOT_DIR")
        let app = try Fixture.launch()
        Fixture.showShortcuts(app)
        XCTAssertTrue(app.buttons["key-Esc"].isEnabled, "keys are enabled while the stream is open")
        XCTAssertFalse(app.staticTexts["Output paused · connection lost. Input disabled."].exists, "no notice while connected")
        try Data().write(to: URL(fileURLWithPath: "/tmp/pmx/connection-ready"))

        XCTAssertTrue(app.staticTexts["Output paused · connection lost. Input disabled."].waitForExistence(timeout: 90), "the pane says output is paused")
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(shotDir)/lost.png"))
        XCTAssertFalse(app.buttons["key-Esc"].isEnabled, "shortcut keys are disabled")
        XCTAssertFalse(app.buttons["dock-action"].isEnabled, "the keyboard toggle is disabled")
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertTrue(app.buttons["Create workspace or group"].waitForExistence(timeout: 3), "navigation keeps working")
    }
}
