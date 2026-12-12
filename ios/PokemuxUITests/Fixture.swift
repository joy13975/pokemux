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

    /// A request to the fixture's server as the signed-in app.
    static func api(_ method: String, _ path: String, _ body: [String: Any]? = nil) throws -> [String: Any] {
        var request = URLRequest(url: URL(string: "\(try env("PMX_ORIGIN"))/api/\(path)")!)
        request.httpMethod = method
        request.setValue("pokemux=\(try env("PMX_SESSION"))", forHTTPHeaderField: "Cookie")
        if let body {
            request.setValue(try env("PMX_ORIGIN"), forHTTPHeaderField: "Origin")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        var result: (Data?, URLResponse?, Error?) = (nil, nil, nil)
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { result = ($0, $1, $2); done.signal() }.resume()
        done.wait()
        let status = (result.1 as? HTTPURLResponse)?.statusCode ?? 0
        let data = try XCTUnwrap(result.0, "\(path) failed: \(String(describing: result.2))")
        XCTAssertEqual(status, 200, "\(path): \(String(decoding: data, as: UTF8.self))")
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    /// Types `text` into the fixture surface named by `surfaceKey` through the server, for setup that is not about the keyboard: typing
    /// a command on the simulator's keyboard costs 6 s or more.
    static func input(_ text: String, to surfaceKey: String) throws {
        _ = try api("POST", "action", ["action": "input", "workspace_id": try env("PMX_WORKSPACE"), "surface_id": try env(surfaceKey), "text": text])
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

    /// Opens the Scratchpad without the keyboard, as a short pull up on it does; a tap would bring the keyboard up for it (SCRATCH-19a).
    static func openScratchpad(_ app: XCUIApplication) {
        let box = app.buttons["Scratchpad"], start = box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -60)))
        XCTAssertTrue(app.textViews["scratch-text"].waitForExistence(timeout: 3), "a pull up opens the Scratchpad")
        XCTAssertEqual(box.value as? String, "Expanded")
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
