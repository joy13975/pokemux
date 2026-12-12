import XCTest

/// Launches the app against the Pokemux browser fixture. Inputs come from the test runner's environment
/// (`TEST_RUNNER_PMX_*` on the xcodebuild command line); scripts/sim-shots.sh and scripts/sim-keyboard.sh set them.
enum Fixture {
    static func env(_ key: String) throws -> String { try XCTUnwrap(ProcessInfo.processInfo.environment[key], "\(key) is not set") }

    /// `workspace` and `surface` start the app somewhere other than the fixture's own workspace, for a test that must not touch it.
    /// `customizations`, a saved customization record as JSON, replaces the one an earlier test left on the device; by default none.
    static func launch(surfaceKey: String = "PMX_SURFACE", workspace: String? = nil, surface: String? = nil, customizations: String = "{}") throws -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PokemuxOrigin", try env("PMX_ORIGIN"), "-PokemuxSession", try env("PMX_SESSION"),
                               "-PokemuxStartWorkspace", try workspace ?? env("PMX_WORKSPACE"), "-PokemuxStartSurface", try surface ?? env(surfaceKey),
                               // Drafts persist on the device between launches; an empty saved set (the bytes of "{}") starts each test without another's.
                               "-pokemux-scratchpad-tabs", "<7b7d>",
                               "-cmux-pocket-customizations", "<\(Data(customizations.utf8).map { String(format: "%02x", $0) }.joined())>"]
        app.launch()
        XCTAssertTrue(app.buttons["dock-action"].waitForExistence(timeout: 30), "the app did not reach the connected screen")
        return app
    }

    /// Only the dock's keyboard toggle opens the keyboard; a tap on the terminal does not (input.md INPUT-3, INPUT-5).
    static func showKeyboard(_ app: XCUIApplication) {
        app.buttons["dock-action"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the Keyboard toggle must open the keyboard")
    }

    static func hideKeyboard(_ app: XCUIApplication) {
        app.buttons["dock-action"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "the Keyboard toggle must hide the keyboard")
    }

    /// A long swipe right from the screen's left edge area opens the sidebar (navigation.md NAV-5).
    static func openSidebar(_ app: XCUIApplication) {
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertTrue(app.buttons["Create workspace or group"].waitForExistence(timeout: 5), "a long swipe right opens the sidebar")
    }

    /// The strip starts stowed on a phone; its grip shows it.
    static func showShortcuts(_ app: XCUIApplication) {
        app.buttons["Shortcuts"].tap()
        XCTAssertTrue(app.buttons["key-Esc"].waitForExistence(timeout: 3), "the Shortcuts grip must show the strip")
    }
}
