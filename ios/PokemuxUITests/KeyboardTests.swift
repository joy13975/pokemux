import XCTest

/// Types into the fixture terminal through the real iOS keyboard. The fixture surface echoes what it receives,
/// so scripts/sim-keyboard.sh checks delivery by reading that surface afterwards.
final class KeyboardTests: XCTestCase {
    func testTapOpensKeyboardTypingIsDeliveredAndHideStaysHidden() throws {
        let shotDir = try Fixture.env("PMX_SHOT_DIR")
        let app = try Fixture.launch()
        XCTAssertFalse(app.keyboards.firstMatch.exists, "keyboard must not open by itself")

        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "a tap on the terminal must open the keyboard")

        app.typeText("fast_0123456789_abcdefghijklmnopqrstuvwxyz_ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        app.typeText("\n")
        app.typeText("tail")
        app.keys["delete"].tap()
        app.typeText("L\n")
        app.buttons["ctrl"].tap()
        app.typeText("c")
        Thread.sleep(forTimeInterval: 1.5)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(shotDir)/keyboard-up.png"))

        app.buttons["hide-keyboard"].tap()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "Hide must dismiss the keyboard and leave it hidden")
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(shotDir)/keyboard-hidden.png"))
    }
}
