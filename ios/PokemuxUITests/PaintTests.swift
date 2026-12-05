import XCTest

/// While the shell keeps printing, the terminal keeps repainting through everything the UI can do around it.
final class PaintTests: XCTestCase {
    private func band() -> Data {
        let image = XCUIScreen.main.screenshot().image
        let rect = CGRect(x: 0, y: image.size.height * 0.13 * image.scale, width: image.size.width * 0.6 * image.scale, height: image.size.height * 0.4 * image.scale)
        return UIImage(cgImage: image.cgImage!.cropping(to: rect)!).pngData()!
    }

    /// The terminal band changes within 2 s.
    private func paints(_ step: String) {
        let before = band(), start = Date()
        while Date().timeIntervalSince(start) < 2 {
            Thread.sleep(forTimeInterval: 0.4)
            if band() != before { return }
        }
        XCTFail("the terminal repaints promptly after: \(step)")
    }

    func testTheTerminalKeepsRepaintingThroughKeyboardScratchpadSidebarAndStrip() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let window = app.windows.firstMatch
        Fixture.showShortcuts(app)
        app.buttons["key-Ctrl-C"].tap()
        Fixture.showKeyboard(app)
        app.typeText("printf '\\033[?1000l\\033[?1006l\\033[?1049l'; clear; seq 1 80; while true; do echo tick $(date +%s.%N); sleep 0.25; done\n")
        Thread.sleep(forTimeInterval: 1)
        paints("the output starts")
        Fixture.hideKeyboard(app); paints("the keyboard hides")
        Fixture.showKeyboard(app); paints("the keyboard shows")
        Fixture.hideKeyboard(app)
        app.buttons["Scratchpad"].tap(); paints("the Scratchpad opens")
        Fixture.showKeyboard(app); paints("the Scratchpad editor takes the keyboard")
        app.typeText("some words typed in the draft"); paints("typing in the Scratchpad")
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.3)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.3)))
        XCTAssertTrue(app.buttons["Create workspace or group"].waitForExistence(timeout: 3))
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.3)).tap()
        XCTAssertTrue(app.buttons["Create workspace or group"].waitForNonExistence(timeout: 3))
        paints("the sidebar closes")
        app.buttons["Scratchpad"].tap(); paints("the Scratchpad stows")
        app.buttons["Shortcuts"].tap(); paints("the strip hides")
        app.buttons["Shortcuts"].tap(); paints("the strip shows")
        window.swipeDown(velocity: .slow); paints("a scroll")
    }

    /// Output arriving while someone reads earlier lines does not move them.
    func testAViewScrolledUpStaysWhereItIsWhileOutputArrives() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.showShortcuts(app)
        app.buttons["key-Ctrl-C"].tap()
        Fixture.showKeyboard(app)
        app.typeText("printf '\\033[?1000l\\033[?1006l\\033[?1049l'; clear; seq 1 100; sleep 6; seq 101 140\n")
        Thread.sleep(forTimeInterval: 2)
        Fixture.hideKeyboard(app)
        app.windows.firstMatch.swipeDown(velocity: .slow)
        Thread.sleep(forTimeInterval: 1)
        let reading = band()
        Thread.sleep(forTimeInterval: 7)
        XCTAssertEqual(band(), reading, "a view scrolled up is not pulled down to the new output")
    }
}
