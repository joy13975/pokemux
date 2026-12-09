import XCTest
@testable import Pokemux

/// The direction of a drag on Send chooses its pull: within 45° of down, left or up (scratchpad.md SCRATCH-61c).
final class SendPullTests: XCTestCase {
    func testAPullIsThePullWhoseDirectionTheDragIsWithin45DegreesOf() {
        XCTAssertEqual(SendPull.zone(CGSize(width: 2, height: 8)), .down)
        XCTAssertEqual(SendPull.zone(CGSize(width: -8, height: 2)), .left)
        XCTAssertEqual(SendPull.zone(CGSize(width: 0, height: -20)), .up)
        XCTAssertEqual(SendPull.zone(CGSize(width: -40, height: -30)), .left, "a diagonal nearer left than up is left")
        XCTAssertEqual(SendPull.zone(CGSize(width: -30, height: -40)), .up)
        XCTAssertEqual(SendPull.zone(CGSize(width: -8, height: 8)), .down, "a tie goes to vertical")
        XCTAssertEqual(SendPull.zone(CGSize(width: 8, height: -8)), .up)
    }

    func testADragToTheRightOrUnderTheSlopIsNoPull() {
        XCTAssertNil(SendPull.zone(CGSize(width: 40, height: 0)))
        XCTAssertNil(SendPull.zone(CGSize(width: 12, height: 8)), "more right than down")
        XCTAssertNil(SendPull.zone(CGSize(width: 0, height: 5)), "under the 6 pt slop")
        XCTAssertNil(SendPull.zone(CGSize(width: -5, height: 0)))
    }

    private func mode(_ drag: CGSize, held: Bool = false, inMenu: Bool = false, menu: Bool = true) -> SendPull.Mode {
        SendPull.mode(drag, held: held, inMenu: inMenu, menuAvailable: menu) { $0 == .down ? .readMode : $0 == .left ? .sendAndRead : nil }
    }

    func testThePullFollowsTheFingerAcrossTheBorderBetweenZones() {
        XCTAssertEqual(mode(CGSize(width: -40, height: 60)), .pull(.down, .readMode))
        XCTAssertEqual(mode(CGSize(width: -61, height: 60)), .pull(.left, .sendAndRead), "past 45° the same drag becomes the left pull")
        XCTAssertEqual(mode(CGSize(width: -40, height: 60)), .pull(.down, .readMode), "and back")
    }

    func testTheOptionsAndAPullNeverShowTogether() {
        XCTAssertEqual(mode(CGSize(width: -10, height: -40)), .menu, "a drag up opens the options")
        XCTAssertEqual(mode(CGSize(width: -120, height: -40), inMenu: true), .menu, "a finger on its way to or in the options keeps them, whatever its angle")
        XCTAssertEqual(mode(CGSize(width: -120, height: -40)), .pull(.left, .sendAndRead), "a finger that leaves them sideways gets the left pull")
        XCTAssertEqual(mode(CGSize(width: 0, height: 100)), .pull(.down, .readMode), "and one that leaves them downward the down pull")
        XCTAssertEqual(mode(CGSize(width: 30, height: 0)), .menu, "a drag right opens the options")
        XCTAssertEqual(mode(.zero, held: true), .menu, "so does holding still")
        XCTAssertEqual(mode(.zero), .none)
        XCTAssertEqual(mode(CGSize(width: 0, height: -40), menu: false), .none, "no options while the Scratchpad is closed")
    }

    /// The options stand above Send, their right edge on its right edge, 6 pt clear of its top.
    func testTheOptionsHoldTheFingerFromSendAllTheWayToThem() {
        let send = CGRect(x: 0, y: 0, width: 69, height: 123), options = CGRect(x: 69 - 284, y: -6 - 172, width: 284, height: 172)
        func holds(_ x: CGFloat, _ y: CGFloat) -> Bool { SendPull.optionsHold(CGPoint(x: x, y: y), options: options, button: send) }
        XCTAssertTrue(holds(-100, -100), "inside the options")
        XCTAssertTrue(holds(34, 60), "on Send")
        XCTAssertTrue(holds(-3, -3), "in the gap between them")
        XCTAssertTrue(holds(-60, 0), "on the way from Send's middle to the bottom-left option")
        XCTAssertFalse(holds(-60, 100), "beside Send's bottom, where a pull goes left")
        XCTAssertFalse(holds(34, 160), "below Send")
        XCTAssertFalse(holds(-260, 0), "far out to the left")
    }

