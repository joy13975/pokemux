import XCTest

/// Drives the floating handle and joystick on the fixture's shell tab, which runs `cat -v` so keys echo readably.
final class FloatingTests: XCTestCase {
    private func shot(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(try Fixture.env("PMX_SHOT_DIR"))/\(name).png"))
    }

    func testHandleActionsJoystickWingsRepeatAndMoving() throws {
        // Reading a clipboard another app wrote makes iOS ask "Allow Paste" (floating.md FLOAT-48, unresolved).
        addUIInterruptionMonitor(withDescription: "Allow Paste") { alert in
            let allow = alert.buttons["Allow Paste"]
            if allow.exists { allow.tap(); return true }
            return false
        }
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let handle = app.otherElements["Floating functions"].firstMatch.exists ? app.otherElements["Floating functions"] : app.buttons["Floating functions"]
        XCTAssertTrue(handle.waitForExistence(timeout: 5), "the function handle is on screen")
        let joystick = app.buttons["Cursor arrows"].exists ? app.buttons["Cursor arrows"] : app.otherElements["Cursor arrows"]
        XCTAssertTrue(joystick.exists, "the cursor joystick is on screen")
        try shot("float-0-rest")

        Fixture.showKeyboard(app)
        app.typeText("clear; cat -v\n")
        Thread.sleep(forTimeInterval: 1.5)
        Fixture.hideKeyboard(app)

        // Tap opens the pills; Paste pastes the clipboard once, with no Return.
        UIPasteboard.general.string = "pasted_by_pill"
        handle.tap()
        XCTAssertTrue(app.buttons["Paste"].waitForExistence(timeout: 3) || app.otherElements["Paste"].exists, "tapping the handle opens the pills")
        try shot("float-1-pills")
        (app.buttons["Paste"].exists ? app.buttons["Paste"] : app.otherElements["Paste"]).tap()
        XCTAssertTrue(app.buttons["Paste"].waitForNonExistence(timeout: 20), "running an action collapses the pills")
        try shot("float-1b-after-paste")

        // Zoom toggle shows the whole grid, and a second press returns to the saved text size.
        Fixture.showKeyboard(app)
        app.typeText("0123456789012345678901234567890123456789012345678901234567890123456789\n")
        Fixture.hideKeyboard(app)
        try shot("float-1c-before-zoom")
        handle.tap(); app.buttons["Zoom toggle"].tap()
        Thread.sleep(forTimeInterval: 1)
        try shot("float-1d-zoomed")
        handle.tap(); app.buttons["Zoom toggle"].tap()
        Thread.sleep(forTimeInterval: 1)
        try shot("float-1e-restored")

        // The Keyboard pill opens the keyboard without touching the terminal.
        handle.tap()
        // The dock's action button also reads "Show keyboard" (SCRATCH-39a); this is the pill.
        app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Show keyboard' AND identifier != 'dock-action'")).firstMatch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the Show keyboard pill opens the keyboard")
        try shot("float-2-keyboard")

        // Wings: tap the joystick, then one press of each kind arrives as its escape sequence.
        joystick.tap()
        let left = app.buttons["1 character left"], farRight = app.buttons["1 word right"], down3 = app.buttons["3 lines down"]
        XCTAssertTrue(left.waitForExistence(timeout: 3), "tapping the joystick opens the wings")
        try shot("float-3-wings")
        left.tap()
        XCTAssertFalse(left.waitForExistence(timeout: 1), "an unlatched wing press closes the wings")
        joystick.tap(); farRight.tap()
        joystick.tap(); down3.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "wing presses leave the keyboard open")

        // Holding a wing repeats: after 350 ms and then every 170 ms.
        joystick.tap()
        let up = app.buttons["1 line up"]
        up.press(forDuration: 1.5)
        Thread.sleep(forTimeInterval: 1)

        // Holding the joystick moves it; holding it still latches the wings open.
        let before = joystick.frame
        let grab = joystick.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grab.press(forDuration: 0.6, thenDragTo: grab.withOffset(CGVector(dx: -60, dy: -120)))
        XCTAssertNotEqual(joystick.frame.origin, before.origin, "hold and drag moves the joystick")
        joystick.press(forDuration: 0.6)
        XCTAssertTrue(left.waitForExistence(timeout: 2), "holding the joystick without moving latches the wings")
        left.tap()
        XCTAssertTrue(left.exists, "latched wings stay open after a press")
        joystick.tap()
        XCTAssertFalse(left.waitForExistence(timeout: 1), "tapping the joystick closes latched wings")
        try shot("float-4-moved")
    }

    /// A touch that starts outside the controls folds the pills and unlatched wings (FLOAT-42, FLOAT-94), and a touch on a control does not.
    func testATouchOutsideFoldsThePillsAndUnlatchedWings() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let handle = app.otherElements["Floating functions"].firstMatch.exists ? app.otherElements["Floating functions"] : app.buttons["Floating functions"]
        let joystick = app.buttons["Cursor arrows"].exists ? app.buttons["Cursor arrows"] : app.otherElements["Cursor arrows"]
        let outside = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        let paste = app.buttons["Paste"], left = app.buttons["1 character left"]

        handle.tap()
        XCTAssertTrue(paste.waitForExistence(timeout: 3), "the handle opens the pills")
        outside.tap()
        XCTAssertTrue(paste.waitForNonExistence(timeout: 3), "a touch outside folds the pills")

        joystick.tap()
        XCTAssertTrue(left.waitForExistence(timeout: 3), "the joystick opens the wings")
        outside.tap()
        XCTAssertTrue(left.waitForNonExistence(timeout: 3), "a touch outside folds unlatched wings")
    }
}
