import XCTest

/// Opens the keys panel from the strip, presses its keys, saves a custom shortcut and a snippet, and reorders the strip groups.
final class KeysPanelTests: XCTestCase {
    private func shot(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(try Fixture.env("PMX_SHOT_DIR"))/\(name).png"))
    }

    /// One drag up from the stowed strip shows the strip and carries on to open the panel (INPUT-53, INPUT-54).
    func testOneDragFromTheStowedStripOpensThePanel() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let grip = app.buttons["Shortcuts"]
        XCTAssertTrue(grip.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["key-Esc"].isHittable, "the strip starts stowed")
        let start = grip.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -220)))
        XCTAssertTrue(app.buttons["Customize"].waitForExistence(timeout: 3), "a long pull from stowed opens the keys panel")
        XCTAssertTrue(app.buttons["key-Esc"].isHittable, "the strip shows under it")
    }

    func testPanelKeysCustomShortcutSnippetAndGroupOrder() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.showKeyboard(app)
        app.typeText("clear; cat -v\n")
        Fixture.hideKeyboard(app)
        Fixture.showShortcuts(app)
        let esc = app.buttons["key-Esc"]

        // An upward drag on the strip opens the panel, with the strip still showing under it.
        let strip = esc.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        strip.press(forDuration: 0.05, thenDragTo: strip.withOffset(CGVector(dx: 0, dy: -120)))
        XCTAssertTrue(app.buttons["Customize"].waitForExistence(timeout: 3), "an upward drag opens the keys panel")
        XCTAssertTrue(app.buttons["Snippets"].exists && app.buttons["Keys"].exists)
        XCTAssertTrue(esc.exists, "the strip stays under the panel")
        try shot("panel-0-keys")
        app.buttons["←"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)

        // Customize: a bad chord is refused with the spec's message; a good one is saved and appears on the strip.
        app.buttons["Customize"].tap()
        XCTAssertTrue(app.buttons["Add shortcut"].waitForExistence(timeout: 3))
        app.buttons["Add shortcut"].tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap(); name.typeText("Kill")
        let key = app.textFields["Key"]
        key.tap(); key.typeText("Cmd-Left")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Use a key or chord such as Enter, Ctrl-C, Alt-Enter, Cmd-Left, or a single character."].waitForExistence(timeout: 3), "a bad chord is refused")
        try shot("panel-1-error")
        key.tap(); key.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "Ctrl-W")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Kill · Ctrl-W")).firstMatch.waitForExistence(timeout: 3), "the shortcut is listed and the panel returns to Customize")
        try shot("panel-2-customize")

        // Group order: moving group 1 down puts the Ctrl-C group first.
        let before = esc.frame.minX
        app.buttons["Move key group 1 down"].tap()
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertGreaterThan(esc.frame.minX, before, "Esc moved right when its group moved down")

        // Snippets: a saved snippet pastes without Enter and closes the panel.
        app.buttons["Snippets"].tap()
        app.buttons["Add snippet"].tap()
        let snippetName = app.textFields["Name"]
        XCTAssertTrue(snippetName.waitForExistence(timeout: 3))
        snippetName.tap(); snippetName.typeText("Hi")
        let text = app.textViews["Text"]
        text.tap(); text.typeText("echo snippet_ok")
        app.buttons["Save"].tap()
        let hi = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Hi")).firstMatch
        XCTAssertTrue(hi.waitForExistence(timeout: 3), "the snippet is listed")
        try shot("panel-3-snippets")
        hi.tap()
        XCTAssertTrue(app.buttons["Customize"].waitForNonExistence(timeout: 3), "inserting a snippet closes the panel")
        Thread.sleep(forTimeInterval: 1)

        // The custom shortcut is the last strip key and sends its chord.
        app.buttons.matching(identifier: "shortcut-Kill").firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        try shot("panel-4-strip")
    }
}
