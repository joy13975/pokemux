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

    private func solid(_ shade: CGFloat) -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).pngData { context in
            UIColor(white: shade, alpha: 1).setFill(); context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
    }

    /// The brightness of the middle of an element, read from its screenshot.
    private func shade(_ element: XCUIElement) throws -> CGFloat {
        let image = try XCTUnwrap(element.screenshot().image.cgImage)
        let pixel = try XCTUnwrap(image.cropping(to: CGRect(x: image.width / 2, y: image.height / 2, width: 1, height: 1)))
        var rgba = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(data: &rgba, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return CGFloat(rgba[0]) / 255
    }

    /// Pasted images wait as thumbnails: × removes one, a held thumbnail drags to reorder, the row scrolls sideways, and Send delivers them.
    func testPastedImagesWaitAsThumbnailsThatRemoveReorderScrollAndSend() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        app.buttons["Scratchpad"].tap()
        app.buttons["Keyboard"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let shades: [CGFloat] = [0.1, 0.25, 0.4, 0.55, 0.7, 0.85, 1.0, 0.0]
        UIPasteboard.general.items = shades.map { [UTType.png.identifier: solid($0)] }
        pasteIntoEditor(app)
        let first = app.otherElements["attachment-1"], last = app.otherElements["attachment-8"]
        XCTAssertTrue(first.waitForExistence(timeout: 5), "each pasted image is a thumbnail")
        XCTAssertEqual(app.otherElements.matching(NSPredicate(format: "identifier BEGINSWITH 'attachment-' AND NOT identifier BEGINSWITH 'attachment-remove'")).count, 8)
        try shot("attach-0-eight")
        let screenEdge = app.windows.firstMatch.frame.maxX
        func order() throws -> [CGFloat] { try (1...5).map { (try shade(app.otherElements["attachment-\($0)"]) * 100).rounded() / 100 } }

        // Hold the third and drop it on the first: it becomes the first and the two it passed each move down one place.
        let before = try order()
        app.otherElements["attachment-3"].press(forDuration: 0.7, thenDragTo: first)
        Thread.sleep(forTimeInterval: 1)
        let after = try order()
        try shot("attach-1-reordered")
        XCTAssertEqual(after, [before[2], before[0], before[1], before[3], before[4]], "the dragged thumbnail leads")

        XCTAssertGreaterThan(last.frame.maxX, screenEdge, "eight thumbnails do not fit; the row scrolls sideways")
        let strip = app.scrollViews["scratch-attachments"]
        strip.swipeLeft()
        XCTAssertLessThanOrEqual(last.frame.maxX, screenEdge, "scrolling reveals the last thumbnail")
        strip.swipeRight(velocity: .fast); strip.swipeRight(velocity: .fast)
        try shot("attach-2-scrolled-back")

        app.buttons["attachment-remove-1"].tap()
        XCTAssertTrue(last.waitForNonExistence(timeout: 3), "removing one leaves seven")
        XCTAssertEqual(try shade(first), after[1] * 1, accuracy: 0.03, "the second moved up to lead")

        app.buttons["scratch-send"].tap()
        XCTAssertTrue(first.waitForNonExistence(timeout: 20), "a delivered send clears the strip")
        try shot("attach-3-sent")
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
        XCTAssertTrue(app.otherElements["attachment-1"].waitForExistence(timeout: 3), "a pasted image waits as a thumbnail until Send")
        try shot("scratch-3-image")
        app.buttons["attachment-remove-1"].tap()
        XCTAssertTrue(app.otherElements["attachment-1"].waitForNonExistence(timeout: 3), "× removes it")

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
