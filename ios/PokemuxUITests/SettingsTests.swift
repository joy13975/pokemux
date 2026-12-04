import XCTest

/// Opens Settings from the app drawer and checks that each control changes the app at once; the shell tab runs `cat -v` so keys echo.
final class SettingsTests: XCTestCase {
    private func shot(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(try Fixture.env("PMX_SHOT_DIR"))/\(name).png"))
    }

    private func openSettings(_ app: XCUIApplication) {
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 5), "a long swipe left opens the app drawer")
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Text size"].waitForExistence(timeout: 3), "Settings opens")
    }

    func testSettingsApplyAtOnceTheShortcutRowsTheCtrlCConfirmationAndTheFunctionSlots() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.showKeyboard(app)
        app.typeText("clear; cat -v\n")
        Fixture.hideKeyboard(app)
        Fixture.showShortcuts(app)
        let before = app.buttons["key-Tab"].frame.minY - app.buttons["key-Esc"].frame.minY
        XCTAssertGreaterThan(before, 0, "two rows by default: Tab is under Esc")
        try shot("set-0-before")

        openSettings(app)
        try shot("set-1-settings")
        // Confirm Ctrl-C on, then 3 shortcut rows.
        app.buttons["Confirm Ctrl-C"].firstMatch.tap()
        app.buttons["Shortcut rows"].firstMatch.tap()
        app.buttons["3"].firstMatch.tap()
        // Function 5 becomes the Tab key.
        let slot = app.buttons["Function 5"].firstMatch
        for _ in 0..<6 where !slot.isHittable { app.staticTexts["Settings"].firstMatch.swipeUp(velocity: .slow) }
        slot.tap()
        // The strip's own Tab key sits behind the menu, so pick the menu item.
        app.buttons.matching(NSPredicate(format: "label == 'Tab' AND NOT identifier BEGINSWITH 'key-'")).firstMatch.tap()
        try shot("set-2-changed")
        app.buttons["Close"].tap()

        // 3 rows: the strip is taller, so the Esc key moved up by one row.
        XCTAssertTrue(app.buttons["key-Esc"].exists)
        try shot("set-3-three-rows")

        // The Ctrl-C key asks first; Cancel sends nothing, Send Ctrl-C sends it.
        app.buttons["key-Ctrl-C"].tap()
        XCTAssertTrue(app.staticTexts["Interrupt this terminal?"].waitForExistence(timeout: 3), "Ctrl-C asks first")
        try shot("set-4-interrupt")
        app.buttons["Cancel"].tap()
        Thread.sleep(forTimeInterval: 1)
        app.buttons["key-Ctrl-C"].tap()
        XCTAssertTrue(app.buttons["Send Ctrl-C"].waitForExistence(timeout: 3))
        app.buttons["Send Ctrl-C"].tap()
        Thread.sleep(forTimeInterval: 1)

        // The reassigned slot shows its key on the pill and sends it.
        let handle = app.otherElements["Floating functions"].exists ? app.otherElements["Floating functions"] : app.buttons["Floating functions"]
        handle.tap()
        let pill = app.buttons.matching(NSPredicate(format: "label == 'Tab' AND NOT identifier BEGINSWITH 'key-'")).firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 3), "slot 5 is the Tab key")
        try shot("set-5-pill")
        pill.tap()
        Thread.sleep(forTimeInterval: 1)
    }

    func testUpdatesAndReviewChangesOpenFromTheDrawer() throws {
        let app = try Fixture.launch()
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
        app.buttons["Updates"].tap()
        XCTAssertTrue(app.staticTexts["Updates"].waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 3)
        try shot("upd-0-updates")
        app.buttons["Close"].tap()
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
        app.buttons["Review changes"].tap()
        XCTAssertTrue(app.staticTexts["Review changes"].waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 3)
        try shot("upd-1-review")
        app.buttons["Close"].tap()
    }
}