    func testTheGaugeFillsOverTheCommitDistanceAndArmsWhenFull() {
        let commit = DockMetrics.commitDistance
        func state(_ down: CGFloat) -> SendPull.State { SendPull.state(CGSize(width: 0, height: down), zone: .down, action: .readMode, shorterSide: 390) }
        XCTAssertEqual(state(0).progress, 0)
        XCTAssertEqual(state(commit / 2).progress, 0.5, accuracy: 0.001)
        XCTAssertEqual(state(commit).progress, 1)
        XCTAssertEqual(state(300).progress, 1, "never past full")
        XCTAssertEqual(state(-10).progress, 0)
        XCTAssertFalse(state(commit - 1).armed)
        XCTAssertTrue(state(commit).armed)
    }
}

/// A drag left on Send commits at a fifth of the shorter side of the view, whichever of the two actions it does (scratchpad.md SCRATCH-61b).
final class SendSwipeTests: XCTestCase {
    func testTheLeftPullCommitsAtAFifthOfTheShorterSideOfTheView() {
        XCTAssertEqual(SendPull.sendDistance(shorterSide: 390), 78, accuracy: 0.001)
        func state(_ left: CGFloat) -> SendPull.State { SendPull.state(CGSize(width: -left, height: 0), zone: .left, action: .sendAndRead, shorterSide: 390) }
        XCTAssertEqual(state(39).progress, 0.5, accuracy: 0.001)
        XCTAssertEqual(state(500).progress, 1)
        XCTAssertFalse(state(77).armed)
        XCTAssertTrue(state(78).armed)
    }
}

/// A pull down on Send enters read mode: the keyboard, the Scratchpad and the shortcuts all fold, and the draft stays (scratchpad.md SCRATCH-61a).
@MainActor
final class ReadModeTests: XCTestCase {
    private func state(keyboardOnScreen: Bool) -> (KeyboardState, Scratchpad) {
        UserDefaults.standard.removeObject(forKey: Scratchpad.defaultsKey)
        let keyboard = KeyboardState(), scratchpad = Scratchpad()
        scratchpad.size = .compact
        scratchpad.text = "draft"
        keyboard.stripShown = true
        keyboard.panelOpen = true
        if keyboardOnScreen {
            NotificationCenter.default.post(name: UIResponder.keyboardWillShowNotification, object: nil, userInfo: [UIResponder.keyboardFrameEndUserInfoKey: CGRect(x: 0, y: 500, width: 390, height: 300)])
        }
        return (keyboard, scratchpad)
    }

    private func assertFolded(_ keyboard: KeyboardState, _ scratchpad: Scratchpad, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(scratchpad.size, .stowed, "the Scratchpad is stowed", file: file, line: line)
        XCTAssertFalse(scratchpad.editing, "the editor gave up the keyboard", file: file, line: line)
        XCTAssertFalse(keyboard.wanted, "the terminal does not take the keyboard over", file: file, line: line)
        XCTAssertFalse(keyboard.stripShown, "the shortcut strip is stowed", file: file, line: line)
        XCTAssertFalse(keyboard.panelOpen, "the keys panel is closed", file: file, line: line)
        XCTAssertEqual(scratchpad.text, "draft", "the draft is kept", file: file, line: line)
    }

    func testReadModeFoldsWhatTheScratchpadEditorHeldAndKeepsTheDraft() {
        let (keyboard, scratchpad) = state(keyboardOnScreen: true)
        scratchpad.editing = true
        keyboard.enterReadMode(scratchpad: scratchpad)
        assertFolded(keyboard, scratchpad)
    }

    func testReadModeFoldsWhatTheTerminalHeld() {
        let (keyboard, scratchpad) = state(keyboardOnScreen: true)
        keyboard.wanted = true
        keyboard.enterReadMode(scratchpad: scratchpad)
        assertFolded(keyboard, scratchpad)
    }
}
