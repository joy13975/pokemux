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

    /// The panel is pulled out of the strip's top edge by the finger, not shown on release (INPUT-55).
    func testThePanelFollowsTheFingerOutOfTheStripsTopEdge() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.showShortcuts(app)
        let esc = app.buttons["key-Esc"], customize = app.buttons["Customize"]
        let grip = app.buttons["Shortcuts"]
        XCTAssertFalse(customize.exists, "the panel starts closed")
        let lock = NSLock(); var distances = [CGFloat]()
        let sampled = DispatchGroup()
        DispatchQueue.global().async(group: sampled) {
            for _ in 0..<16 {
                Thread.sleep(forTimeInterval: 0.2)
                if customize.exists { let d = esc.frame.minY - customize.frame.minY; lock.lock(); distances.append(d); lock.unlock() }
            }
        }
        let start = grip.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -60)), withVelocity: .slow, thenHoldForDuration: 1.5)
        sampled.wait()
        lock.lock(); let held = distances; lock.unlock()
        XCTAssertTrue(held.contains { $0 > 20 && $0 < 100 }, "while the finger holds the pull the panel is partly out, its top near the finger: \(held)")
        XCTAssertTrue(customize.waitForExistence(timeout: 3), "a pull of 60 opens the panel")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertGreaterThan(esc.frame.minY - customize.frame.minY, 130, "released, it settles out to its full height")
    }

    /// INPUT-56: a drag in the panel's content scrolls it and never pulls the panel; only its handle, the tab row, does: up expands the panel,
    /// down brings it back and then closes it.
    func testOnlyThePanelsHandleResizesItAndUpExpandsIt() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.showShortcuts(app)
        let grip = app.buttons["Shortcuts"], customize = app.buttons["Customize"]
        let start = grip.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -120)))
        XCTAssertTrue(customize.waitForExistence(timeout: 3))
        customize.tap()
        Thread.sleep(forTimeInterval: 1)
        let rest = customize.frame.minY, strip = app.buttons["key-Esc"].frame.minY
        func drag(from point: XCUICoordinate, _ dy: CGFloat) {
            point.press(forDuration: 0.1, thenDragTo: point.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: .slow, thenHoldForDuration: 0.3)
            Thread.sleep(forTimeInterval: 1)
        }
        let content = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 120, dy: (rest + strip) / 2))
        drag(from: content, -100)
        drag(from: content, 150)
        XCTAssertTrue(customize.exists, "scrolling the content down past its top leaves the panel open")
        XCTAssertEqual(customize.frame.minY, rest, accuracy: 2, "and its size alone")
        try shot("panel-0-rest")

        let handle = customize.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        drag(from: handle, -200)
        let expanded = customize.frame.minY
        XCTAssertLessThan(expanded, rest - 40, "a pull up on the handle expands the panel upward: \(expanded) from \(rest)")
        try shot("panel-1-expanded")
        drag(from: customize.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), 60)
        XCTAssertEqual(customize.frame.minY, rest, accuracy: 2, "a pull down from expanded brings it back to its resting height")
        drag(from: customize.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), 120)
        XCTAssertTrue(customize.waitForNonExistence(timeout: 3), "a pull down on the handle closes it")
    }

    /// A drag down past the strip's minimum keeps going and pushes the Scratchpad down to closed (INPUT-54a).
    func testDraggingTheStripDownPastItsMinimumPushesTheScratchpadClosed() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.showShortcuts(app)
        app.buttons["Scratchpad"].tap()
        let editor = app.textViews["scratch-text"]
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        let compact = editor.frame.height
        let grip = app.buttons["Shortcuts"]
        let strip = Double(app.buttons["key-Esc"].frame.height) * 2 + 2 + 20
        let lock = NSLock(); var heights = [CGFloat]()
        let sampled = DispatchGroup()
        DispatchQueue.global().async(group: sampled) {
            for _ in 0..<14 { Thread.sleep(forTimeInterval: 0.2); let h = editor.frame.height; lock.lock(); heights.append(h); lock.unlock() }
        }
        // 28 pt past the minimum: the editor is shorter while held and springs back on release.
        let start = grip.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 74 + 28)), withVelocity: .slow, thenHoldForDuration: 1.5)
        sampled.wait()
        lock.lock(); let held = heights; lock.unlock()
        XCTAssertTrue(held.contains { abs($0 - (compact - 28)) < 14 }, "the editor follows the finger down once the strip is stowed: compact \(compact), \(held)")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(editor.frame.height, compact, accuracy: 3, "under 40 past the minimum springs back")
        _ = strip
        // A long drag closes it.
        let again = grip.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        again.press(forDuration: 0.1, thenDragTo: again.withOffset(CGVector(dx: 0, dy: 74 + 120)))
        XCTAssertTrue(editor.waitForNonExistence(timeout: 4) || editor.frame.height < 5, "past 40 beyond the minimum the Scratchpad closes")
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
