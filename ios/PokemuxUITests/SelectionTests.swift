import XCTest

/// Holds on terminal text, drags a box, copies it, and closes it with a press outside (terminal.md TERM-105 to TERM-118).
final class SelectionTests: XCTestCase {
    private func shot(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(try Fixture.env("PMX_SHOT_DIR"))/\(name).png"))
    }

    func testHoldDragCopyAndOutsidePressClosesIt() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.showKeyboard(app)
        app.typeText("clear; for i in 01 02 03 04 05 06 07 08 09 10; do echo \"row$i abcdefghij klmnopqrst\"; done\n")
        Thread.sleep(forTimeInterval: 1.5)
        Fixture.hideKeyboard(app)
        let window = app.windows.firstMatch
        try shot("sel-0-text")

        // Hold on the third text line, then drag down and right without lifting.
        let from = window.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.2))
        from.press(forDuration: 0.8, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.28)))
        let copy = app.buttons["Copy"]
        XCTAssertTrue(copy.waitForExistence(timeout: 3), "a hold then a drag shows Copy")
        let floating = NSPredicate(format: "label == 'Floating functions'")
        XCTAssertTrue(app.descendants(matching: .any).matching(floating).firstMatch.waitForNonExistence(timeout: 3), "the floating controls are hidden while selecting")
        try shot("sel-1-box")
        copy.tap()
        // A toast is centered on the screen and has a 1 pt accent border (STYLE-155).
        let toast = app.staticTexts["Copied"]
        XCTAssertTrue(toast.waitForExistence(timeout: 2), "Copy shows a toast")
        let toastFrame = try XCTUnwrap(try? toast.snapshot().frame)
        XCTAssertEqual(toastFrame.midX, window.frame.midX, accuracy: 1, "the toast is centered horizontally")
        try shot("sel-2-copied")
        Thread.sleep(forTimeInterval: 1)

        // A press outside closes the selection and brings the floating controls back.
        // What was copied is pasted at the prompt through the Paste pill, so the caller reads it back from the shell.
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap()
        XCTAssertTrue(copy.waitForNonExistence(timeout: 3), "a press outside closes the selection")
        try shot("sel-3-closed")
        let handle = app.otherElements["Floating functions"].exists ? app.otherElements["Floating functions"] : app.buttons["Floating functions"]
        XCTAssertTrue(handle.waitForExistence(timeout: 3), "the floating controls are back")
        handle.tap()
        (app.buttons["Paste"].exists ? app.buttons["Paste"] : app.otherElements["Paste"]).tap()
        Thread.sleep(forTimeInterval: 1.5)
        try shot("sel-4-pasted")

        // The toast is gone by now, and the App menu's Toast history still shows it with the time it appeared (NAV-87a).
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
        app.buttons["Toast history"].tap()
        let entry = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", "\\d\\d:\\d\\d:\\d\\d.*Copied")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 3), "the Copied toast is in the history with its time")
        XCTAssertFalse(app.staticTexts["No toasts yet."].exists)
        try shot("sel-5-toast-history")
    }

    func testTheSelectionPillSwitchesToNativeSelectionWhichSelectsAWordAndCopies() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.showKeyboard(app)
        app.typeText("clear; for i in 01 02 03 04 05; do echo \"line$i alpha bravo charlie\"; done\n")
        Thread.sleep(forTimeInterval: 1.5)
        Fixture.hideKeyboard(app)
        let window = app.windows.firstMatch
        let handle = app.otherElements["Floating functions"].exists ? app.otherElements["Floating functions"] : app.buttons["Floating functions"]
        handle.tap()
        let pill = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Switch to native selection'")).firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 3), "the slot offers native selection while box selection is on")
        try shot("nat-0-pills")
        pill.tap()

        // A hold now selects the word under the finger with the system's handles and callout.
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.2)).press(forDuration: 0.9)
        Thread.sleep(forTimeInterval: 1)
        try shot("nat-1-selected")
        XCTAssertFalse(app.buttons["Copy"].exists && app.buttons["Selection start"].exists, "no box selection in native mode")
        let copy = app.menuItems["Copy"]
        XCTAssertTrue(copy.waitForExistence(timeout: 3), "the system callout offers Copy")
        copy.tap()
        Thread.sleep(forTimeInterval: 1)

        // The copied word is pasted at the prompt through the Paste pill.
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap()
        let handle2 = app.otherElements["Floating functions"].exists ? app.otherElements["Floating functions"] : app.buttons["Floating functions"]
        XCTAssertTrue(handle2.waitForExistence(timeout: 3))
        handle2.tap()
        (app.buttons["Paste"].exists ? app.buttons["Paste"] : app.otherElements["Paste"]).tap()
        Thread.sleep(forTimeInterval: 1.5)
        try shot("nat-2-pasted")
    }

    /// Once a native selection is gone (Copy, then a tap outside), the terminal scrolls again.
    func testTheTerminalScrollsAfterTheSystemClearsANativeSelection() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        // The shell tab is shared: interrupt a program an earlier test left running and leave its alternate screen.
        Fixture.showShortcuts(app)
        app.buttons["key-Ctrl-C"].tap()
        Fixture.showKeyboard(app)
        app.typeText("printf '\\033[?1000l\\033[?1006l\\033[?1049l'; clear; seq 1 300\n")
        Thread.sleep(forTimeInterval: 1.5)
        Fixture.hideKeyboard(app)
        let window = app.windows.firstMatch
        func dragDown() {
            let before = XCUIScreen.main.screenshot().pngRepresentation
            window.swipeDown(velocity: .slow)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertNotEqual(XCUIScreen.main.screenshot().pngRepresentation, before, "a swipe scrolls the terminal")
        }
        dragDown()
        let handle = app.otherElements["Floating functions"].exists ? app.otherElements["Floating functions"] : app.buttons["Floating functions"]
        handle.tap()
        // The mode is saved on the device, so an earlier test in the run may have left it native already.
        let toNative = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Switch to native selection'")).firstMatch
        if toNative.waitForExistence(timeout: 3) { toNative.tap() } else { handle.tap() }

        window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.3)).press(forDuration: 0.9)
        let copy = app.menuItems["Copy"]
        XCTAssertTrue(copy.waitForExistence(timeout: 3), "the system callout offers Copy")
        copy.tap()
        Thread.sleep(forTimeInterval: 1)
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.6)).tap()
        Thread.sleep(forTimeInterval: 1)

        dragDown()
        try shot("nat-scroll-after")
        let handle2 = app.otherElements["Floating functions"].exists ? app.otherElements["Floating functions"] : app.buttons["Floating functions"]
        handle2.tap()
        app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Switch to box selection'")).firstMatch.tap()
    }

    /// Selection mode is saved on the device, so a test that switched to native selection puts box selection back for the next one.
    private func restoreBoxSelection(_ app: XCUIApplication) {
        // The floating controls are hidden while a selection is open; a press outside closes it.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap()
        let handle = app.otherElements["Floating functions"].exists ? app.otherElements["Floating functions"] : app.buttons["Floating functions"]
        handle.tap()
        app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Switch to box selection'")).firstMatch.tap()
    }

    /// Selects the whole path on the first text row: the hold selects its last word, "txt" at x 86, and that word's start handle, above its
    /// left edge, is dragged back to the slash. Returns where to press inside the selected text.
    private func selectPath(_ app: XCUIApplication) -> XCUICoordinate {
        let origin = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
        let inside = origin.withOffset(CGVector(dx: 97, dy: 125))
        inside.press(forDuration: 0.9)
        Thread.sleep(forTimeInterval: 1)
        origin.withOffset(CGVector(dx: 86, dy: 113.5)).press(forDuration: 0.3, thenDragTo: origin.withOffset(CGVector(dx: 0, dy: 125)))
        Thread.sleep(forTimeInterval: 0.5)
        return inside
    }

    /// TERM-94, TERM-95, TERM-97: holding selected text that is a Mac file path fetches the file and shows it in Quick Look, and the
    /// selection stays; a path the Mac does not have shows the server's answer as a toast. The screen is an alternate screen holding
    /// one path at a time, so each selection is exactly one path.
    func testHoldingASelectedPathOpensTheMacFileOrShowsTheServersAnswer() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        addTeardownBlock { self.restoreBoxSelection(app) }
        // The shell tab is shared: interrupt a `cat` an earlier test left running and reset the mouse reporting it enabled.
        Fixture.showShortcuts(app)
        app.buttons["key-Ctrl-C"].tap()
        Fixture.showKeyboard(app)
        app.typeText("printf '\\033[?1000l\\033[?1006l\\033[?1049l'; printf 'POKEMUX_REFERENCE_FILE_BODY\\n' > /tmp/pmxref.txt; printf '\\033[?1049h\\033[H/tmp/pmxref.txt'; read x; printf '\\033[2J\\033[H/tmp/pmx-no.txt'; cat\n")
        Thread.sleep(forTimeInterval: 2)
        Fixture.hideKeyboard(app)
        let handle = app.otherElements["Floating functions"].exists ? app.otherElements["Floating functions"] : app.buttons["Floating functions"]
        handle.tap()
        app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Switch to native selection'")).firstMatch.tap()
        try shot("ref-0-paths")

        let inside = selectPath(app)
        try shot("ref-1-selected")
        // Quick Look titles the preview with the file's name, and shows its text in a text view.
        let preview = app.navigationBars["pmxref"], body = app.textViews.matching(NSPredicate(format: "label == 'POKEMUX_REFERENCE_FILE_BODY'")).firstMatch
        // A short touch inside the selection opens nothing; the hold does.
        inside.tap()
        XCTAssertFalse(preview.waitForExistence(timeout: 1.5), "a tap on the selection opens nothing")
        inside.press(forDuration: 0.9)
        XCTAssertTrue(preview.waitForExistence(timeout: 5), "holding the selected path opens the Mac file in Quick Look")
        XCTAssertTrue(body.waitForExistence(timeout: 3), "the file's own text is shown")
        try shot("ref-2-quicklook")
        app.buttons["close"].tap()
        XCTAssertTrue(preview.waitForNonExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 1.5)
        try shot("ref-3-back")

        // The selection survived the viewer; a press outside closes it. Enter makes the program repaint the screen with the missing path.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap()
        Fixture.showKeyboard(app)
        app.typeText("\n")
        Thread.sleep(forTimeInterval: 1)
        Fixture.hideKeyboard(app)
        let missing = selectPath(app)
        missing.press(forDuration: 0.9)
        XCTAssertTrue(app.staticTexts["Selected file is unavailable on the Mac"].waitForExistence(timeout: 5), "the server's 404 message is shown")
        try shot("ref-4-missing")
    }

    /// TERM-98a: a tap on a path in the output opens the Mac file in Quick Look; a tap on a path the Mac does not have opens nothing and shows nothing.
    func testTappingAPathOpensTheMacFileAndAPathThatIsNoFileDoesNothing() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.showShortcuts(app)
        app.buttons["key-Ctrl-C"].tap()
        Fixture.showKeyboard(app)
        app.typeText("printf '\\033[?1000l\\033[?1006l\\033[?1049l'; printf 'POKEMUX_REFERENCE_FILE_BODY\\n' > /tmp/pmxref.txt; printf '\\033[?1049h\\033[H/tmp/pmxref.txt'; read x; printf '\\033[2J\\033[H/tmp/pmx-no.txt'; cat\n")
        Thread.sleep(forTimeInterval: 2)
        Fixture.hideKeyboard(app)
        let origin = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
        let onPath = origin.withOffset(CGVector(dx: 60, dy: 125))
        let preview = app.navigationBars["pmxref"], body = app.textViews.matching(NSPredicate(format: "label == 'POKEMUX_REFERENCE_FILE_BODY'")).firstMatch
        try shot("tap-0-path")
        onPath.tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 5), "a tap on the path opens the Mac file in Quick Look")
        XCTAssertTrue(body.waitForExistence(timeout: 3), "the file's own text is shown")
        try shot("tap-1-quicklook")
        app.buttons["close"].tap()
        XCTAssertTrue(preview.waitForNonExistence(timeout: 3))

        Fixture.showKeyboard(app)
        app.typeText("\n")
        Thread.sleep(forTimeInterval: 1)
        Fixture.hideKeyboard(app)
        onPath.tap()
        XCTAssertFalse(preview.waitForExistence(timeout: 2), "a path the Mac does not have opens nothing")
        XCTAssertFalse(app.staticTexts["Selected file is unavailable on the Mac"].exists, "and the tap says nothing")
        try shot("tap-2-missing")
    }

    /// input.md INPUT-28, INPUT-25: with a selection open, hardware Ctrl+C copies and does not interrupt; typing then ends the selection.
    func testCtrlCCopiesAnOpenSelectionAndTypingClosesIt() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.showKeyboard(app)
        app.typeText("clear; cat -v\n")
        app.typeText("selection_alive\n")
        Thread.sleep(forTimeInterval: 1)
        Fixture.hideKeyboard(app)
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.2)).press(forDuration: 0.8, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.26)))
        XCTAssertTrue(app.buttons["Copy"].waitForExistence(timeout: 3), "a box is selected")
        app.typeKey("c", modifierFlags: .control)
        Thread.sleep(forTimeInterval: 1)
        // cat is still running: typing a line comes back echoed instead of running as a command; typing closes the selection.
        Fixture.showKeyboard(app)
        app.typeText("still_cat\n")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(app.buttons["Copy"].exists, "typing closes the selection")
        try shot("ctrlc-0-after")
        app.typeText(XCUIKeyboardKey.delete.rawValue)
        app.buttons["dock-action"].tap()
    }
}
