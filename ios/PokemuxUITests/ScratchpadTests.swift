import UniformTypeIdentifiers
import XCTest

/// Drives the Scratchpad on the fixture's shell tab; scripts/sim-ui.sh's caller reads the tab afterwards to see what arrived.
final class ScratchpadTests: XCTestCase {
    private func shot(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(try Fixture.env("PMX_SHOT_DIR"))/\(name).png"))
    }

    private func pasteIntoEditor(_ app: XCUIApplication) {
        let editor = app.textViews["scratch-text"]
        editor.press(forDuration: 1.2)
        let paste = app.menuItems["Paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 3), "the editor offers the system Paste")
        paste.tap()
    }

    func testDraftSendsWithEnterImagesGoToTheTerminalHistoryBrowsesAndStowHandsTheKeyboardOver() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let editor = app.textViews["scratch-text"]
        try shot("scratch-0-stowed")
        app.buttons["Scratchpad"].tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 3) && editor.isHittable, "the grip opens the Scratchpad")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "opening the Scratchpad does not open the keyboard")

        app.buttons["Keyboard"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "with the Scratchpad open the toggle focuses its editor")
        UIPasteboard.general.string = "clear; echo scratch_sent_$((6*7))"
        pasteIntoEditor(app)
        XCTAssertEqual(editor.value as? String, "clear; echo scratch_sent_$((6*7))", "text paste stays in the draft")
        try shot("scratch-1-draft")
        app.buttons["scratch-send"].tap()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(editor.value as? String, "", "a delivered send leaves an empty draft")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "the keyboard stays open after Send")
        try shot("scratch-2-sent")

        let png = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).pngData { context in
            UIColor.systemPink.setFill(); context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        UIPasteboard.general.items = [[UTType.png.identifier: png, UTType.utf8PlainText.identifier: "https://example.com/not-this"]]
        pasteIntoEditor(app)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(editor.value as? String, "", "an image paste leaves the draft untouched")
        try shot("scratch-3-image")

        // Hold Send, then slide to the top option, Prev scratch: the editor shows the sent text again.
        let send = app.buttons["scratch-send"]
        let center = send.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let shotDir = try Fixture.env("PMX_SHOT_DIR")
        DispatchQueue.global().asyncAfter(deadline: .now() + 2.2) {
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(shotDir)/scratch-4-menu.png"))
        }
        center.press(forDuration: 1.2, thenDragTo: center.withOffset(CGVector(dx: 0, dy: -send.frame.height / 2 - 200)), withVelocity: .default, thenHoldForDuration: 2)
        XCTAssertEqual(editor.value as? String, "clear; echo scratch_sent_$((6*7))", "Prev scratch shows the sent entry")
        try shot("scratch-4-prev")

        app.buttons["Scratchpad"].tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "stowing while typing hands the keyboard to the terminal")
        app.typeText(" echo handoff_$((5*5))\n")
        Thread.sleep(forTimeInterval: 1.5)
        try shot("scratch-5-handoff")
    }
}
