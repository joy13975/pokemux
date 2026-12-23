import UniformTypeIdentifiers
import XCTest

/// Drives the Scratchpad on the fixture's shell tab; scripts/sim-ui.sh's caller reads the tab afterwards to see what arrived.
final class ScratchpadTests: XCTestCase {
    func testTapCompletionKeepsEditing() throws {
        continueAfterFailure = false
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        app.buttons["Scratchpad"].tap()
        let editor = app.textViews["scratch-text"]
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        editor.typeText("/mo")
        let model = app.buttons["complete-/model"]
        XCTAssertTrue(model.waitForExistence(timeout: 3))
        try shot("commands")
        model.tap()
        XCTAssertEqual(editor.value as? String, "/model ")
        editor.typeText("check @ScratchpadView")
        let file = app.buttons["complete-ios/Pokemux/UI/ScratchpadView.swift"]
        XCTAssertTrue(file.waitForExistence(timeout: 3))
        try shot("files")
        file.tap()
        XCTAssertEqual(editor.value as? String, "/model check ios/Pokemux/UI/ScratchpadView.swift ")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        try shot("completed")
    }

    private func shot(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(try Fixture.env("PMX_SHOT_DIR"))/\(name).png"))
    }

    private func pasteIntoEditor(_ app: XCUIApplication) {
        let editor = app.textViews["scratch-text"]
        editor.press(forDuration: 1.2)
        let paste = app.menuItems["Paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 3), "the editor offers the system Paste")
        paste.tap()
        // A clipboard another process wrote makes iOS ask once per install; a test must not depend on an earlier test having answered.
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Paste"]
        if allow.waitForExistence(timeout: 2) { allow.tap() }
    }

    private func solid(_ shade: CGFloat) -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).pngData { context in
            UIColor(white: shade, alpha: 1).setFill(); context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
    }

    /// A phone-sized picture of fine text, which shows at once whether a thumbnail was made from enough pixels.
    private func screenshotLike() -> UIImage {
        let format = UIGraphicsImageRendererFormat(); format.scale = 3
        return UIGraphicsImageRenderer(size: CGSize(width: 402, height: 874), format: format).image { _ in
            UIColor.black.setFill(); UIRectFill(CGRect(x: 0, y: 0, width: 402, height: 874))
            for row in 0..<40 {
                ("The quick brown fox jumps over the lazy dog" as NSString).draw(at: CGPoint(x: 4, y: 100 + CGFloat(row) * 12), withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 7, weight: .regular), .foregroundColor: UIColor.white])
            }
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

    /// Reading, the dock is one row: Shortcuts, the stowed Scratchpad, the action button, each as tall as the old keyboard toggle. Opened, the
    /// Scratchpad box grows up into its grip and editor and the action button grows with it; stowed again, the box shows the draft.
    func testTheDockIsOneRowWhileReadingAndTheScratchpadGrowsOutOfIt() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let shortcuts = app.buttons["Shortcuts"], box = app.buttons["Scratchpad"], action = app.buttons["dock-action"]
        let row = [shortcuts.frame, box.frame, action.frame]
        for frame in row {
            XCTAssertEqual(frame.height, 52, accuracy: 0.5, "each part of the row is as tall as the old keyboard toggle: \(row)")
            XCTAssertEqual(frame.maxY, action.frame.maxY, accuracy: 0.5, "the three stand on one line: \(row)")
        }
        XCTAssertLessThan(shortcuts.frame.maxX, box.frame.minX)
        XCTAssertLessThan(box.frame.maxX, action.frame.minX)
        try shot("dock-reading")

        Fixture.showShortcuts(app)
        XCTAssertEqual(app.buttons["key-Esc"].frame.minX, shortcuts.frame.minX, accuracy: 0.5, "Shortcuts stands under the strip's first column")
        XCTAssertEqual(app.buttons["key-Esc"].frame.width, shortcuts.frame.width, accuracy: 0.5)
        try shot("dock-strip")
        shortcuts.tap()

