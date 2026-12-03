import XCTest
@testable import Pokemux

final class ModifierStateTests: XCTestCase {
    func testOneTapArmsOneKeyThenReleases() {
        var state = ModifierState()
        state.tapCtrl()
        XCTAssertTrue(state.consumeCtrl())
        XCTAssertFalse(state.consumeCtrl())
    }

    func testSecondTapLocksAndThirdReleases() {
        var state = ModifierState()
        state.tapCtrl(); state.tapCtrl()
        XCTAssertTrue(state.consumeCtrl())
        XCTAssertTrue(state.consumeCtrl())
        state.tapCtrl()
        XCTAssertFalse(state.consumeCtrl())
    }
}

final class InputRoutingTests: XCTestCase {
    func testTypedTextStaysOneInputAndNewlineIsEnter() {
        XCTAssertEqual(InputRouting.route("ls -la\npwd", ctrl: false), [.text("ls -la"), .key("Enter"), .text("pwd")])
    }

    func testCtrlTurnsOnlyTheFirstLetterIntoAKey() {
        XCTAssertEqual(InputRouting.route("Cx", ctrl: true), [.key("Ctrl-c"), .text("x")])
    }

    func testCtrlLeavesNonControlCharactersAsText() {
        XCTAssertEqual(InputRouting.route("日", ctrl: true), [.text("日")])
    }

    func testArrowsAndEscapeAreNamedKeys() {
        XCTAssertEqual(InputRouting.hardwareKey(code: .keyboardUpArrow, characters: "", modifiers: []), "Up")
        XCTAssertEqual(InputRouting.hardwareKey(code: .keyboardEscape, characters: "", modifiers: []), "Escape")
        XCTAssertEqual(InputRouting.hardwareKey(code: .keyboardTab, characters: "\t", modifiers: .shift), "Shift-Tab")
    }

    func testControlLetterIsACtrlKey() {
        XCTAssertEqual(InputRouting.hardwareKey(code: .keyboardC, characters: "c", modifiers: .control), "Ctrl-c")
    }

    func testPlainLettersAndCommandShortcutsAreLeftToTheTextSystem() {
        XCTAssertNil(InputRouting.hardwareKey(code: .keyboardA, characters: "a", modifiers: []))
        XCTAssertNil(InputRouting.hardwareKey(code: .keyboardV, characters: "v", modifiers: .command))
    }
}

@MainActor
final class CompositionTests: XCTestCase {
    func testMarkedTextIsShownUntilCommittedAndBackspaceEditsIt() {
        let input = TerminalInputView()
        var shown = [String]()
        input.onMarkedTextChange = { shown.append($0) }
        input.setMarkedText("k", selectedRange: NSRange(location: 1, length: 0))
        input.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0))
        input.setMarkedText("かな", selectedRange: NSRange(location: 2, length: 0))
        input.deleteBackward()
        XCTAssertEqual(input.markedString, "か")
        input.insertText("可")
        XCTAssertEqual(input.markedString, "")
        XCTAssertEqual(shown, ["k", "か", "かな", "か", ""])
    }
}
