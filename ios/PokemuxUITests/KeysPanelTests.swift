import XCTest

/// Opens the keys panel from the strip, presses library keys, saves key and text shortcuts, and arranges the strip.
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
        XCTAssertTrue(app.buttons["Arrange"].waitForExistence(timeout: 3), "a long pull from stowed opens the keys panel")
        let shown = expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: app.buttons["key-Esc"])
        wait(for: [shown], timeout: 3)  // the strip shows under it once the panel settles
    }

    /// The panel is pulled out of the strip's top edge by the finger, not shown on release (INPUT-55).
    func testThePanelFollowsTheFingerOutOfTheStripsTopEdge() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.showShortcuts(app)
        let esc = app.buttons["key-Esc"], customize = app.buttons["Arrange"]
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

    /// INPUT-56: a drag in the panel's content scrolls it and never pulls the panel; only its handle row does: up expands the panel,
    /// down brings it back and then closes it.
    func testOnlyThePanelsHandleResizesItAndUpExpandsIt() throws {
        // Twelve custom shortcuts make the library taller than the panel at rest.
        let shortcuts = (1...12).map { #"{"id":"\#($0)","name":"S\#($0)","key":"F\#($0)"}"# }.joined(separator: ",")
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE", customizations: #"{"shortcuts":[\#(shortcuts)]}"#)
        Fixture.showShortcuts(app)
        let grip = app.buttons["Shortcuts"], customize = app.buttons["Arrange"]
        let start = grip.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -120)))
        XCTAssertTrue(customize.waitForExistence(timeout: 3))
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

    /// The panel holds the whole library under its handle row, with no tabs; a library key sends at once, and Add saves a key shortcut onto
    /// the strip or a text shortcut that pastes its text and presses Enter (INPUT-66, INPUT-109).
    func testTheLibraryAddsAKeyShortcutAndATextShortcutThatPressesEnter() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE", customizations: "{}")
        Fixture.showShortcuts(app)
        let esc = app.buttons["key-Esc"]
        let strip = esc.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        strip.press(forDuration: 0.05, thenDragTo: strip.withOffset(CGVector(dx: 0, dy: -120)))
        XCTAssertTrue(app.buttons["Arrange"].waitForExistence(timeout: 3), "an upward drag opens the keys panel")
        XCTAssertFalse(app.buttons["Customize"].exists || app.buttons["Snippets"].exists, "the panel has no tabs")
        XCTAssertTrue(app.buttons["library-key-F1"].exists && app.buttons["library-key-Esc"].exists, "the library holds the panel keys and the strip keys")
        try shot("panel-0-library")

        // A bad chord is refused with the spec's message; a good one is saved and joins the strip's end.
        app.buttons["Add shortcut"].tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap(); name.typeText("Kill")
        let key = app.textFields["Key"]
        key.tap(); key.typeText("Cmd-Left")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Use a key or chord such as Enter, Ctrl-C, Alt-Enter, Cmd-Left, or a single character."].waitForExistence(timeout: 3), "a bad chord is refused")
        key.tap(); key.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "Ctrl-W")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["shortcut-Kill"].waitForExistence(timeout: 3), "the shortcut joins the strip")

        // A text shortcut with "Press Enter after the text" runs its command.
        let marker = "/tmp/pmx-shortcut-\(UUID().uuidString)"
        app.buttons["Add shortcut"].tap()
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap(); name.typeText("Touch")
        app.buttons["Text"].tap()
        let text = app.textViews["Text"]
        text.tap(); text.typeText("touch \(marker)")
        app.buttons["Press Enter after the text"].firstMatch.tap()
        try shot("panel-1-text-form")
        app.buttons["Save"].tap()
        // The Custom section is under the built-in keys; the panel scrolls to it.
        app.buttons["library-key-F1"].swipeUp()
        XCTAssertTrue(app.buttons["library-shortcut-Kill"].waitForExistence(timeout: 3), "the library holds both shortcuts")
        let touch = app.buttons["library-shortcut-Touch"]
        XCTAssertTrue(touch.waitForExistence(timeout: 3))
        try shot("panel-2-custom")
        touch.tap()
        XCTAssertTrue(app.buttons["Arrange"].waitForNonExistence(timeout: 3), "a text shortcut tapped in the panel closes it")
        let ran = expectation(for: NSPredicate { _, _ in FileManager.default.fileExists(atPath: marker) }, evaluatedWith: nil)
        wait(for: [ran], timeout: 5)
        try? FileManager.default.removeItem(atPath: marker)
    }

    /// Holding a strip key starts arranging: keys wiggle with a remove badge, the panel opens with Done, a library key dragged onto a strip
    /// key takes its place, and Done ends it (INPUT-110).
    func testHoldingAKeyArrangesTheStripFromTheLibrary() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE", customizations: "{}")
        Fixture.showShortcuts(app)
        app.buttons["key-Esc"].press(forDuration: 1)
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 3), "holding a key opens the panel to arrange the strip")
        XCTAssertTrue(app.buttons["Remove Esc"].exists, "a strip key has a remove badge")
        try shot("arrange-0-start")

        app.buttons["Remove Esc"].tap()
        XCTAssertTrue(app.buttons["Remove Esc"].waitForNonExistence(timeout: 3))
        XCTAssertFalse(app.buttons["key-Esc"].exists, "Esc left the strip")
        XCTAssertTrue(app.buttons["library-key-Esc"].exists, "and stays in the library")

        let slot = app.buttons["key-Tab"].frame
        app.buttons["library-key-F1"].press(forDuration: 1, thenDragTo: app.buttons["key-Tab"])
        XCTAssertTrue(app.buttons["Remove F1"].waitForExistence(timeout: 3), "a library key dropped on the strip joins it")
        Thread.sleep(forTimeInterval: 0.5)
        let landed = app.buttons["key-F1"].frame
        XCTAssertEqual(landed.midX, slot.midX, accuracy: 3, "in the place of the key it was dropped on: \(landed) vs \(slot)")
        XCTAssertEqual(landed.midY, slot.midY, accuracy: 3)
        XCTAssertNotEqual(app.buttons["key-Tab"].frame.midY, slot.midY, "which moved along")
        XCTAssertTrue(app.buttons["library-key-F1"].exists, "and stays in the library")
        try shot("arrange-1-dropped")

        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Remove Tab"].waitForNonExistence(timeout: 3), "Done ends arranging")
        XCTAssertTrue(app.buttons["Arrange"].exists)
    }
}
