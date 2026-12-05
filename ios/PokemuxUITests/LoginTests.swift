import XCTest

/// A launch with no saved session shows the sign-in screen and stays running; the sign-in sheet cannot open before the app has a window.
final class LoginTests: XCTestCase {
    func testLaunchingSignedOutShowsTheSignInScreenAndStaysRunning() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-PokemuxOrigin", try Fixture.env("PMX_ORIGIN")]
        app.launch()
        // The system sheet asks first and covers the screen, and the app behind it shows "Signing in…" rather than the title.
        let cancel = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 15), "the sign-in sheet appears")
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(app.state, .runningForeground, "the app did not crash")
        cancel.tap()
        // Cancelling leaves the sign-in screen with its reason.
        let title = app.staticTexts["Sign in to your Mac's Pokemux"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "the sign-in screen appears")
        XCTAssertTrue(app.staticTexts["Sign-in cancelled"].waitForExistence(timeout: 5))
        let window = app.windows.firstMatch
        XCTAssertEqual(title.frame.midX, window.frame.midX, accuracy: 1, "the title is centered")
        XCTAssertEqual(app.buttons["Sign in"].frame.midX, window.frame.midX, accuracy: 1, "the button is centered")
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(try Fixture.env("PMX_SHOT_DIR"))/login.png"))
    }
}
