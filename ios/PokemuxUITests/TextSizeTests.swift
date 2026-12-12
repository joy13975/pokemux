import XCTest

/// The terminal asks the Mac for as many columns as the Text size lets fit, also when the size is changed with the Scratchpad open (TERM-127).
final class TextSizeTests: XCTestCase {
    private func columns(_ app: XCUIApplication, _ file: String) throws -> Int {
        app.typeText("stty size > \(file)")
        app.buttons["Send"].tap()
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if let text = try? String(contentsOfFile: file, encoding: .utf8), let last = text.split(separator: " ").last, let value = Int(last.trimmingCharacters(in: .whitespacesAndNewlines)) { return value }
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTFail("stty size never wrote \(file)")
        return 0
    }

    /// The Settings sheet is still sliding up when the slider first exists, and a drag on a moving thumb moves nothing.
    private func setTextSize(_ app: XCUIApplication, to position: CGFloat) throws {
        let slider = app.sliders["Text size"]
        XCTAssertTrue(slider.waitForExistence(timeout: 3))
        var frame = try XCTUnwrap(try? slider.snapshot().frame)
        let settleDeadline = Date().addingTimeInterval(5)
        while Date() < settleDeadline {
            Thread.sleep(forTimeInterval: 0.3)
            let next = try XCTUnwrap(try? slider.snapshot().frame)
            if next == frame { break }
            frame = next
        }
        slider.adjust(toNormalizedSliderPosition: position)
    }

    /// A new text size asks cmux for a new phone size after a steady fit, and cancels a request still in flight. The toast history must
    /// hold no "has not resized" and no "Waiting for cmux" toast afterwards: cmux did resize, a frame of the new size that arrives before
    /// the answer is not a failure (TERM-135), and a request this app cancelled is not a network failure.
    func testChangingTheTextSizeAfterASteadyFitShowsNoToastAboutCmuxFitting() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let window = app.windows.firstMatch
        func openDrawer() { window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.3)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.3))) }
        // A frame of the old size is held, with "Updating terminal" in the top bar, until one of the new size arrives (TERM-135).
        let updating = app.staticTexts["Updating terminal"]
        XCTAssertTrue(updating.waitForNonExistence(timeout: 10))
        for position in [0.0, 1.0, 0.5] {
            openDrawer()
            app.buttons["Settings"].tap()
            try setTextSize(app, to: position)
            app.buttons["Close"].tap()
            XCTAssertTrue(updating.waitForNonExistence(timeout: 10))
        }
        openDrawer()
        app.buttons["Toast history"].tap()
        XCTAssertTrue(app.staticTexts["Toast history"].waitForExistence(timeout: 3))
        let mismatch = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'has not resized' OR label CONTAINS 'Waiting for cmux'"))
        // The history updates while open, so a toast from a frame that arrives after the hold still shows up here.
        XCTAssertFalse(mismatch.firstMatch.waitForExistence(timeout: 4), "a toast blamed cmux: \(mismatch.allElementsBoundByIndex.map(\.label))")
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(try Fixture.env("PMX_SHOT_DIR"))/resize-toast-history.png"))
    }

    func testATextSizeChosenWithTheScratchpadOpenFitsAtOnce() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let file = "/tmp/pmx/cols-open.txt"
        try? FileManager.default.removeItem(atPath: file)
        app.buttons["Scratchpad"].tap()
        XCTAssertTrue(app.textViews["scratch-text"].waitForExistence(timeout: 3))
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.3)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.3)))
        app.buttons["Settings"].tap()
        try setTextSize(app, to: 0)
        XCTAssertEqual(app.sliders["Text size"].value as? String, "10px")
        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["Updating terminal"].waitForNonExistence(timeout: 10))

        Fixture.showKeyboard(app)
        // Menlo's advance is 0.602 of its size.
        XCTAssertEqual(try columns(app, file), Int(floor(window.frame.width / (10 * 0.6019))))
    }
}
