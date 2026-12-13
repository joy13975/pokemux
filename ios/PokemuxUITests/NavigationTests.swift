import XCTest

/// Drives the sidebar, its dialogs, the inbox, the host dialog and the tab actions against the fixture's workspace.
final class NavigationTests: XCTestCase {
    private func shot(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(try Fixture.env("PMX_SHOT_DIR"))/\(name).png"))
    }

    func testSidebarWorkspaceMenuCreateCloseConfirmInboxAndHost() throws {
        let app = try Fixture.launch()
        XCTAssertFalse(app.buttons["Open sidebar"].exists || app.buttons["App menu"].exists, "the header buttons are hidden in portrait on a phone")
        Fixture.openSidebar(app)
        try shot("nav-0-sidebar")
        XCTAssertTrue(app.staticTexts["Tailscale"].exists, "the status line is fixed text")
        XCTAssertTrue(app.buttons["Inbox"].exists && app.buttons["Host"].exists && app.buttons["Lock"].exists, "the footer buttons")

        // The row's ··· button opens the workspace menu.
        let actions = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Actions for '")).firstMatch
        XCTAssertTrue(actions.exists)
        actions.tap()
        XCTAssertTrue(app.buttons["Rename workspace"].waitForExistence(timeout: 3), "the workspace menu offers Rename workspace")
        XCTAssertTrue(app.buttons["Close workspace"].exists && app.buttons["New workspace"].exists)
        try shot("nav-1-workspace-menu")

        // Close asks first; Cancel closes nothing.
        app.buttons["Close workspace"].tap()
        XCTAssertTrue(app.staticTexts["Close workspace?"].waitForExistence(timeout: 3), "closing asks for confirmation")
        try shot("nav-2-close-confirm")
        app.buttons["Cancel"].tap()
        XCTAssertFalse(app.staticTexts["Close workspace?"].exists)

        // The plus asks what to create, then opens a prefilled name prompt; Cancel creates nothing.
        app.buttons["Create workspace or group"].tap()
        XCTAssertTrue(app.buttons["New workspace group"].waitForExistence(timeout: 3), "the plus asks what to create")
        try shot("nav-3-create")
        app.buttons["New workspace"].tap()
        let field = app.textFields["name-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertEqual(field.value as? String, "New workspace", "the prompt is prefilled")
        try shot("nav-4-name-prompt")
        app.buttons["Cancel"].tap()

        // Inbox and Host.
        app.buttons["Inbox"].tap()
        XCTAssertTrue(app.staticTexts["You’re caught up."].waitForExistence(timeout: 3), "an empty inbox says so")
        app.buttons["Close"].tap()
        app.buttons["Host"].tap()
        XCTAssertTrue(app.staticTexts["Live terminal stream connected."].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Reconnect"].exists)
        try shot("nav-5-host")
        app.buttons["Close"].tap()
    }

    /// gestures.md GEST-28 to GEST-33: a pull from a screen edge drags its drawer out and opens it at half or more.
    func testEdgePullsOpenTheDrawersOnlyPastHalfWay() throws {
        let app = try Fixture.launch()
        let window = app.windows.firstMatch
        let sidebar = app.buttons["Create workspace or group"], menu = app.buttons["Settings"]
        func pull(from: CGFloat, to: CGFloat) {
            window.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.45)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.45)))
            Thread.sleep(forTimeInterval: 0.8)
        }
        pull(from: 0.01, to: 0.15)
        XCTAssertFalse(sidebar.exists, "a short pull from the left edge springs back")
        pull(from: 0.01, to: 0.7)
        XCTAssertTrue(sidebar.waitForExistence(timeout: 3), "a long pull from the left edge opens the sidebar")
        try shot("edge-0-left")
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(sidebar.waitForNonExistence(timeout: 3))
        pull(from: 0.99, to: 0.85)
        XCTAssertFalse(menu.exists, "a short pull from the right edge springs back")
        pull(from: 0.99, to: 0.3)
        XCTAssertTrue(menu.waitForExistence(timeout: 3), "a long pull from the right edge opens the app menu")
        try shot("edge-1-right")
    }

    /// A drawer cannot sit above the system keyboard, so the keyboard steps aside while a drawer is out and returns after; and a pulled drawer
    /// carries on from where the finger left it instead of sliding in again from its edge.
    func testTheKeyboardStepsAsideForADrawerAndTheDrawerCarriesOnFromThePull() throws {
        let app = try Fixture.launch()
        let window = app.windows.firstMatch
        Fixture.showKeyboard(app)
        let plus = app.buttons["Create workspace or group"]
        // Pull the sidebar out to 70% of its width and let go: the keyboard goes, and the drawer is already mostly out right after release.
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.45)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.45)))
        let atRelease = plus.exists ? plus.frame.midX : -1000
        try shot("drawer-0-just-released")
        XCTAssertGreaterThan(atRelease, 120, "the plus button is already well inside the screen right after release (it was \(atRelease)), not sliding in from the edge")
        XCTAssertTrue(plus.waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "the keyboard steps aside while the sidebar is out")
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.3)).tap()
        XCTAssertTrue(plus.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "and comes back when the sidebar is gone")
    }

    /// The keyboard goes whichever way the sidebar comes out and whichever field had it.
    func testTheKeyboardStepsAsideForASidebarOpenedByALongSwipeWithTheTerminalOrTheScratchpadTyping() throws {
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        let window = app.windows.firstMatch
        let plus = app.buttons["Create workspace or group"]
        func openByLongSwipe() {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.45)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.45)))
            XCTAssertTrue(plus.waitForExistence(timeout: 3), "the sidebar opens")
        }
        func closeByScrim() {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.3)).tap()
            XCTAssertTrue(plus.waitForNonExistence(timeout: 3))
        }
        Fixture.showKeyboard(app)
        openByLongSwipe()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "the terminal's keyboard steps aside for a long swipe")
        closeByScrim()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        Fixture.hideKeyboard(app)

        app.buttons["Scratchpad"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        openByLongSwipe()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "the Scratchpad's keyboard steps aside too")
        try shot("drawer-scratch-open")
        closeByScrim()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "and comes back")
    }

    /// gestures.md GEST-43: dragging an open drawer toward its edge follows the finger; half or more out keeps it, less closes it.
    func testDraggingAnOpenSidebarClosedOnlyPastHalfWayAndTheScrimClosesIt() throws {
        let app = try Fixture.launch()
        let window = app.windows.firstMatch
        let close = app.buttons["Create workspace or group"]
        Fixture.openSidebar(app)
        // A short drag toward the edge (under half the drawer width) springs back open, also when it starts on a workspace row, which it
        // must not open: a contact that moved is not a tap (GEST-7).
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Actions for '")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: -3, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -42, dy: 0)))
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertTrue(close.exists, "a short drag leaves the sidebar open")
        try shot("nav-9-sidebar-kept")
        // A drag past half closes it.
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.3)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.3)))
        XCTAssertTrue(close.waitForNonExistence(timeout: 3), "a long drag toward the edge closes the sidebar")
        Fixture.openSidebar(app)
        // Tapping the scrim, beside the sidebar, closes it too.
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 3), "the scrim closes the sidebar")
    }

    /// navigation.md NAV-73, NAV-74: hold a tab 350 ms, drag it past another tab's midpoint, and it lands after it and becomes the selected tab.
    func testDraggingATabPastAnotherMovesItThereAndSelectsIt() throws {
        let app = try Fixture.launch()
        let initial = tabs(app)
        XCTAssertEqual(initial.count, 3, "the fixture workspace has three tabs")
        initial[0].tap()
        Thread.sleep(forTimeInterval: 1)
        try shot("tabdrag-0-before")
        let first = initial[0].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let lastFrame = initial[2].frame
        // Past the last tab's midpoint: its right half.
        let target = first.withOffset(CGVector(dx: lastFrame.minX + lastFrame.width * 0.8 - initial[0].frame.midX, dy: 0))
        first.press(forDuration: 1.0, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0.6)
        Thread.sleep(forTimeInterval: 1.5)
        try shot("tabdrag-1-after")
        XCTAssertEqual(selectedTab(app), 2, "the moved tab is now last and selected")
    }

    /// The top bar's tabs, left to right.
    private func tabs(_ app: XCUIApplication) -> [XCUIElement] {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Terminal'")).allElementsBoundByIndex
            .filter { $0.frame.minY < 140 && $0.frame.height > 30 }.sorted { $0.frame.minX < $1.frame.minX }
            .reduce(into: [XCUIElement]()) { list, element in if list.last.map({ abs($0.frame.minX - element.frame.minX) < 2 }) != true { list.append(element) } }
    }

    private func selectedTab(_ app: XCUIApplication) -> Int? { tabs(app).firstIndex { $0.value as? String == "selected" || $0.isSelected } }

    /// NAV-29a: back in a workspace, the tab last shown there shows again, not cmux's selected tab (the first, as Pokemux never changes it).
    func testReturningToAWorkspaceShowsTheTabLastShownThere() throws {
        let app = try Fixture.launch()
        try makeWorkspaces(["PmxTestReturn"])
        tabs(app)[2].tap()
        Fixture.openSidebar(app)
        let other = app.staticTexts["PmxTestReturn"]
        XCTAssertTrue(other.waitForExistence(timeout: 10))
        other.tap()
        wait(for: [expectation(for: NSPredicate { _, _ in self.tabs(app).count == 1 }, evaluatedWith: nil)], timeout: 5)
        Fixture.openSidebar(app)
        app.staticTexts["Pokemux live browser test"].tap()
        wait(for: [expectation(for: NSPredicate { _, _ in self.tabs(app).count == 3 }, evaluatedWith: nil)], timeout: 5)
        XCTAssertEqual(selectedTab(app), 2)
        try shot("workspace-return")
    }

    func testSteeringReturnsToTheExactTabFromASingleTabWorkspace() throws {
        let app = try Fixture.launch()
        continueAfterFailure = false
        try makeWorkspaces(["PmxTestJump"])
        tabs(app)[2].tap()
        Fixture.openSidebar(app)
        let other = app.staticTexts["PmxTestJump"]
        XCTAssertTrue(other.waitForExistence(timeout: 10))
        other.tap()
        wait(for: [expectation(for: NSPredicate { _, _ in self.tabs(app).count == 1 }, evaluatedWith: nil)], timeout: 5)
        let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.38, dy: 0.55))
        let picture = expectation(description: "Armed jump")
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
            do { try self.shot("jump-armed") } catch { XCTFail(error.localizedDescription) }
            picture.fulfill()
        }
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 115, dy: -80)), withVelocity: .slow, thenHoldForDuration: 1.5)
        wait(for: [picture], timeout: 3)
        wait(for: [expectation(for: NSPredicate { _, _ in self.tabs(app).count == 3 }, evaluatedWith: nil)], timeout: 5)
        XCTAssertEqual(selectedTab(app), 2)
        try shot("jump-return")
    }

    /// navigation.md NAV-46, NAV-50, NAV-55: hold a workspace row, drop it above another, and cmux reorders them. The test makes its own two
    /// workspaces and closes both at the end, so nothing is left in the user's cmux.
    func testDraggingAWorkspaceAboveAnotherReordersThem() throws {
        let app = try Fixture.launch()
        try makeWorkspaces(["PmxTestOne", "PmxTestTwo"])
        Fixture.openSidebar(app)
        let one = app.buttons["Actions for PmxTestOne"], two = app.buttons["Actions for PmxTestTwo"]
        XCTAssertTrue(one.waitForExistence(timeout: 10) && two.exists)
        XCTAssertLessThan(two.frame.minY, one.frame.minY, "a new workspace is listed above the one before it")
        try shot("wsdrag-0-before")
        // Hold DragOne's row, then drop it on the upper half of DragTwo's row.
        let from = one.coordinate(withNormalizedOffset: CGVector(dx: -4, dy: 0.5))
        let to = two.coordinate(withNormalizedOffset: CGVector(dx: -4, dy: 0.1))
        from.press(forDuration: 0.7, thenDragTo: to)
        wait(for: [expectation(for: NSPredicate { _, _ in one.frame.minY < two.frame.minY }, evaluatedWith: nil)], timeout: 5)
        try shot("wsdrag-1-after")
        XCTAssertTrue(app.buttons["Create workspace or group"].exists, "a drop does not select a workspace, so the sidebar stays open")
    }

    private func isPinned(_ app: XCUIApplication, _ name: String) -> Bool {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS 'Pinned'", name)).firstMatch.exists
    }

    /// Pinning from the menu, and a drop across the line between pinned and unpinned workspaces pins or unpins what it moves.
    func testPinFromTheMenuAndDropsAcrossThePinnedLineChangeThePin() throws {
        let app = try Fixture.launch()
        try makeWorkspaces(["PmxTestOne", "PmxTestTwo", "PmxTestThree"])
        Fixture.openSidebar(app)
        let one = app.buttons["Actions for PmxTestOne"], two = app.buttons["Actions for PmxTestTwo"], three = app.buttons["Actions for PmxTestThree"]
        XCTAssertTrue(one.waitForExistence(timeout: 10) && two.exists && three.exists)
        XCTAssertFalse(isPinned(app, "PmxTestOne") || isPinned(app, "PmxTestTwo"), "a new workspace is not pinned")

        one.tap()
        XCTAssertTrue(app.buttons["Pin workspace"].waitForExistence(timeout: 3), "the workspace menu offers Pin workspace")
        app.buttons["Pin workspace"].tap()
        XCTAssertTrue(app.buttons["Create workspace or group"].waitForExistence(timeout: 3))
        let pinnedOne = NSPredicate { _, _ in self.isPinned(app, "PmxTestOne") }
        wait(for: [expectation(for: pinnedOne, evaluatedWith: nil)], timeout: 10)
        XCTAssertLessThan(one.frame.minY, two.frame.minY, "a pinned workspace is listed above an unpinned one")
        one.tap()
        XCTAssertTrue(app.buttons["Unpin workspace"].waitForExistence(timeout: 3), "a pinned workspace's menu offers Unpin workspace")
        app.buttons["Unpin workspace"].tap()
        let unpinnedOne = NSPredicate { _, _ in !self.isPinned(app, "PmxTestOne") }
        wait(for: [expectation(for: unpinnedOne, evaluatedWith: nil)], timeout: 10)
        one.tap()
        app.buttons["Pin workspace"].tap()
        wait(for: [expectation(for: pinnedOne, evaluatedWith: nil)], timeout: 10)
        try shot("pin-0-one-pinned")

        // Dropping the unpinned Two on the lower half of the pinned One pins it; the line is amber while the finger is over it.
        let capture = DispatchQueue.global()
        capture.asyncAfter(deadline: .now() + 2.2) { try? self.shot("pin-1-crossing-pins") }
        two.coordinate(withNormalizedOffset: CGVector(dx: -4, dy: 0.5)).press(forDuration: 0.7, thenDragTo: one.coordinate(withNormalizedOffset: CGVector(dx: -4, dy: 0.9)), withVelocity: .slow, thenHoldForDuration: 2.5)
        wait(for: [expectation(for: NSPredicate { _, _ in self.isPinned(app, "PmxTestTwo") }, evaluatedWith: nil)], timeout: 10)
        try shot("pin-2-two-pinned")
        XCTAssertLessThan(one.frame.minY, two.frame.minY, "Two landed after One")

        // Dropping the pinned One on the upper half of the unpinned Three unpins it.
        capture.asyncAfter(deadline: .now() + 2.2) { try? self.shot("pin-3-crossing-unpins") }
        one.coordinate(withNormalizedOffset: CGVector(dx: -4, dy: 0.5)).press(forDuration: 0.7, thenDragTo: three.coordinate(withNormalizedOffset: CGVector(dx: -4, dy: 0.1)), withVelocity: .slow, thenHoldForDuration: 2.5)
        wait(for: [expectation(for: NSPredicate { _, _ in !self.isPinned(app, "PmxTestOne") }, evaluatedWith: nil)], timeout: 10)
        try shot("pin-4-one-unpinned")
        XCTAssertLessThan(one.frame.minY, three.frame.minY, "One landed before Three")
        XCTAssertTrue(isPinned(app, "PmxTestTwo"), "Two stays pinned")
    }

    /// The sidebar list scrolls when it holds more rows than fit, also after a row was held and let go without dragging.
    func testASidebarListLongerThanTheScreenScrollsAndStillScrollsAfterAHold() throws {
        let app = try Fixture.launch()
        try makeWorkspaces((1...10).map { "PmxTestScroll\($0)" })
        Fixture.openSidebar(app)
        let last = app.buttons["Actions for PmxTestScroll1"]
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        let before = last.frame.minY
        try shot("sbscroll-0-top")
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)))
        Thread.sleep(forTimeInterval: 1)
        try shot("sbscroll-1-scrolled")
        XCTAssertLessThan(last.frame.minY, before - 40, "dragging up scrolls the list")
        // Hold a row without moving, release, then scroll again.
        let row = last  // on screen after the scroll; a row scrolled off would put the press on whatever lies at its coordinates
        row.coordinate(withNormalizedOffset: CGVector(dx: -4, dy: 0.5)).press(forDuration: 0.8)
        Thread.sleep(forTimeInterval: 0.5)
        let mid = last.frame.minY
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8)))
        Thread.sleep(forTimeInterval: 1)
        try shot("sbscroll-2-after-hold")
        XCTAssertGreaterThan(last.frame.minY, mid + 40, "the list still scrolls after a hold")
    }

    /// navigation.md NAV-65: a strip with more tabs than fit scrolls sideways under the finger. It adds tabs to the fixture's workspace, so it is
    /// named to run after the tests that count tabs.
    func testWideTabStripScrollsSideways() throws {
        let app = try Fixture.launch()
        let window = app.windows.firstMatch
        for n in 1...5 {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
            app.buttons["New terminal tab"].tap()
            let field = app.textFields["name-field"]
            XCTAssertTrue(field.waitForExistence(timeout: 3))
            field.typeText("Wide\(n)")
            app.buttons["Create"].tap()
            XCTAssertTrue(field.waitForNonExistence(timeout: 10))
        }
        func tabs() -> [XCUIElement] {
            app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Wide' OR label == 'Terminal'")).allElementsBoundByIndex
                .filter { $0.frame.minY < 140 && $0.frame.height > 30 }.sorted { $0.frame.minX < $1.frame.minX }
        }
        let first = tabs()[0]
        let before = first.frame.minX
        try shot("tabscroll-0")
        // The strip is already at its right end (the new tab is selected); drag along it to the right to reveal the first tabs.
        let row = first.frame.midY
        let height = window.frame.height
        // Drag toward whichever end has more tabs hidden: right when the strip is scrolled along, left when it sits at its first tab.
        let towardsStart = before < -1
        let from: CGFloat = towardsStart ? 0.2 : 0.8, to: CGFloat = towardsStart ? 0.8 : 0.2
        let strip = window.coordinate(withNormalizedOffset: CGVector(dx: from, dy: row / height))
        strip.press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: to, dy: row / height)))
        Thread.sleep(forTimeInterval: 1)
        try shot("tabscroll-1")
        let after = tabs()[0].frame.minX
        XCTAssertTrue(towardsStart ? after > before + 20 : after < before - 20, "the strip scrolled under the finger (\(before) to \(after))")
    }

    func testHoldingATabOpensItsActionsOnReleaseAndDoubleTapRenames() throws {
        let app = try Fixture.launch()
        let tabs = app.otherElements.matching(NSPredicate(format: "label == 'Terminal'"))
        let tab = tabs.firstMatch.exists ? tabs.firstMatch : app.buttons.matching(NSPredicate(format: "label == 'Terminal'")).firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "tabs are in the strip")
        try shot("nav-6-tabs")
        tab.doubleTap()
        XCTAssertTrue(app.textFields["name-field"].waitForExistence(timeout: 3), "a double tap opens Rename tab")
        XCTAssertTrue(app.staticTexts["Rename tab"].exists)
        try shot("nav-8-rename-tab")
        app.buttons["Cancel"].tap()
        // The system menu never reports its animation done, so any touch sent while it is open waits 60 s; the test ends with it open.
        // A touch through SpringBoard's screen opens it without waiting for the app to idle afterwards.
        let screen = XCUIApplication(bundleIdentifier: "com.apple.springboard").coordinate(withNormalizedOffset: .zero)
        screen.withOffset(CGVector(dx: tab.frame.midX, dy: tab.frame.midY)).press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["Close tab"].waitForExistence(timeout: 3), "a hold shows the tab's actions")
        XCTAssertTrue(app.buttons["Rename"].exists && app.buttons["Move left"].exists && app.buttons["Move right"].exists)
        try shot("nav-7-tab-actions")
    }

    /// The Mac closes the workspace the phone shows, in a workspace of this test's own so the fixture's tabs and its closed-tab list stay as
    /// they were. The stream ends and its retry meets 404; the app must take the tree and move on, not sit on "connection lost" retrying a tab
    /// that is gone (terminal.md TERM-34a).
    func testAWorkspaceClosedOnTheMacWhileShownMovesTheAppToAnotherOne() throws {
        let fixtureWorkspace = try Fixture.env("PMX_WORKSPACE")
        let windowId = try windowContaining(fixtureWorkspace)
        let made = try Fixture.api("POST", "manage", ["action": "new-workspace", "window_id": windowId, "name": "PmxGoneWorkspace"])
        let workspace = try XCTUnwrap(made["workspace_id"] as? String), surface = try XCTUnwrap(made["surface_id"] as? String)
        let app = try Fixture.launch(workspace: workspace, surface: surface)
        let banner = app.staticTexts["Output paused · connection lost. Input disabled."]
        XCTAssertFalse(banner.exists)
        _ = try Fixture.api("POST", "action", ["action": "close", "workspace_id": workspace, "surface_id": surface])
        Thread.sleep(forTimeInterval: 12)
        XCTAssertFalse(banner.exists, "the app left the closed workspace and shows a live tab")
        XCTAssertTrue(app.buttons["dock-action"].isEnabled)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(try Fixture.env("PMX_SHOT_DIR"))/closed-workspace-moves-on.png"))
    }

    private func windowContaining(_ workspace: String) throws -> String {
        let windows = try Fixture.api("GET", "tree")["windows"] as? [[String: Any]]
        return try XCTUnwrap(windows?.first { ($0["workspaces"] as? [[String: Any]])?.contains { $0["id"] as? String == workspace } == true }?["id"] as? String)
    }

    /// Makes workspaces in the fixture's window through the server, about 6 s faster per row than the sidebar's create flow, which
    /// testSidebarWorkspaceMenuCreateCloseConfirmInboxAndHost covers. Whatever fails, they are unpinned and closed when the test ends,
    /// so no row is left under a later test's touches.
    private func makeWorkspaces(_ names: [String]) throws {
        let windowId = try windowContaining(try Fixture.env("PMX_WORKSPACE"))
        addTeardownBlock { [self] in
            let workspaces = try Fixture.api("GET", "tree")["windows"].flatMap { $0 as? [[String: Any]] }?.first { $0["id"] as? String == windowId }?["workspaces"] as? [[String: Any]]
            for workspace in workspaces ?? [] where names.contains(workspace["title"] as? String ?? "") {
                let target: [String: Any] = ["window_id": windowId, "workspace_id": try XCTUnwrap(workspace["id"])]
                // cmux refuses to close a pinned workspace.
                _ = try Fixture.api("POST", "manage", target.merging(["action": "set-pinned", "pinned": false]) { $1 })
                _ = try Fixture.api("POST", "manage", target.merging(["action": "close-workspace", "confirmed": true]) { $1 })
            }
        }
        for name in names { _ = try Fixture.api("POST", "manage", ["action": "new-workspace", "window_id": windowId, "name": name]) }
    }

    /// NAV-93a: Recover last closed tab reopens the tab closed in this workspace, under its name, and a second tap finds nothing left. The tab
    /// is made and closed through the server, since a new tab starts the Mac's own shell, whose output keeps the app from ever going idle.
    func testRecoverLastClosedTabReopensTheTabClosedInThisWorkspace() throws {
        let app = try Fixture.launch()
        let window = app.windows.firstMatch
        let workspace = try Fixture.env("PMX_WORKSPACE")
        let windowId = try windowContaining(workspace)
        let made = try Fixture.api("POST", "manage", ["action": "new-tab", "window_id": windowId, "workspace_id": workspace, "name": "RecoverMe"])
        let madeId = try XCTUnwrap(made["surface_id"] as? String)
        _ = try Fixture.api("POST", "action", ["action": "close", "workspace_id": workspace, "surface_id": madeId])

        func openMenu() { window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))) }
        openMenu()
        app.buttons["Recover last closed tab"].tap()
        XCTAssertTrue(app.buttons["RecoverMe"].waitForExistence(timeout: 10), "recovery brings the tab back under its name")
        openMenu()
        app.buttons["Recover last closed tab"].tap()
        XCTAssertTrue(app.staticTexts["No closed tabs to recover in this workspace"].waitForExistence(timeout: 5), "a second recovery finds nothing left in this workspace")
        // The recovered tab is closed again so the workspace ends as it began.
        let after = try Fixture.api("GET", "tree")
        let recovered = (after["windows"] as? [[String: Any]])?.flatMap { $0["workspaces"] as? [[String: Any]] ?? [] }.first { $0["id"] as? String == workspace }
        let recoveredId = try XCTUnwrap(((recovered?["panes"] as? [[String: Any]])?.flatMap { $0["surfaces"] as? [[String: Any]] ?? [] })?.first { $0["title"] as? String == "RecoverMe" }?["id"] as? String)
        _ = try Fixture.api("POST", "action", ["action": "close", "workspace_id": workspace, "surface_id": recoveredId])
    }
}
