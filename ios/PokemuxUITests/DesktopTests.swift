import XCTest

/// Remote Desktop against the real Pokemux server with `scripts/fake-relay-engine.mjs` standing in for the Mac's engine, so nothing acts on
/// a real screen. The engine appends what it was told to do to PMX_DESKTOP_LOG, which is what these tests read.
final class DesktopTests: XCTestCase {
    private func shot(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(try Fixture.env("PMX_SHOT_DIR"))/\(name).png"))
    }

    private func openSidebar(_ app: XCUIApplication) {
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertTrue(app.buttons["Create workspace or group"].waitForExistence(timeout: 5), "a long swipe right opens the sidebar")
    }

    /// What the engine was told, oldest first, without the acknowledgements.
    private func told() throws -> [[String: Any]] {
        let text = (try? String(contentsOfFile: try Fixture.env("PMX_DESKTOP_LOG"), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }.filter { $0["type"] as? String != "ack" }
    }

    private func acknowledged() throws -> Int {
        let text = (try? String(contentsOfFile: try Fixture.env("PMX_DESKTOP_LOG"), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").filter { $0.contains("\"ack\"") }.count
    }

    /// Waits for the engine to have been told something new since `count` entries, then returns it.
    private func told(after count: Int, atLeast needed: Int = 1, timeout: TimeInterval = 5) throws -> [[String: Any]] {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let all = try told()
            if all.count >= count + needed { return Array(all.dropFirst(count)) }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return Array(try told().dropFirst(count))
    }

    private func summary(_ entries: [[String: Any]]) -> String { entries.map { "\($0["type"] ?? "?")" + ($0["button"].map { " \($0)" } ?? "") }.joined(separator: ", ") }

    private func openDesktop() throws -> XCUIApplication {
        let app = try Fixture.launch()
        openSidebar(app)
        app.buttons["Desktop"].tap()
        XCTAssertTrue(app.otherElements["desktop-stage"].waitForExistence(timeout: 10), "Desktop opens its stage")
        return app
    }

    private func waitUntilReady(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["desktop-status"].waitForNonExistence(timeout: 20), "the status box hides once the first frame is drawn")
    }

    /// DESK-1 to DESK-6, NAV-130: the header, the Mac's picture and the status that goes away with the first frame.
    func testDesktopOpensWithItsHeaderAndStreamsThePicture() throws {
        let app = try openDesktop()
        XCTAssertTrue(app.staticTexts["desktop-status"].exists || app.otherElements["desktop-stage"].exists)
        try shot("desk-0-connecting")
        waitUntilReady(app)
        Thread.sleep(forTimeInterval: 1)
        try shot("desk-1-ready")
        for name in ["Back to terminals", "Open sidebar", "Settings"] { XCTAssertTrue(app.buttons[name].exists, name) }
        XCTAssertTrue(app.staticTexts["Desktop"].exists)
        XCTAssertFalse(app.buttons["App menu"].exists, "the Desktop header has no App menu button")
        XCTAssertGreaterThan(try acknowledged(), 3, "each decoded frame is acknowledged")
        XCTAssertEqual(try told().first?["take"] as? Bool, true, "opening Desktop takes control")
    }

