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

        // Japanese: romaji becomes marked kana, shown at the cursor, and the Return key commits it once.
        let next = app.buttons["Next keyboard"]
        next.tap()
        if app.buttons["Continue"].waitForExistence(timeout: 2) { app.buttons["Continue"].tap() }  // first-use "Quickly Change Keyboards" tip
        for _ in 0..<4 where next.exists && !app.keys["あ"].exists && !app.buttons["あ"].exists { next.tap(); Thread.sleep(forTimeInterval: 0.8) }
        for kana in ["あ", "か", "さ"] { app.keys[kana].tap() }
        Thread.sleep(forTimeInterval: 1)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(shotDir)/composing.png"))
        app.keyboards.firstMatch.buttons["Return"].tap()
        Thread.sleep(forTimeInterval: 1.5)

        app.buttons["hide-keyboard"].tap()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "Hide must dismiss the keyboard and leave it hidden")
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(shotDir)/keyboard-hidden.png"))
    }
}
