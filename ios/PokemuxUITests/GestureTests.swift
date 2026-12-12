import XCTest

/// Drives touch gestures on the terminal and saves screenshots for the checks in scripts/sim-gestures.sh.
final class GestureTests: XCTestCase {
    private func shot(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(try Fixture.env("PMX_SHOT_DIR"))/\(name).png"))
    }

    private func drag(_ app: XCUIApplication, from: CGVector, to: CGVector) {
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: from).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: to))
        Thread.sleep(forTimeInterval: 1)
    }

    func testScrollbackScrollsOnThePrimaryScreen() throws {
        let app = try Fixture.launch()
        Fixture.showKeyboard(app)
        for line in 0..<60 { app.typeText("line\(line)\n") }
        Thread.sleep(forTimeInterval: 1.5)
        try shot("scroll-0-bottom")
        Fixture.hideKeyboard(app)
        drag(app, from: CGVector(dx: 0.5, dy: 0.3), to: CGVector(dx: 0.5, dy: 0.7))
        try shot("scroll-1-after-swipe-down")
    }

    func testShortSwipeSwitchesTabAndLongSwipeOpensSidebar() throws {
        let app = try Fixture.launch()
        try shot("swipe-0-start")
        let sidebarRow = app.buttons.matching(NSPredicate(format: "label CONTAINS 'live browser test'")).firstMatch
        XCTAssertFalse(sidebarRow.exists)
        // A short swipe toward the adjacent tab switches to it; which side that is depends on where the fixture's tab sits in the strip.
        let tabs = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Terminal'")).allElementsBoundByIndex
            .filter { $0.frame.minY < 140 && $0.frame.height > 30 }.sorted { $0.frame.minX < $1.frame.minX }
        let selected = tabs.firstIndex { $0.isSelected } ?? 0
        if selected < tabs.count / 2 {
            drag(app, from: CGVector(dx: 0.7, dy: 0.5), to: CGVector(dx: 0.6, dy: 0.5))
        } else {
            drag(app, from: CGVector(dx: 0.6, dy: 0.5), to: CGVector(dx: 0.7, dy: 0.5))
        }
        try shot("swipe-1-after-short")
        drag(app, from: CGVector(dx: 0.1, dy: 0.5), to: CGVector(dx: 0.9, dy: 0.5))
        Thread.sleep(forTimeInterval: 0.5)
        try shot("swipe-2-after-long-right")
        XCTAssertTrue(sidebarRow.waitForExistence(timeout: 3), "a long swipe right must open the sidebar")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Recover last closed tab"].waitForNonExistence(timeout: 3))
        drag(app, from: CGVector(dx: 0.9, dy: 0.5), to: CGVector(dx: 0.3, dy: 0.5))
        Thread.sleep(forTimeInterval: 0.5)
        try shot("swipe-3-after-long-left")
        XCTAssertTrue(app.buttons["Recover last closed tab"].waitForExistence(timeout: 3), "a long swipe left must open the menu")
    }

    /// Holds a swipe from the right edge toward the left by `points`, and takes `name`'s screenshot while the finger is still down.
    private func holdSwipe(_ app: XCUIApplication, points: CGFloat, shot name: String) throws {
        let window = app.windows.firstMatch
        let width = window.frame.width
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.9 - points / width, dy: 0.5))
        let picture = XCTestExpectation(description: name)
        var failure: Error?
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) {
            do { try self.shot(name) } catch { failure = error }
            picture.fulfill()
        }
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 2.5)
        wait(for: [picture], timeout: 5)
        if let failure { throw failure }
    }

    /// GEST-15a and GEST-17 to GEST-18: past the tab zone the chip stays armed while its outline fills toward the break-away, and past
    /// the break the drawer follows the finger faded. Releasing in the plateau switches tab and opens nothing.
    func testTheChipOutlineFillsTowardTheBreakAwayAndTheDrawerFadesIn() throws {
        let app = try Fixture.launch()
        let menu = app.buttons["Recover last closed tab"]
        try holdSwipe(app, points: 55, shot: "plateau-1-outline-third")
        XCTAssertFalse(menu.exists, "inside the tab plateau no drawer is out")
        try holdSwipe(app, points: 90, shot: "plateau-2-outline-most")
        XCTAssertFalse(menu.exists, "just before the break-away no drawer is out")
        try holdSwipe(app, points: 118, shot: "plateau-3-drawer-fading")
        XCTAssertTrue(menu.waitForExistence(timeout: 3), "a release past the break-away opens the menu however faint")
        try shot("plateau-4-opened")
    }

    /// GEST-13 on iOS: the tab chip is an arrow in a tab, with no text, named "Previous tab" or "Next tab" and never by the tab.
    func testTheTabChipShowsOnlyAnIconNamedPreviousOrNextTab() throws {
        let app = try Fixture.launch()
        let window = app.windows.firstMatch
        var names = Set<String>(), sawText = false
        for (from, to) in [(0.9, 0.8), (0.1, 0.2)] {
            let watcher = DispatchGroup()
            DispatchQueue.global().async(group: watcher) {
                Thread.sleep(forTimeInterval: 1.2)
                let labels = app.descendants(matching: .any).matching(identifier: "swipe-chip").allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty }
                names.formUnion(labels)
                sawText = sawText || app.staticTexts["Previous tab"].exists || app.staticTexts["Next tab"].exists
                if !labels.isEmpty { try? self.shot("tab-chip-\(from)") }
            }
            window.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 2)
            watcher.wait()
        }
        XCTAssertFalse(names.isEmpty, "a swipe toward a neighbour shows the chip")
        XCTAssertTrue(names.isSubset(of: ["Previous tab", "Next tab"]), "the chip is named by direction, not by the tab: \(names)")
        XCTAssertFalse(sawText, "the chip shows no text")
    }

    /// GEST-69: a swipe made with a second finger down abandons itself. The same swipe with one finger breaks away into the menu. A second
    /// finger landing mid-swipe is covered by `AbandonedSwipeTests`: the synthesizer cannot land one late without a stray touch.
    func testASecondFingerAbandonsASwipeAndTheOneFingerSwipeOpensTheMenu() throws {
        let app = try Fixture.launch()
        let window = app.windows.firstMatch.frame
        let menu = app.buttons["Recover last closed tab"]
        let chip = app.descendants(matching: .any)["swipe-chip"]
        func point(_ fx: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: window.width * fx, y: y) }
        // One finger from near the right edge pulling left 130 pt, which is past the drawer's break-away (100 pt on this screen).
        let swipe = MultiTouch.Finger(down: point(0.9, window.height * 0.5), moves: [(point(0.9, window.height * 0.5).applying(.init(translationX: -130, y: 0)), 1.0)], lift: 1.6)
        try MultiTouch.play([swipe])
        XCTAssertTrue(menu.waitForExistence(timeout: 3), "with one finger the swipe opens the menu")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 3))

        // The same swipe, with a second finger down on the top bar.
        let second = MultiTouch.Finger(down: point(0.8, 65), lift: 1.8)
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.2) { try? self.shot("abandon-1-second-finger-down") }
        try MultiTouch.play([swipe, second])
        Thread.sleep(forTimeInterval: 0.5)
        try shot("abandon-2-after-release")
        XCTAssertFalse(menu.exists, "a second finger abandons the swipe, so nothing opens")
        XCTAssertFalse(chip.exists, "and no chip is left behind")
    }

    /// Puts the shell tab in a full-screen application that takes the wheel and echoes it, then drags one finger down the terminal for
    /// 2 s over 300 pt, with a second finger down on the top bar for the whole drag when `secondFinger` is set (GEST-60).
    private func wheelDrag(secondFinger: Bool, zoomed: Bool, name: String) throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let window = app.windows.firstMatch
        Fixture.showKeyboard(app)
        app.typeText("printf '\\033[?1049h\\033[?1000h\\033[?1006h'; seq 1 60 | sed 's/$/ ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcdefghijklmnopqrstuvwxyz/'; cat -v\n")
        Thread.sleep(forTimeInterval: 2)
        Fixture.hideKeyboard(app)
        if zoomed { window.pinch(withScale: 2.4, velocity: 2); Thread.sleep(forTimeInterval: 1) }
        try shot("\(name)-0-before")
        let frame = window.frame
        let finger = MultiTouch.Finger(down: CGPoint(x: frame.width * 0.5, y: frame.height * 0.3), moves: [(CGPoint(x: frame.width * 0.35, y: frame.height * 0.3 + 300), 2.0)], lift: 2.1)
        var fingers = [finger]
        if secondFinger { fingers.append(MultiTouch.Finger(down: CGPoint(x: frame.width * 0.8, y: 65), lift: 2.2)) }
        try MultiTouch.play(fingers)
        Thread.sleep(forTimeInterval: 1.5)
        try shot("\(name)-1-after")
    }

    func testWheelDragWithOneFingerSendsWheelStepsTheWholeWay() throws {
        try wheelDrag(secondFinger: false, zoomed: false, name: "wheel-one")
    }

    func testASecondFingerStopsWheelStepsAndPansTheContentLocally() throws {
        try wheelDrag(secondFinger: true, zoomed: false, name: "wheel-two")
    }

    func testASecondFingerPansAZoomedTerminalInsteadOfSendingWheelSteps() throws {
        try wheelDrag(secondFinger: true, zoomed: true, name: "wheel-zoomed")
    }

    /// gestures.md GEST-9: a zoomed terminal pans before a swipe pulls anything; only travel past the edge opens the sidebar.
    func testAZoomedTerminalPansBeforeItPullsTheSidebar() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let window = app.windows.firstMatch
        Fixture.showKeyboard(app)
        app.typeText("clear; echo 0123456789012345678901234567890123456789012345678901234567890123456789\n")
        Fixture.hideKeyboard(app)
        window.pinch(withScale: 2.4, velocity: 2)
        Thread.sleep(forTimeInterval: 1)
        try shot("pan-0-zoomed")
        let sidebar = app.buttons["Create workspace or group"]
        // Pulling the content to its right edge uses the travel up as panning, so no drawer opens.
        drag(app, from: CGVector(dx: 0.9, dy: 0.5), to: CGVector(dx: 0.65, dy: 0.5))
        XCTAssertFalse(app.buttons["Settings"].exists, "panning left through the content does not open the app menu")
        try shot("pan-1-panned-left")
        // Back toward the left edge: still panning.
        drag(app, from: CGVector(dx: 0.4, dy: 0.5), to: CGVector(dx: 0.7, dy: 0.5))
        XCTAssertFalse(sidebar.exists, "panning back through the content does not open the sidebar")
        // Now at the left edge, a long pull right is overscroll and opens the sidebar.
        drag(app, from: CGVector(dx: 0.05, dy: 0.5), to: CGVector(dx: 0.95, dy: 0.5))
        XCTAssertTrue(sidebar.waitForExistence(timeout: 3), "travel past the edge opens the sidebar")
    }

    func testWheelGoesToAFullScreenApplicationThatTakesTheMouse() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.showKeyboard(app)
        app.typeText("printf '\\033[?1049h\\033[?1000h\\033[?1006h'; cat -v\n")
        Thread.sleep(forTimeInterval: 2)
        Fixture.hideKeyboard(app)
        try shot("wheel-0-before")
        drag(app, from: CGVector(dx: 0.5, dy: 0.3), to: CGVector(dx: 0.5, dy: 0.7))
        Thread.sleep(forTimeInterval: 1)
        try shot("wheel-1-after-swipe-down")
        drag(app, from: CGVector(dx: 0.5, dy: 0.7), to: CGVector(dx: 0.5, dy: 0.3))
        try shot("wheel-2-after-swipe-up")
    }

    func testPinchChangesTheTextSize() throws {
        let app = try Fixture.launch()
        let terminal = app.windows.firstMatch
        Fixture.showKeyboard(app)
        app.typeText("size\n")
        Thread.sleep(forTimeInterval: 1)
        Fixture.hideKeyboard(app)
        try shot("pinch-0-before")
        terminal.pinch(withScale: 1.6, velocity: 1)
        Thread.sleep(forTimeInterval: 1.5)
        try shot("pinch-1-zoomed-in")
        terminal.pinch(withScale: 0.4, velocity: -1)
        Thread.sleep(forTimeInterval: 1.5)
        try shot("pinch-2-zoomed-out")
    }

    func testATapClicksAFullScreenApplicationThatTakesTheMouse() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let terminal = app.windows.firstMatch
        Fixture.showKeyboard(app)
        app.typeText("clear; printf '\\033[?1049h\\033[?1000h\\033[?1006h'; cat -v\n")
        Thread.sleep(forTimeInterval: 2)
        Fixture.hideKeyboard(app)
        Thread.sleep(forTimeInterval: 1)
        terminal.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4)).tap()
        Thread.sleep(forTimeInterval: 1.5)
        try shot("click-0-after-tap")
        Fixture.showShortcuts(app)
        app.buttons["key-Ctrl-C"].tap()
        Fixture.showKeyboard(app)
        app.typeText("printf '\\033[?1000l\\033[?1006l\\033[?1049l'\n")
    }

    /// The paths Safari asked scripts/link-sink.py for, oldest first.
    private func openedPaths() throws -> [String] {
        let text = (try? String(contentsOfFile: try Fixture.env("PMX_LINK_LOG"), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").map(String.init).filter { $0.hasPrefix("/artifact/") }
    }

    /// Prints a link in the given shape, taps rows of it, and compares the address Safari asked for with the whole link every time.
    private func tapsOpenTheWholeLink(shape: String, print command: String, taps: Int = 7) throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let terminal = app.windows.firstMatch, port = try Fixture.env("PMX_LINK_PORT")
        // 150 characters that differ from one another, so a cut, a repeat or a swap shows in the address.
        let tail = (0..<15).map { "seg\($0)-\(String(repeating: String(UnicodeScalar(UInt8(97 + $0))), count: 4))" }.joined(separator: "/")
        let expected = "/artifact/" + tail + "?x=1&y=2"
        // Through the server: typing the 200 characters on the keyboard takes 6 s, and keyboard typing has tests of its own.
        _ = try Fixture.api("POST", "action", ["action": "input", "workspace_id": try Fixture.env("PMX_WORKSPACE"), "surface_id": try Fixture.env("PMX_SHELL_SURFACE"),
                                               "text": "clear; U='http://localhost:\(port)\(expected)'; \(command)\r"])
        Thread.sleep(forTimeInterval: 1.5)
        try shot("link-\(shape)-0-before")
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        var seen = try openedPaths().count
        for tap in 0..<taps {
            terminal.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.24 + 0.043 * Double(tap))).withOffset(CGVector(dx: 24, dy: 0)).tap()
            let deadline = Date().addingTimeInterval(20)
            while try openedPaths().count == seen, Date() < deadline { Thread.sleep(forTimeInterval: 0.3) }
            let paths = try openedPaths()
            XCTAssertEqual(paths.count, seen + 1, "\(shape): tap \(tap) must open a link")
            XCTAssertEqual(paths.last, expected, "\(shape): tap \(tap) must open the whole link")
            seen = paths.count
            if tap == 0 { try shot("link-\(shape)-1-after-tap") }
            app.activate()
            XCTAssertTrue(app.buttons["dock-action"].waitForExistence(timeout: 10))
            Thread.sleep(forTimeInterval: 0.5)
        }
        safari.terminate()
    }

    func testTappingALinkThatTheTerminalWrapsOpensTheWholeLink() throws {
        try tapsOpenTheWholeLink(shape: "soft", print: "for i in $(seq 14); do echo $U; done")
    }

    func testTappingALinkThatAProgramWrapsAtTheEdgeOpensTheWholeLink() throws {
        try tapsOpenTheWholeLink(shape: "hard", print: "for i in $(seq 8); do echo $U | fold -w $COLUMNS; done")
    }

    func testTappingALinkThatAProgramWrapsAndIndentsOpensTheWholeLink() throws {
        try tapsOpenTheWholeLink(shape: "indented", print: "for i in $(seq 8); do echo $U | fold -w $((COLUMNS-2)) | sed 's/^/  /'; done")
    }

    func testSymbolGlyphsDrawAsTextAndOnlyEmojiPresentationAsEmoji() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        Fixture.showKeyboard(app)
        app.typeText("clear; printf '\\ue0a0 \\ue0b0 \\ue0b1 \\ue0b2 \\ue0b3\\n\\u23fa Writing \\u23fa\\ufe0e Text \\u23fa\\ufe0f Emoji\\n\\u273b \\u273d \\u2736 \\u2733 \\u2217 \\u00b7 \\u25cf \\u25d0 \\U0001F600\\n'\n")
        Thread.sleep(forTimeInterval: 2)
        Fixture.hideKeyboard(app)
        Thread.sleep(forTimeInterval: 1)
        try shot("glyphs")
    }
}