    /// DESK-16 to DESK-19, DESK-22: one finger moves the pointer, a tap clicks, a hold right-clicks, a hold then a move drags.
    func testOneFingerMovesClicksRightClicksAndDrags() throws {
        let app = try openDesktop()
        waitUntilReady(app)
        let stage = app.otherElements["desktop-stage"]
        var seen = try told().count

        stage.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        var entries = try told(after: seen, atLeast: 2)
        XCTAssertEqual(entries.map { $0["type"] as? String }, ["buttonDown", "buttonUp"], "a tap is a left click: \(summary(entries))")
        XCTAssertEqual(entries.first?["button"] as? Int, 1)
        XCTAssertEqual(entries.first?["x"] as? Double, 0.5)
        XCTAssertEqual(entries.first?["y"] as? Double, 0.5)

        seen = try told().count
        stage.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.3)).press(forDuration: 0.05, thenDragTo: stage.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        entries = try told(after: seen, atLeast: 1)
        Thread.sleep(forTimeInterval: 0.5)
        entries = Array(try told().dropFirst(seen))
        XCTAssertTrue(entries.allSatisfy { $0["type"] as? String == "pointerMove" } && !entries.isEmpty, "a drag only moves the pointer: \(summary(entries))")
        let moved = entries.compactMap { $0["x"] as? Double }
        XCTAssertEqual(moved, moved.sorted(), "the pointer moves right with the finger")
        XCTAssertGreaterThan(moved.last ?? 0, 0.7, "a 0.3-wide drag at 1.3x moves the pointer about 0.39 of the screen")
        XCTAssertEqual(entries.last?["y"] as? Double, 0.5, "a horizontal drag keeps the row")
        XCTAssertTrue((stage.value as? String ?? "").hasPrefix("pointer "), "the stage reads out where the pointer is: \(stage.value ?? "nil")")
        try shot("desk-2-dragged")

        seen = try told().count
        stage.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).press(forDuration: 0.8)
        entries = try told(after: seen, atLeast: 2)
        XCTAssertEqual(entries.map { $0["type"] as? String }, ["buttonDown", "buttonUp"], "a hold is a click: \(summary(entries))")
        XCTAssertEqual(entries.first?["button"] as? Int, 3, "a hold then lift without moving is a right click")

        seen = try told().count
        stage.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).press(forDuration: 0.8, thenDragTo: stage.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)))
        Thread.sleep(forTimeInterval: 0.5)
        entries = Array(try told().dropFirst(seen))
        let types = entries.map { $0["type"] as? String }
        XCTAssertEqual(types.first, "buttonDown", "a hold then a move drags with the button down: \(summary(entries))")
        XCTAssertEqual(types.last, "buttonUp")
        XCTAssertEqual(entries.first?["button"] as? Int, 1)
        XCTAssertTrue(types.dropFirst().dropLast().allSatisfy { $0 == "pointerMove" })
    }

    /// DESK-20 to DESK-23: two fingers scroll, spread to zoom, and a two-finger tap right-clicks.
    func testTwoFingersScrollZoomAndRightClick() throws {
        let app = try openDesktop()
        waitUntilReady(app)
        let stage = app.otherElements["desktop-stage"]
        let frame = stage.frame
        let center = CGPoint(x: frame.midX, y: frame.midY)

        var seen = try told().count
        try MultiTouch.play([
            .init(down: CGPoint(x: center.x - 20, y: center.y), moves: [(to: CGPoint(x: center.x - 20, y: center.y + 90), at: 0.35)], lift: 0.4),
            .init(down: CGPoint(x: center.x + 20, y: center.y), moves: [(to: CGPoint(x: center.x + 20, y: center.y + 90), at: 0.35)], lift: 0.4),
        ])
        var entries = try told(after: seen, atLeast: 1)
        XCTAssertTrue(entries.allSatisfy { $0["type"] as? String == "wheel" }, "two fingers moving together scroll: \(summary(entries))")
        XCTAssertTrue(entries.allSatisfy { $0["axis"] as? String == "vertical" && ($0["delta"] as? Int ?? 0) < 0 }, "moving down sends negative deltas")
        XCTAssertGreaterThanOrEqual(entries.compactMap { $0["delta"] as? Int }.reduce(0, +), -1200 * entries.count)
        XCTAssertLessThanOrEqual(abs(entries.compactMap { $0["delta"] as? Int }.reduce(0, +)), 120 * 8, "90 pt of travel is at most 7 steps")
        XCTAssertGreaterThanOrEqual(abs(entries.compactMap { $0["delta"] as? Int }.reduce(0, +)), 120 * 6)

        try MultiTouch.play([
            .init(down: CGPoint(x: center.x - 20, y: center.y), moves: [(to: CGPoint(x: center.x - 90, y: center.y), at: 0.35)], lift: 0.5),
            .init(down: CGPoint(x: center.x + 20, y: center.y), moves: [(to: CGPoint(x: center.x + 90, y: center.y), at: 0.35)], lift: 0.5),
        ])
        Thread.sleep(forTimeInterval: 0.3)
        let value = stage.value as? String ?? ""
        XCTAssertFalse(value.contains("zoom 1.0"), "spreading two fingers zooms in: \(value)")
        try shot("desk-3-zoomed")

        seen = try told().count
        try MultiTouch.play([
            .init(down: CGPoint(x: center.x - 30, y: center.y + 60), lift: 0.1),
            .init(down: CGPoint(x: center.x + 30, y: center.y + 60), lift: 0.1),
        ])
        entries = try told(after: seen, atLeast: 2)
        XCTAssertEqual(entries.map { $0["type"] as? String }, ["buttonDown", "buttonUp"], "a two-finger tap is a click: \(summary(entries))")
        XCTAssertEqual(entries.first?["button"] as? Int, 3, "a two-finger tap is a right click")
    }

    /// INPUT-104, INPUT-105, FLOAT-59: the keyboard, the strip, Paste and Zoom act on the Mac.
    func testTheKeyboardStripPasteAndZoomActOnTheMac() throws {
        let app = try openDesktop()
        waitUntilReady(app)
        let stage = app.otherElements["desktop-stage"]
        var seen = try told().count

        Fixture.showKeyboard(app)
        app.typeText("hi")
        var entries = try told(after: seen, atLeast: 2)
        XCTAssertEqual(entries.map { $0["type"] as? String }, ["text", "text"], "typed text is text events: \(summary(entries))")
        XCTAssertEqual(entries.compactMap { $0["codepoint"] as? Int }, [104, 105])
        try shot("desk-4-typed")

        seen = try told().count
        Fixture.showShortcuts(app)
        app.buttons["key-Esc"].tap()
        entries = try told(after: seen, atLeast: 2)
        XCTAssertEqual(entries.map { $0["type"] as? String }, ["keyDown", "keyUp"], "a strip key is a key press: \(summary(entries))")
        XCTAssertEqual(entries.first?["key"] as? Int, 41, "Escape is HID usage 41")

        seen = try told().count
        app.buttons["key-Ctrl-C"].tap()
        entries = try told(after: seen, atLeast: 4)
        XCTAssertEqual(entries.compactMap { $0["key"] as? Int }, [224, 6, 6, 224], "Ctrl-C is sent directly as Ctrl then c, with no confirmation")
        Fixture.hideKeyboard(app)

        seen = try told().count
        let handle = app.otherElements["Floating functions"].exists ? app.otherElements["Floating functions"] : app.buttons["Floating functions"]
        XCTAssertTrue(handle.waitForExistence(timeout: 3), "the function handle stays available on Desktop (FLOAT-59)")
        handle.tap()
        (app.buttons["Paste"].exists ? app.buttons["Paste"] : app.otherElements["Paste"]).tap()
        // The system asks before an app reads another app's clipboard (floating.md FLOAT-48 keeps that prompt).
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Paste"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        entries = try told(after: seen, atLeast: 5)
        XCTAssertEqual(entries.first?["type"] as? String, "clipboard", "paste puts the text on the Mac's clipboard first")
        XCTAssertEqual(entries.first?["text"] as? String, "pasted_clip_ok")
        XCTAssertEqual(entries.dropFirst().compactMap { $0["key"] as? Int }, [227, 25, 25, 227], "then presses Cmd+V")

        handle.tap()
        (app.buttons["Zoom toggle"].exists ? app.buttons["Zoom toggle"] : app.otherElements["Zoom toggle"]).tap()
        Thread.sleep(forTimeInterval: 0.4)
        XCTAssertTrue((stage.value as? String ?? "").contains("zoom 2.0"), "Zoom toggle zooms the desktop to 2: \(stage.value ?? "nil")")
        try shot("desk-5-zoom-toggle")
    }

    /// NAV-131: Back shows the terminal again, and leaving closes the stream.
    func testBackReturnsToTheTerminalAndReleasesTheStream() throws {
        let app = try openDesktop()
        waitUntilReady(app)
        let seen = try told().count
        app.buttons["Back to terminals"].tap()
        XCTAssertTrue(app.buttons["Keyboard"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.otherElements["desktop-stage"].exists, "the stage is gone")
        XCTAssertTrue(app.buttons["Terminal"].firstMatch.exists || app.staticTexts["Terminal"].firstMatch.exists, "the tab strip is back")
        let entries = try told(after: seen, atLeast: 1)
        XCTAssertEqual(entries.first?["type"] as? String, "releaseAll", "leaving releases anything held")
        try shot("desk-6-back")
    }

    /// DESK-8: another viewer taking control stops this one without a retry.
    func testAnotherViewerTakingControlStopsThisOneWithoutRetrying() throws {
        let app = try openDesktop()
        waitUntilReady(app)
        let taker = URLSession.shared.webSocketTask(with: {
            var request = URLRequest(url: URL(string: "\(try! Fixture.env("PMX_ORIGIN"))/api/desktop/stream?take=1")!)
            request.setValue(try! Fixture.env("PMX_ORIGIN"), forHTTPHeaderField: "Origin")
            request.setValue("nsl1", forHTTPHeaderField: "Sec-WebSocket-Protocol")
            request.setValue("pokemux=\(try! Fixture.env("PMX_SESSION"))", forHTTPHeaderField: "Cookie")
            return request
        }())
        taker.resume()
        let status = app.staticTexts["desktop-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 10), "the first viewer shows why it stopped")
        XCTAssertEqual(status.label, "Control moved to another viewer. Leave Desktop and open it again to take control back.")
        try shot("desk-7-taken")
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(status.label, "Control moved to another viewer. Leave Desktop and open it again to take control back.", "no retry follows")
        taker.cancel(with: .goingAway, reason: nil)
    }

    /// DESK-25 on a real touch: the settings the stage uses are the Settings dialog's Desktop section (NAV-102).
    func testSettingsOpensFromTheDesktopHeaderWithItsDesktopSection() throws {
        let app = try openDesktop()
        waitUntilReady(app)
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Desktop"].waitForExistence(timeout: 5))
        for label in ["Cursor size", "Pan sensitivity", "Pinch sensitivity"] { XCTAssertTrue(app.sliders[label].exists, label) }
        XCTAssertEqual(app.sliders["Cursor size"].value as? String, "12px")
        XCTAssertEqual(app.sliders["Pan sensitivity"].value as? String, "1.3×")
        try shot("desk-8-settings")
    }
}
