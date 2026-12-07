import XCTest
@testable import Pokemux

/// A drag down on Send enters read mode; any other drag still opens the Send options (scratchpad.md SCRATCH-61).
final class SendPullTests: XCTestCase {
    func testOnlyADragDownThatIsMoreDownThanSidewaysIsAPullDown() {
        XCTAssertTrue(SendPull.isDownward(CGSize(width: 2, height: 8)))
        XCTAssertTrue(SendPull.isDownward(CGSize(width: -8, height: 8)))
        XCTAssertFalse(SendPull.isDownward(CGSize(width: 0, height: 5)), "under the 6 pt slop")
        XCTAssertFalse(SendPull.isDownward(CGSize(width: 12, height: 8)), "more sideways than down")
        XCTAssertFalse(SendPull.isDownward(CGSize(width: 0, height: -20)), "up opens the options")
    }

    func testTheGaugeFillsOverTheCommitDistanceAndArmsWhenFull() {
        XCTAssertEqual(SendPull.progress(0), 0)
        XCTAssertEqual(SendPull.progress(DockMetrics.commitDistance / 2), 0.5, accuracy: 0.001)
        XCTAssertEqual(SendPull.progress(DockMetrics.commitDistance), 1)
        XCTAssertEqual(SendPull.progress(300), 1, "never past full")
        XCTAssertEqual(SendPull.progress(-10), 0)
        XCTAssertFalse(SendPull.isArmed(DockMetrics.commitDistance - 1))
        XCTAssertTrue(SendPull.isArmed(DockMetrics.commitDistance))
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