        box.tap()
        let editor = app.textViews["scratch-text"]
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "a tap on the stowed box opens the Scratchpad to type in")
        XCTAssertEqual(box.value as? String, "Expanded")
        for side in [shortcuts, action] { XCTAssertEqual(side.frame.minY, box.frame.minY, accuracy: 0.5, "\(side.label) grows to the top of the open box") }
        XCTAssertEqual(shortcuts.frame.maxY, action.frame.maxY, accuracy: 0.5, "both keep their bottoms on the row")
        editor.typeText("first line\nsecond")
        try shot("dock-open")
        box.tap()
        XCTAssertEqual(box.value as? String, "Collapsed")
        try shot("dock-stowed-draft")
    }

    /// A tap on a thumbnail shows it larger; only a tap on its × removes it (SCRATCH-77c, SCRATCH-77f).
    func testTappingAThumbnailShowsItLargerAndOnlyTheCrossRemovesIt() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        app.buttons["Scratchpad"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        UIPasteboard.general.items = [0.2, 0.6].map { [UTType.png.identifier: solid($0)] }
        pasteIntoEditor(app)
        let first = app.descendants(matching: .any)["attachment-1"], second = app.descendants(matching: .any)["attachment-2"]
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        let close = app.buttons["Close preview"]
        // The centre, and a point beside the corner the × used to cover, both open the preview; the first closes with its button, the
        // second with a tap on the picture.
        for (point, closer) in [(CGVector(dx: 0.5, dy: 0.5), "button"), (CGVector(dx: 0.55, dy: 0.3), "picture")] {
            first.coordinate(withNormalizedOffset: point).tap()
            XCTAssertTrue(close.waitForExistence(timeout: 5), "a tap at \(point) shows the attachment larger")
            if closer == "button" { Thread.sleep(forTimeInterval: 1); try shot("attachment-preview"); close.tap() } else { app.images["Attachment preview"].tap() }
            XCTAssertTrue(close.waitForNonExistence(timeout: 5), "the \(closer) closes the preview")
            XCTAssertTrue(first.exists && second.exists, "showing it removes nothing")
        }
        app.buttons["attachment-remove-1"].tap()
        XCTAssertTrue(second.waitForNonExistence(timeout: 5), "the × removed one attachment, so only one is left")
        XCTAssertTrue(first.exists)
        UIPasteboard.general.items = []
    }

    /// Pasted images wait as thumbnails: × removes one, a held thumbnail drags to reorder, the row scrolls sideways, and Send delivers them.
    func testPastedImagesWaitAsThumbnailsThatRemoveReorderScrollAndSend() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        app.buttons["Scratchpad"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let shades: [CGFloat] = [0.1, 0.25, 0.4, 0.55, 0.7, 0.85, 1.0, 0.0]
        UIPasteboard.general.items = shades.map { [UTType.png.identifier: solid($0)] }
        pasteIntoEditor(app)
        let first = app.descendants(matching: .any)["attachment-1"], last = app.descendants(matching: .any)["attachment-8"]
        XCTAssertTrue(first.waitForExistence(timeout: 5), "each pasted image is a thumbnail")
        XCTAssertEqual(app.descendants(matching: .any).matching(NSPredicate(format: "identifier MATCHES 'attachment-[0-9]+'")).count, 8)
        try shot("attach-0-eight")
        let screenEdge = app.windows.firstMatch.frame.maxX
        func order() throws -> [CGFloat] { try (1...5).map { (try shade(app.descendants(matching: .any)["attachment-\($0)"]) * 100).rounded() / 100 } }

        // Hold the third and drop it on the first: it becomes the first and the two it passed each move down one place.
        let before = try order()
        app.descendants(matching: .any)["attachment-3"].press(forDuration: 0.7, thenDragTo: first)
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

        pullUpToSend(app)
        XCTAssertTrue(first.waitForNonExistence(timeout: 20), "a delivered send clears the strip")
        try shot("attach-3-sent")
    }

    /// A JPEG that the clipboard labels as PNG, beside a real PNG and words, sends whole: both images reach the terminal, then the words and Enter.
    func testAMislabelledImageBesideAnotherAndWordsIsSentWhole() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        app.buttons["Scratchpad"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let jpeg = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).jpegData(withCompressionQuality: 0.8) { UIColor.red.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 40, height: 40)) }
        UIPasteboard.general.items = [[UTType.png.identifier: jpeg], [UTType.png.identifier: solid(0.4)], [UTType.utf8PlainText.identifier: "mixed-media-words"]]
        pasteIntoEditor(app)
        XCTAssertTrue(app.descendants(matching: .any)["attachment-2"].waitForExistence(timeout: 5))
        pullUpToSend(app)
        XCTAssertTrue(app.descendants(matching: .any)["attachment-1"].waitForNonExistence(timeout: 20), "a delivered send clears the strip")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'matching content type'")).firstMatch.exists, "no refusal")
        try shot("attach-4-mislabelled")
    }

    /// Another app changing the clipboard is seen when the user comes back to Pokemux, so the test does the same trip.
    private func returnToApp(_ app: XCUIApplication) {
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.buttons["dock-action"].waitForExistence(timeout: 10))
    }

    /// With the Scratchpad stowed the action button shows the keyboard icon; a tap still brings the keyboard up without opening the Scratchpad,
    /// and a pull up that starts on the button opens the Scratchpad the way the grip's pull does (SCRATCH-39a).
    func testPullingUpTheStowedActionButtonOpensTheScratchpadAndATapDoesNot() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let action = app.buttons["dock-action"], grip = app.buttons["Scratchpad"]
        XCTAssertEqual(action.label, "Show keyboard")
        XCTAssertEqual(grip.value as? String, "Collapsed")
        action.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(grip.value as? String, "Collapsed", "a tap engages the keyboard and leaves the Scratchpad stowed")
        action.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))

        let start = action.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // A short pull springs back; a long one opens the Scratchpad.
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -20)), withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertEqual(grip.value as? String, "Collapsed", "a pull under 40 pt leaves the Scratchpad stowed")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "a pull never brings the keyboard up")
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -90)), withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(app.textViews["scratch-text"].waitForExistence(timeout: 3), "a pull past 40 pt opens the Scratchpad")
        XCTAssertEqual(grip.value as? String, "Expanded")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "opening it by a pull does not bring the keyboard up")
        try shot("action-pull-up")
    }

    func testATapOnTheScratchpadTextBringsTheKeyboardUp() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let editor = app.textViews["scratch-text"]
        Fixture.openScratchpad(app)
        XCTAssertTrue(editor.isHittable)
        Thread.sleep(forTimeInterval: 1)
        // A coordinate tap: the element's own tap scrolls it to visible first and sometimes taps nothing for a view this near the screen's bottom edge.
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "a tap on the text brings the keyboard up")
    }

    func testADragThatPullsTheScratchpadUpNeverBecomesAReadModePull() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let action = app.buttons["dock-action"], grip = app.buttons["Scratchpad"]
        let chip = app.descendants(matching: .any).matching(identifier: "send-pull-arrow").firstMatch
        action.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(grip.value as? String, "Collapsed")

        // Up all the way, then back down past where the finger started, with the keyboard out, and hold there.
        var sawChip = false
        let origin = CGPoint(x: action.frame.midX, y: action.frame.midY)
        try MultiTouch.play([MultiTouch.Finger(down: origin, moves: [(CGPoint(x: origin.x, y: origin.y - 250), 1.2), (CGPoint(x: origin.x, y: origin.y + 120), 2.4)], lift: 3.4)]) {
            Thread.sleep(forTimeInterval: 2.8)
            sawChip = chip.exists && chip.label == "Read mode"
        }
        XCTAssertFalse(sawChip, "a drag that pulled the Scratchpad up shows no read-mode arrow on the way back down")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "the drag did not enter read mode")
    }

    func testAPullUpOnTheActionButtonInReadModeShowsNoReadModeArrowAndLeavesTheScratchpadUsable() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let action = app.buttons["dock-action"], grip = app.buttons["Scratchpad"], editor = app.textViews["scratch-text"]
        let chip = app.descendants(matching: .any).matching(identifier: "send-pull-arrow").firstMatch
        func readMode() {
            action.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 1)
            let start = action.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 70)), withVelocity: .slow, thenHoldForDuration: 0.3)
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "a pull down puts the keyboard away")
            Thread.sleep(forTimeInterval: 1)
        }
        Fixture.openScratchpad(app)
        readMode()
        XCTAssertFalse(editor.isHittable, "read mode folds the Scratchpad")

        // Up all the way, then back down past where the finger started, and hold there.
        var sawChip = false
        let origin = CGPoint(x: action.frame.midX, y: action.frame.midY)
        try MultiTouch.play([MultiTouch.Finger(down: origin, moves: [(CGPoint(x: origin.x, y: origin.y - 250), 1.2), (CGPoint(x: origin.x, y: origin.y + 120), 2.4)], lift: 3.4)]) {
            Thread.sleep(forTimeInterval: 2.8)
            sawChip = chip.exists && chip.label == "Read mode"
        }
        XCTAssertFalse(sawChip, "pulling up and back down shows no read-mode arrow")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(grip.value as? String, "Collapsed", "the pull came back under 40 pt, so the Scratchpad stays stowed")

        // Up part of the way and let go: the Scratchpad opens. Then read mode again.
        let start = action.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -110)), withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(editor.waitForExistence(timeout: 3) && editor.isHittable, "a pull past 40 pt opens the Scratchpad")
        readMode()
        XCTAssertFalse(editor.isHittable, "read mode folds a Scratchpad that was pulled open")
        XCTAssertEqual(grip.value as? String, "Collapsed")
        try shot("action-pull-then-read")

        // It is still a working Scratchpad: it opens, takes a tap on its text and typing.
        grip.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 3) && editor.isHittable)
        Thread.sleep(forTimeInterval: 1)
        try shot("action-pull-then-reopened")
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "a tap on the text brings the keyboard up")
        Thread.sleep(forTimeInterval: 1)
        editor.typeText("usable")
        XCTAssertEqual(editor.value as? String, "usable", "the Scratchpad takes typing")
    }

    /// The one button in the dock's right column names what it will do: show the keyboard, hide it, or send what is written.
    func testTheActionButtonShowsTheKeyboardHidesItOrSendsWhatIsWritten() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let action = app.buttons["dock-action"]
        XCTAssertEqual(action.label, "Show keyboard", "nothing is out and nothing is written")
        action.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(action.label, "Hide keyboard", "the keyboard is out")
        try shot("action-0-hide")
        action.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "the button put the keyboard away")
        XCTAssertEqual(action.label, "Show keyboard")

        Fixture.openScratchpad(app)
        let editor = app.textViews["scratch-text"]
        XCTAssertEqual(action.label, "Show keyboard", "an open Scratchpad with nothing written still offers the keyboard")
        action.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "with the Scratchpad open the button brings the keyboard up for its editor")
        Thread.sleep(forTimeInterval: 1); editor.typeText("echo action_$((6*7))")
        XCTAssertEqual(action.label, "Send", "written text is what the button sends, keyboard out or not")
        let open = action.frame
        XCTAssertEqual(open.minY, app.buttons["Scratchpad"].frame.minY, accuracy: 0.5, "the button reaches up to the top of the open Scratchpad")
        try shot("action-1-send")
        editor.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20))
        XCTAssertEqual(action.label, "Hide keyboard", "the text is gone and the keyboard is still out")
    }

    /// Sends the draft with a pull up on the action button, which leaves the Scratchpad and the keyboard as they are (SCRATCH-61c).
    private func pullUpToSend(_ app: XCUIApplication) {
        let start = app.buttons["dock-action"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -90)), withVelocity: .slow, thenHoldForDuration: 0.5)
    }

    private static let optionLabels = ["Prev scratch", "Next scratch", "Stash", "Photo library", "Files", "Paste", "Expand scratchpad", "Send without Enter", "Send and press Enter"]

    /// Rests a finger on Send until the options are up, measures each option and shoots the screen, then lifts over the editor beside Send,
    /// because a release over Send would send the draft (SCRATCH-63) and a pull up would too (SCRATCH-61c).
    private func optionFrames(_ app: XCUIApplication, shot name: String? = nil) throws -> [String: CGRect] {
        let send = app.buttons["dock-action"]
        var frames = [String: CGRect]()
        // The finger waits on Send until the options have opened, then moves into the gap between Send and them, which keeps them open,
        // so the release acts on nothing (SCRATCH-61c, SCRATCH-63).
        let held = CGPoint(x: send.frame.midX, y: send.frame.midY)
        try MultiTouch.play([MultiTouch.Finger(down: held, moves: [(held, 0.6), (CGPoint(x: send.frame.minX - 3, y: send.frame.minY - 4), 1.0)], lift: 3.5)]) {
            Thread.sleep(forTimeInterval: 1.1)
            frames = Dictionary(uniqueKeysWithValues: Self.optionLabels.map { label in let option = app.descendants(matching: .any)[label].firstMatch; return (label, option.exists ? option.frame : .zero) })
            if let name { try? shot(name) }
        }
        return frames
    }

    /// Holds Send, slides onto an option and releases there.
    private func choose(_ label: String, from frames: [String: CGRect], _ app: XCUIApplication) throws {
        let send = app.buttons["dock-action"], target = try XCTUnwrap(frames[label])
        try MultiTouch.play([MultiTouch.Finger(down: CGPoint(x: send.frame.midX, y: send.frame.midY),
                                               moves: [(CGPoint(x: send.frame.midX, y: send.frame.midY), 0.6), (CGPoint(x: target.midX, y: target.midY), 1.0)], lift: 1.6)])
    }

    /// Each tab has its own Scratchpad draft: switching tabs swaps it, and switching back brings it back.
    func testEachTabHasItsOwnDraft() throws {
        let app = try Fixture.launch()
        func tabs() -> [XCUIElement] {
            app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Terminal'")).allElementsBoundByIndex
                .filter { $0.frame.minY < 140 && $0.frame.height > 30 }.sorted { $0.frame.minX < $1.frame.minX }
                .reduce(into: [XCUIElement]()) { list, element in if list.last.map({ abs($0.frame.minX - element.frame.minX) < 2 }) != true { list.append(element) } }
        }
        let chips = tabs(), editor = app.textViews["scratch-text"]
        XCTAssertEqual(chips.count, 3)
        chips[0].tap()
        app.buttons["Scratchpad"].tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        editor.tap(); editor.typeText("note for the first tab")
        chips[1].tap()
        Thread.sleep(forTimeInterval: 1)
        let secondBefore = editor.value as? String ?? ""
        XCTAssertFalse(secondBefore.contains("note for the first tab"), "the first tab's draft does not follow to the second tab")
        editor.tap(); editor.typeText("note for the second")
        let secondAfter = editor.value as? String
        XCTAssertEqual(secondAfter, secondBefore + "note for the second")
        try shot("pertab-0-second")
        chips[0].tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(editor.value as? String, "note for the first tab", "the first tab's draft is back, without the second's words")
        chips[1].tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(editor.value as? String, secondAfter, "and the second tab's too")
    }

    /// The editor height read while a pull is held, off the main thread because the drag call blocks it; the last reading before the finger lifts.
    private func heightWhileHeld(_ editor: XCUIElement, during drag: () -> Void) -> [CGFloat] {
        let heights = sample({ editor.frame.height }, during: drag)
        XCTAssertFalse(heights.isEmpty, "no height was read while the pull ran")
        return heights
    }

    /// Calls `read` every 250 ms while `during` runs, and only then: each query takes seconds with the keyboard out.
    private func sample<T>(_ read: @escaping () -> T?, during: () -> Void) -> [T] {
        let group = DispatchGroup(), ended = DispatchSemaphore(value: 0); var samples = [T]()
        DispatchQueue.global().async(group: group) {
            while ended.wait(timeout: .now() + 0.25) == .timedOut { if let value = read() { samples.append(value) } }
        }
        during()
        ended.signal()
        group.wait()
        return samples
    }

    /// The grip's pull follows the finger one-to-one, up to the large view and back down (SCRATCH-11, SCRATCH-13).
    func testPullingTheGripFollowsTheFingerUpToTheLargeViewAndBackDown() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let grip = app.buttons["Scratchpad"], editor = app.textViews["scratch-text"]
        Fixture.openScratchpad(app)
        let compact = editor.frame.height
        func pull(_ dy: CGFloat) -> [CGFloat] {
            let start = grip.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            return heightWhileHeld(editor) { start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: .slow, thenHoldForDuration: 1.5) }
        }

        let up = pull(-120)
        XCTAssertTrue(up.contains { abs($0 - (compact + 120)) < 6 }, "the editor is 120 pt taller while the finger is 120 pt up: \(up)")
        Thread.sleep(forTimeInterval: 1)
        let large = editor.frame.height
        XCTAssertGreaterThan(large, compact + 100, "a release past 40 pt maximizes")
        try shot("pull-0-large")

        let down = pull(60)
        XCTAssertTrue(down.contains { abs($0 - (large - 60)) < 6 }, "the editor is 60 pt shorter while the finger is 60 pt down: \(down)")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(editor.frame.height, compact, accuracy: 2, "a release past 40 pt comes back to the compact size")
    }

    /// A vertical swipe inside the text resizes like the grip when the text fits (SCRATCH-14a).
    func testASwipeInsideTheTextThatFitsResizesLikeTheGrip() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.openScratchpad(app)
        let editor = app.textViews["scratch-text"]
        let compact = editor.frame.height
        func swipe(_ dy: CGFloat) -> [CGFloat] {
            let start = editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: dy < 0 ? 0.9 : 0.1))
            return heightWhileHeld(editor) { start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: .slow, thenHoldForDuration: 1.5) }
        }
        let up = swipe(-120)
        XCTAssertTrue(up.contains { abs($0 - (compact + 120)) < 8 }, "the editor is 120 pt taller while the finger is 120 pt up inside the text: \(up)")
        Thread.sleep(forTimeInterval: 1)
        let large = editor.frame.height
        XCTAssertGreaterThan(large, compact + 100, "a release past 40 pt maximizes, as the grip does")
        try shot("swipe-0-large")
        let down = swipe(60)
        XCTAssertTrue(down.contains { abs($0 - (large - 60)) < 8 }, "the editor is 60 pt shorter while the finger is 60 pt down inside the text: \(down)")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(editor.frame.height, compact, accuracy: 2, "a release past 40 pt comes back to the compact size")
    }

    /// Text taller than the editor scrolls first and resizes only from its edge (SCRATCH-14a).
    func testTextThatScrollsScrollsBeforeASwipeResizes() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        app.buttons["Scratchpad"].tap()
        let editor = app.textViews["scratch-text"]
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        editor.tap()
        editor.typeText((1...12).map(String.init).joined(separator: "\n"))
        Thread.sleep(forTimeInterval: 0.5)
        let compact = editor.frame.height
        func swipe(_ dy: CGFloat) -> [CGFloat] {
            let start = editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: dy < 0 ? 0.85 : 0.15))
            return heightWhileHeld(editor) { start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: .slow, thenHoldForDuration: 1.5) }
        }
        func stays(_ heights: [CGFloat], _ message: String) { XCTAssertTrue(heights.allSatisfy { abs($0 - compact) < 3 }, "\(message): \(heights)") }
        stays(swipe(40), "the text, at its bottom, scrolls back on a swipe down and the editor keeps its height")
        stays(swipe(300), "a long swipe down scrolls the text to its top without resizing")
        let atTop = swipe(30)
        XCTAssertTrue(atTop.contains { abs($0 - (compact - 30)) < 8 }, "at its top, a swipe down shrinks the Scratchpad: \(atTop)")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(editor.frame.height, compact, accuracy: 3, "a release under 40 pt springs back")
        stays(swipe(-300), "a long swipe up scrolls the text to its bottom without resizing")
        let atBottom = swipe(-120)
        XCTAssertTrue(atBottom.contains { abs($0 - (compact + 120)) < 8 }, "at its bottom, a swipe up grows the Scratchpad: \(atBottom)")
    }

    /// One pull from stowed follows the finger past the compact size and lands on the nearest step (SCRATCH-11, SCRATCH-13).
    func testOnePullFromStowedFollowsTheFingerToTheLargeView() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let grip = app.buttons["Scratchpad"], editor = app.textViews["scratch-text"]
        Fixture.openScratchpad(app)
        let compact = editor.frame.height
        grip.tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 3) || editor.frame.height < 5, "a tap stows it")
        let start = grip.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let heights = heightWhileHeld(editor) { start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -400)), withVelocity: .slow, thenHoldForDuration: 1.5) }
        XCTAssertTrue(heights.contains { abs($0 - 400) < 15 }, "the editor is 400 pt tall while the finger is 400 pt up, well past the compact \(compact): \(heights)")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertGreaterThan(editor.frame.height, compact + 150, "a release that far up lands on the large view")
    }

    /// A drag down on Send with the keyboard out shows the pull arrow, and past 40 pt it enters read mode: the keyboard, the
    /// Scratchpad and the shortcut strip all fold.
    func testADragDownOnSendEntersReadModeWithAnArrowThatShowsTheProgress() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.showShortcuts(app)
        app.buttons["Scratchpad"].tap()
        XCTAssertTrue(app.textViews["scratch-text"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        let send = app.buttons["dock-action"]
        func drag(_ dy: CGFloat, hold: TimeInterval) {
            let start = send.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: .slow, thenHoldForDuration: hold)
        }

        // A short pull leaves the keyboard.
        drag(24, hold: 0.1)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "a pull under 40 pt leaves the keyboard")
        XCTAssertFalse(app.descendants(matching: .any)["Paste"].exists, "a drag down never opens the options")

        // A long one: while held the arrow is there and armed; released, the keyboard goes.
        let resting = send.frame
        let samples = sampleArrow(app) { drag(70, hold: 2.0) }
        let arrow = try XCTUnwrap(samples.last(where: { $0.label == "Read mode" && abs($0.button.minY - resting.minY) < 1 }), "the arrow shows while the pull is held: \(samples)")
        let icon = try XCTUnwrap(arrow.icon, "the arrow carries its icon")
        XCTAssertGreaterThan(icon.minY, arrow.button.maxY, "a straight-down pull's arrow comes out of Send's bottom edge: icon \(icon), Send \(arrow.button)")
        XCTAssertTrue((arrow.button.minX...arrow.button.maxX).contains(icon.midX), "and points straight down under Send: icon \(icon), Send \(arrow.button)")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "a pull past 40 pt puts the keyboard away")
        XCTAssertFalse(app.descendants(matching: .any)["send-pull-arrow"].exists, "the arrow goes with the release")
        XCTAssertFalse(app.textViews["scratch-text"].isHittable, "the Scratchpad folds")
        XCTAssertEqual(app.buttons["Scratchpad"].value as? String, "Collapsed")
        XCTAssertEqual(app.buttons["Shortcuts"].value as? String, "Collapsed", "the shortcut strip folds")
        XCTAssertFalse(app.buttons["key-Esc"].isHittable)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/pmx/readmode-after.png"))
    }

    /// SCRATCH-61c: while a pull runs with the keyboard out, the keys give way to an empty panel of their height and the arrow reaches over it;
    /// nothing else moves. Released short, the pull gives the keyboard back, still typing into the same place.
    func testAPullCoversTheScratchpadKeysWithoutMovingTheDockAndACancelledOneGivesThemBack() throws { try pullCoversKeys(terminal: false) }

    /// The same when the terminal holds the keyboard.
    func testAPullCoversTheTerminalKeysWithoutMovingTheDockAndACancelledOneGivesThemBack() throws { try pullCoversKeys(terminal: true) }

    private func pullCoversKeys(terminal: Bool) throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let editor = app.textViews["scratch-text"], send = app.buttons["dock-action"]
        if terminal { send.tap() } else { app.buttons["Scratchpad"].tap() }
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        let resting = send.frame
        let samples = sampleArrow(app, shot: terminal ? "cover-terminal" : "cover-scratchpad") {
            let start = send.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: -10, dy: 30)), withVelocity: .slow, thenHoldForDuration: 2.0)
        }
        let held = try XCTUnwrap(samples.last(where: { $0.label == "Read mode" && !$0.keys }), "the keys give way to the arrow while the pull is held: \(samples)")
        for sample in samples {
            XCTAssertEqual(sample.button.minY, resting.minY, accuracy: 1, "the dock does not move when the keys give way: \(sample.button) vs \(resting)")
            XCTAssertEqual(sample.button.height, resting.height, accuracy: 1)
        }
        let icon = try XCTUnwrap(held.icon, "the arrow carries its icon")
        XCTAssertGreaterThan(icon.minY, resting.maxY, "the arrow reaches over where the keys were, below Send, whose bottom is the keyboard's top edge: icon \(icon), Send \(resting)")
        XCTAssertTrue(app.keyboards.keys.firstMatch.waitForExistence(timeout: 3), "released short, the keys come back")
        XCTAssertEqual(send.frame.minY, resting.minY, accuracy: 1, "and the dock is where it was")
        if terminal {
            // Typing fails the test unless something still holds the keyboard; nothing else on screen takes text.
            app.typeText("echo cover\n")
        } else {
            editor.typeText("still here")
            XCTAssertEqual(editor.value as? String, "still here", "typing goes on into the same place")
        }
    }

    /// SCRATCH-39a: a tap on Send sends the draft with Enter and enters read mode: the keyboard, the Scratchpad and the shortcut strip fold.
    func testATapOnSendSendsTheDraftAndEntersReadMode() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.showShortcuts(app)
        app.buttons["Scratchpad"].tap()
        let editor = app.textViews["scratch-text"], send = app.buttons["dock-action"]
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        editor.typeText("echo tap_$((6*7))")
        XCTAssertEqual(send.label, "Send")
        send.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "the keyboard folds")
        XCTAssertFalse(editor.isHittable, "the Scratchpad folds")
        XCTAssertEqual(app.buttons["Shortcuts"].value as? String, "Collapsed", "the shortcut strip folds")
        app.buttons["Scratchpad"].tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        XCTAssertEqual(editor.value as? String, "", "the delivered draft is gone")
    }

    /// SCRATCH-61c: a pull up on Send with a draft shows the arrow above Send, clear of the finger. Under 40 pt it sends nothing; past it,
    /// releasing sends the draft and leaves the Scratchpad and the keyboard open.
    func testAPullUpOnSendSendsTheDraftAndKeepsTheScratchpadOpenWithAnArrowThatShowsTheProgress() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        app.buttons["Scratchpad"].tap()
        let editor = app.textViews["scratch-text"], send = app.buttons["dock-action"]
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        editor.typeText("echo up_$((6*7))")
        func drag(_ dy: CGFloat, hold: TimeInterval) {
            let start = send.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: .slow, thenHoldForDuration: hold)
        }

        drag(-24, hold: 0.1)
        XCTAssertEqual(editor.value as? String, "echo up_$((6*7))", "a pull short of 40 pt sends nothing")
        XCTAssertFalse(app.descendants(matching: .any)["Paste"].exists, "a drag up never opens the options")

        let samples = sampleArrow(app) { drag(-90, hold: 2.0) }
        let arrow = try XCTUnwrap(samples.last(where: { $0.label == "Send and keep open" }), "the arrow shows while the pull is held: \(samples)")
        let icon = try XCTUnwrap(arrow.icon, "the arrow carries its icon")
        XCTAssertLessThanOrEqual(icon.maxY, arrow.button.minY, "the arrow comes out of Send's top edge, its icon clear of the finger: icon \(icon), Send \(arrow.button)")
        XCTAssertTrue((arrow.button.minX...arrow.button.maxX).contains(icon.midX), "and points straight up from Send: icon \(icon), Send \(arrow.button)")
        wait(for: [expectation(for: NSPredicate(format: "value == %@", ""), evaluatedWith: editor)], timeout: 5)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "the keyboard stays")
        XCTAssertTrue(editor.isHittable, "and so does the Scratchpad")
        XCTAssertFalse(app.descendants(matching: .any)["send-pull-arrow"].exists, "the arrow goes with the release")
    }

    /// SCRATCH-61c: a pull left on Send with a draft shows the "Send and read" arrow; past 40 pt, releasing sends the draft with Enter and
    /// folds the keyboard and the Scratchpad, as a tap does.
    func testAPullLeftOnSendSendsTheDraftAndEntersReadMode() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        app.buttons["Scratchpad"].tap()
        let editor = app.textViews["scratch-text"], send = app.buttons["dock-action"]
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        editor.typeText("echo left_$((6*7))")
        let samples = sampleArrow(app, shot: "left") {
            let start = send.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: -90, dy: 0)), withVelocity: .slow, thenHoldForDuration: 1.5)
        }
        let arrow = try XCTUnwrap(samples.last(where: { $0.label == "Send and read" }), "the arrow shows while the pull is held: \(samples)")
        let icon = try XCTUnwrap(arrow.icon, "the arrow carries its icon")
        XCTAssertLessThanOrEqual(icon.maxX, arrow.button.minX, "the arrow comes out of Send's leading edge: icon \(icon), Send \(arrow.button)")
        XCTAssertFalse(app.descendants(matching: .any)["Paste"].exists, "a pull opens no options")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "the keyboard folds")
        XCTAssertFalse(editor.isHittable, "the Scratchpad folds")
        app.buttons["Scratchpad"].tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        XCTAssertEqual(editor.value as? String, "", "the draft was sent")
    }

    /// SCRATCH-61c: the arrow points straight along its pull however the finger slants; only its faint shadow follows the slant.
    func testTheArrowStaysStraightWhenTheFingerSlants() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        app.buttons["Scratchpad"].tap()
        let editor = app.textViews["scratch-text"], send = app.buttons["dock-action"]
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        editor.typeText("echo slant")
        let samples = sampleArrow(app, shot: "slant") {
            let start = send.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: -20, dy: -30)), withVelocity: .slow, thenHoldForDuration: 1.5)
        }
        let held = try XCTUnwrap(samples.last, "the arrow shows: \(samples)")
        let icon = try XCTUnwrap(held.icon, "the arrow carries its icon")
        XCTAssertEqual(held.label, "Send and keep open")
        XCTAssertEqual(icon.midX, held.button.midX, accuracy: 2, "the icon lies straight up from where the finger began, not along the slant: icon \(icon), Send \(held.button)")
        XCTAssertEqual(editor.value as? String, "echo slant", "a pull short of 40 pt sends nothing")
    }

    /// SCRATCH-61c: once the options are out the pull arrow stays away, even where the finger, on its way to them, lies nearer up than left.
    func testHoldingOpenTheOptionsKeepsThePullArrowAway() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        app.buttons["Scratchpad"].tap()
        let editor = app.textViews["scratch-text"], send = app.buttons["dock-action"]
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        editor.typeText("echo held")
        let frames = try optionFrames(app)
        let samples = sampleArrow(app) { try? choose("Send without Enter", from: frames, app) }
        XCTAssertTrue(samples.isEmpty, "no arrow while the options are out: \(samples)")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "the release ran the option, not the send pull, so the keyboard stays")
        wait(for: [expectation(for: NSPredicate(format: "value == %@", ""), evaluatedWith: editor)], timeout: 5)  // Send without Enter delivered the draft
    }

    /// Stash keeps the draft in the history without sending it, empties the editor and says so; Prev scratch brings it back.
    func testTheStashOptionKeepsTheDraftForLaterWithoutSendingIt() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        app.buttons["Scratchpad"].tap()
        let editor = app.textViews["scratch-text"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        editor.typeText("echo stashed_$((6*7))")
        try choose("Stash", from: try optionFrames(app), app)
        XCTAssertTrue(app.staticTexts["Stashed. Prev scratch brings it back."].waitForExistence(timeout: 3), "a toast says it worked")
        try shot("stash-toast")
        XCTAssertEqual(editor.value as? String, "", "the editor is empty")
        try choose("Prev scratch", from: try optionFrames(app), app)
        XCTAssertEqual(editor.value as? String, "echo stashed_$((6*7))", "Prev scratch brings the stashed draft back")
    }

    /// SCRATCH-77f: an option is an icon alone, and a tag names it only while the finger is on it, left of the options and clear of the
    /// finger; a disabled option gets its tag too.
    func testAnOptionIsNamedByATagOnlyWhileTheFingerIsOnIt() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.openScratchpad(app)
        let frames = try optionFrames(app), send = app.buttons["dock-action"]
        let photos = try XCTUnwrap(frames["Photo library"]), next = try XCTUnwrap(frames["Next scratch"])
        let optionsLeft = frames.values.map(\.minX).min() ?? 0
        let tags = app.descendants(matching: .any).matching(identifier: "option-tag")
        let held = CGPoint(x: send.frame.midX, y: send.frame.midY)
        func centre(_ frame: CGRect) -> CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
        var seen = [(label: String, frame: CGRect)?](), afterwards = -1
        // The finger slides between its points: it rests on Photos from 1.2 s to 2.8 s, on Next scratch (disabled, as a fresh tab has no
        // history) from 3.2 s to 4.4 s, and has left the options by 5.2 s.
        try MultiTouch.play([MultiTouch.Finger(down: held, moves: [(held, 0.6), (centre(photos), 1.2), (centre(photos), 2.8), (centre(next), 3.2),
                                                                   (centre(next), 4.4), (CGPoint(x: 20, y: send.frame.minY + 10), 5.2)], lift: 6.2)]) {
            for wait in [2.0, 1.8] {
                Thread.sleep(forTimeInterval: wait)
                seen.append(tags.count == 1 ? (tags.firstMatch.label, tags.firstMatch.frame) : nil)
            }
            Thread.sleep(forTimeInterval: 1.8)
            afterwards = tags.count
        }
        let onPhotos = try XCTUnwrap(seen.first ?? nil, "a tag names the option under the finger")
        XCTAssertEqual(onPhotos.label, "Photos")
        XCTAssertLessThanOrEqual(onPhotos.frame.maxX, optionsLeft, "the tag stands left of the options: \(onPhotos.frame) against \(frames)")
        XCTAssertEqual(onPhotos.frame.midY, photos.midY, accuracy: 3, "level with the option it names")
        let onNext = try XCTUnwrap(seen.last ?? nil, "a disabled option is named too")
        XCTAssertEqual(onNext.label, "Next scratch")
        XCTAssertEqual(afterwards, 0, "no tag once the finger has left the options")
        XCTAssertLessThanOrEqual(photos.width, 44, "an option is an icon alone, not a labelled cell")
    }

    /// SCRATCH-61c: a finger that leaves the open options downward gets the down pull back, with its arrow, and releasing it enters read mode.
    func testLeavingTheOptionsDownwardGivesTheDownPullBack() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        app.buttons["Scratchpad"].tap()
        let send = app.buttons["dock-action"]
        XCTAssertTrue(app.textViews["scratch-text"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        let samples = sampleArrow(app) {
            let start = send.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: 0, dy: send.frame.height / 2 + 60)), withVelocity: .slow, thenHoldForDuration: 1.0)
        }
        XCTAssertTrue(samples.contains { $0.label == "Read mode" }, "below Send the down pull's arrow is back: \(samples)")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "and releasing it enters read mode")
    }

    /// SCRATCH-61c: with the Scratchpad stowed, a pull left on the button shows the Enter arrow left of it and, past 40 pt, presses Enter in the
    /// terminal: the command typed there runs. A shorter pull presses nothing.
    func testAPullLeftOnTheStowedButtonPressesEnter() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let send = app.buttons["dock-action"]
        send.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        let marker = "/tmp/pmx-enter-\(UUID().uuidString)"
        app.typeText("touch \(marker)")
        func drag(_ dx: CGFloat, hold: TimeInterval) {
            let start = send.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: dx, dy: 0)), withVelocity: .slow, thenHoldForDuration: hold)
        }
        drag(-24, hold: 0.1)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker), "a pull short of 40 pt presses nothing")

        let samples = sampleArrow(app, shot: "enter") { drag(-90, hold: 2.0) }
        let arrow = try XCTUnwrap(samples.last(where: { $0.label == "Press Enter" }), "the arrow shows while the pull is held: \(samples)")
        let icon = try XCTUnwrap(arrow.icon, "the arrow carries its icon")
        XCTAssertLessThanOrEqual(icon.maxX, arrow.button.minX, "the arrow comes out of the button's leading edge, its icon clear of the finger: icon \(icon), button \(arrow.button)")
        let ran = expectation(for: NSPredicate { _, _ in FileManager.default.fileExists(atPath: marker) }, evaluatedWith: nil)
        wait(for: [ran], timeout: 5)
        try? FileManager.default.removeItem(atPath: marker)
        XCTAssertEqual(app.buttons["Scratchpad"].value as? String, "Collapsed", "the Scratchpad stays stowed")
    }

    /// A draft left in a stowed Scratchpad goes with a pull left, as an open one's does: it runs, and the draft is gone (SCRATCH-61d).
    func testAPullLeftOnTheStowedButtonSendsTheDraftItHolds() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let box = app.buttons["Scratchpad"], editor = app.textViews["scratch-text"], send = app.buttons["dock-action"]
        box.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        let marker = "/tmp/pmx-stowed-\(UUID().uuidString)"
        editor.typeText("touch \(marker)")
        box.tap()
        XCTAssertEqual(box.value as? String, "Collapsed")
        let start = send.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: -90, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.3)
        let ran = expectation(for: NSPredicate { _, _ in FileManager.default.fileExists(atPath: marker) }, evaluatedWith: nil)
        wait(for: [ran], timeout: 5)
        try? FileManager.default.removeItem(atPath: marker)
        box.tap()
        XCTAssertEqual(editor.value as? String, "", "the sent draft is gone")
    }

    /// The options open on a 0.3 s hold, and a pull left or down still acts once they are out (SCRATCH-61c).
    func testAPullLeftAfterTheOptionsOpenStillSends() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let editor = app.textViews["scratch-text"], send = app.buttons["dock-action"]
        app.buttons["Scratchpad"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        let marker = "/tmp/pmx-held-\(UUID().uuidString)"
        editor.typeText("touch \(marker)")
        let held = CGPoint(x: send.frame.midX, y: send.frame.midY)
        var opened = false
        try MultiTouch.play([MultiTouch.Finger(down: held, moves: [(held, 0.6), (CGPoint(x: held.x - 90, y: held.y), 1.4)], lift: 1.8)]) {
            Thread.sleep(forTimeInterval: 0.5)
            opened = app.descendants(matching: .any)["Scratchpad options"].exists
        }
        XCTAssertTrue(opened, "0.5 s into the hold the options are out")
        let ran = expectation(for: NSPredicate { _, _ in FileManager.default.fileExists(atPath: marker) }, evaluatedWith: nil)
        wait(for: [ran], timeout: 5)
        try? FileManager.default.removeItem(atPath: marker)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "and the pull enters read mode")
    }

    /// SCRATCH-61c: a pull up from the stowed button shows the arrow above it with the Scratchpad icon, and the arrow is gone with the release.
    func testAPullUpOnTheStowedButtonShowsTheOpenScratchpadArrowAboveIt() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let send = app.buttons["dock-action"], editor = app.textViews["scratch-text"]
        let samples = sampleArrow(app) {
            let start = send.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -90)), withVelocity: .slow, thenHoldForDuration: 2)
        }
        let seen = try XCTUnwrap(samples.last(where: { $0.label == "Open Scratchpad" }), "the arrow shows during the pull: \(samples)")
        let icon = try XCTUnwrap(seen.icon, "the arrow carries its icon")
        XCTAssertLessThanOrEqual(icon.maxY, seen.button.minY, "the icon stands above the button, clear of the finger on it: icon \(icon), Send \(seen.button)")
        XCTAssertTrue(editor.waitForExistence(timeout: 3), "the pull still opens the Scratchpad")
        XCTAssertFalse(app.descendants(matching: .any)["send-pull-arrow"].exists, "the arrow goes with the release")
    }

    /// Samples the pull arrow while `during` runs, every 250 ms: its name, its icon's frame, the Send button's frame and whether the system
    /// keyboard's keys are on screen; with `name`, a screenshot of each sample too.
    private func sampleArrow(_ app: XCUIApplication, shot name: String? = nil, during: () -> Void) -> [(label: String, frame: CGRect, icon: CGRect?, button: CGRect, keys: Bool)] {
        let arrow = app.descendants(matching: .any).matching(identifier: "send-pull-arrow").firstMatch, send = app.buttons["dock-action"]
        var count = 0
        return sample({
            guard let seen = try? arrow.snapshot(), let button = try? send.snapshot() else { return nil }
            count += 1
            if let name { try? self.shot("\(name)-\(count)") }
            return (seen.label, seen.frame, seen.children.first?.frame, button.frame, app.keyboards.keys.firstMatch.exists)
        }, during: during)
    }

    /// With the keyboard out the pull still follows the finger one-to-one, and the grip stays under it.
    func testPullingTheGripWithTheScratchpadKeyboardOutFollowsTheFinger() throws { try pullGripWithKeyboard(terminalKeyboard: false) }

    /// The same when the terminal holds the keyboard.
    func testPullingTheGripWithTheTerminalKeyboardOutFollowsTheFinger() throws { try pullGripWithKeyboard(terminalKeyboard: true) }

    private func pullGripWithKeyboard(terminalKeyboard: Bool) throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let grip = app.buttons["Scratchpad"], editor = app.textViews["scratch-text"]
        // A tap on the stowed box gives the editor the keyboard; a pull leaves it with the terminal.
        if terminalKeyboard { app.buttons["dock-action"].tap(); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5)); Fixture.openScratchpad(app) }
        else { grip.tap() }
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        let compact = editor.frame.height, gripBefore = grip.frame.midY
        let start = grip.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let lock = NSLock(); var samples = [(height: CGFloat, grip: CGFloat)]()
        let sampled = DispatchGroup()
        DispatchQueue.global().async(group: sampled) {
            for _ in 0..<16 { Thread.sleep(forTimeInterval: 0.2); let h = editor.frame.height, g = grip.frame.midY; lock.lock(); samples.append((h, g)); lock.unlock() }
        }
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -120)), withVelocity: .slow, thenHoldForDuration: 2)
        sampled.wait()
        lock.lock(); defer { lock.unlock() }
        // While the finger holds 120 pt up, the editor is 120 taller and the grip is 120 higher, both at the same moment.
        XCTAssertTrue(samples.contains { abs($0.height - (compact + 120)) < 12 && abs($0.grip - (gripBefore - 120)) < 12 }, "start: compact \(compact), grip \(gripBefore); samples \(samples)")
    }

    /// Paste is one of the Send options: text goes into the draft at the cursor, an image becomes a thumbnail, an unreadable image gives its text.
    func testThePasteOptionInsertsTextOrAttachesImages() throws {
        UIPasteboard.general.items = []
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.openScratchpad(app)
        let editor = app.textViews["scratch-text"]
        func paste() throws {
            // The Scratchpad grows when a thumbnail joins it, which moves Send and the options with it.
            try choose("Paste", from: try optionFrames(app), app)
            // The app waits on the pasteboard while iOS asks, so the answer comes from SpringBoard; a clipboard this app wrote itself needs none.
            let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Paste"]
            if allow.waitForExistence(timeout: 3) { allow.tap() }
        }

        UIPasteboard.general.string = "from the clipboard"
        try paste()
        XCTAssertEqual(editor.value as? String, "from the clipboard", "the option inserts the text")

        UIPasteboard.general.items = [[UTType.png.identifier: screenshotLike().pngData()!], [UTType.utf8PlainText.identifier: " and more"]]
        try paste()
        XCTAssertTrue(app.descendants(matching: .any)["attachment-1"].waitForExistence(timeout: 5), "an image on the clipboard becomes a thumbnail")
        XCTAssertEqual(editor.value as? String, "from the clipboard and more", "the text item beside the image is pasted into the draft too")
        try shot("paste-1-image")

        UIPasteboard.general.items = [[UTType.png.identifier: Data([0, 1, 2, 3]), UTType.utf8PlainText.identifier: " plus text"]]
        try paste()
        XCTAssertEqual((editor.value as? String)?.hasSuffix(" plus text"), true, "an image that cannot be read gives its text instead")
        XCTAssertFalse(app.staticTexts["That is not an image"].exists, "no wrong complaint about the clipboard")
        XCTAssertFalse(app.descendants(matching: .any)["attachment-2"].exists, "nothing unreadable becomes a thumbnail")
        try shot("paste-2-unreadable-image")

        UIPasteboard.general.items = []
        app.buttons["attachment-remove-1"].tap()
        pullUpToSend(app)
        let emptied = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == ''"), object: editor)
        XCTAssertEqual(XCTWaiter().wait(for: [emptied], timeout: 10), .completed, "sending empties the draft, so the next test starts clean")
    }

    /// Photos and Files are Send options too: each opens its picker.
    func testThePhotosAndFilesOptionsOpenTheirPickers() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.openScratchpad(app)
        for (option, picker) in [("Photo library", "Photos picker"), ("Files", "Files picker")] {
            try choose(option, from: try optionFrames(app), app)
            let cancel = app.buttons["Cancel"]
            XCTAssertTrue(cancel.waitForExistence(timeout: 10), "\(option) opens the \(picker)")
            try shot("picker-\(option.prefix(5))")
            cancel.tap()
            XCTAssertTrue(app.buttons["dock-action"].waitForExistence(timeout: 5))
        }
    }

    /// A maximized Scratchpad leaves no room above the action button, so the options stand over its editor, wholly beside the button and on screen.
    func testMaximizedTheOptionsStandOverTheEditorBesideTheActionButton() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.openScratchpad(app)
        let editor = app.textViews["scratch-text"], send = app.buttons["dock-action"]
        try choose("Expand scratchpad", from: try optionFrames(app), app)
        Thread.sleep(forTimeInterval: 1)
        let frames = try optionFrames(app, shot: "scratch-maximized-menu")
        let screen = app.windows.firstMatch.frame
        for label in Self.optionLabels where label != "Expand scratchpad" {
            let frame = try XCTUnwrap(frames[label])
            XCTAssertFalse(frame.isEmpty, "\(label) shows")
            XCTAssertLessThanOrEqual(frame.maxX, send.frame.minX, "\(label) leaves the button uncovered")
            XCTAssertTrue(screen.contains(frame), "\(label) is on screen")
        }
        XCTAssertGreaterThan(editor.frame.height, 300, "the Scratchpad is maximized")
    }

    func testDraftSendsWithEnterImagesGoToTheTerminalHistoryBrowsesAndStowHandsTheKeyboardOver() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let editor = app.textViews["scratch-text"]
        try shot("scratch-0-stowed")
        app.buttons["Scratchpad"].tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 3) && editor.isHittable, "a tap opens the Scratchpad")

        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "a tap opens the Scratchpad with the keyboard for its editor")
        UIPasteboard.general.string = "clear; echo scratch_sent_$((6*7))"
        pasteIntoEditor(app)
        XCTAssertEqual(editor.value as? String, "clear; echo scratch_sent_$((6*7))", "text paste stays in the draft")
        try shot("scratch-1-draft")
        pullUpToSend(app)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "value == ''"), evaluatedWith: editor)], timeout: 5), .completed, "a delivered send leaves an empty draft")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "the keyboard stays open after a pull up sends")
        try shot("scratch-2-sent")

        let png = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).pngData { context in
            UIColor.systemPink.setFill(); context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        UIPasteboard.general.items = [[UTType.png.identifier: png, UTType.utf8PlainText.identifier: "https://example.com/not-this"]]
        pasteIntoEditor(app)
        XCTAssertTrue(app.descendants(matching: .any)["attachment-1"].waitForExistence(timeout: 5), "a pasted image waits as a thumbnail until Send")
        XCTAssertEqual(editor.value as? String, "", "an image paste leaves the draft untouched")
        try shot("scratch-3-image")
        app.buttons["attachment-remove-1"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["attachment-1"].waitForNonExistence(timeout: 3), "× removes it")

        // Hold Send: the options stand in three columns of three, left of the action button and above the Scratchpad's top border.
        let send = app.buttons["dock-action"]
        let frames = try optionFrames(app, shot: "scratch-4-menu")
        XCTAssertEqual(Set(frames.keys).count, 9)
        for (label, frame) in frames {
            XCTAssertFalse(frame.isEmpty, "\(label) is on screen while Send is held")
            XCTAssertLessThanOrEqual(frame.maxX, send.frame.minX, "\(label) leaves Send, under the finger, and the way up from it uncovered")
            XCTAssertLessThan(frame.maxY, editor.frame.minY, "\(label) is above the Scratchpad's top border")
        }
        XCTAssertEqual(Set(frames.values.map { Int($0.minX.rounded()) }).count, 3, "three columns")
        XCTAssertEqual(Set(frames.values.map { Int($0.minY.rounded()) }).count, 3, "three rows")
        XCTAssertLessThan(try XCTUnwrap(frames["Prev scratch"]).minY, try XCTUnwrap(frames["Send and press Enter"]).minY, "the sends are the row nearest the finger")
        // Slide onto the top-left option, Prev scratch: the editor shows the sent text again.
        try choose("Prev scratch", from: frames, app)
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
