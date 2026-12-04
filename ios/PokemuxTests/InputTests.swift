import XCTest
@testable import Pokemux

final class ModifierStateTests: XCTestCase {
    func testOneTapArmsOneKeyThenReleases() {
        var state = ModifierState()
        state.tap(.ctrl)
        XCTAssertEqual(state.consume(), [.ctrl])
        XCTAssertEqual(state.consume(), [])
    }

    func testSecondTapLocksAndThirdReleases() {
        var state = ModifierState()
        state.tap(.ctrl); state.tap(.ctrl)
        XCTAssertEqual(state.consume(), [.ctrl])
        XCTAssertEqual(state.consume(), [.ctrl])
        state.tap(.ctrl)
        XCTAssertEqual(state.consume(), [])
    }

    func testSeveralModifiersComeOutInTheOrderTheyWereTurnedOn() {
        var state = ModifierState()
        state.tap(.shift); state.tap(.ctrl); state.tap(.alt)
        XCTAssertEqual(state.consume(), [.shift, .ctrl, .alt])
    }

    func testConsumingKeepsLocksAndReleasingALockForgetsItsPlace() {
        var state = ModifierState()
        state.tap(.shift); state.tap(.shift); state.tap(.ctrl)
        XCTAssertEqual(state.consume(), [.shift, .ctrl])
        state.tap(.shift); state.tap(.alt); state.tap(.shift)
        XCTAssertEqual(state.consume(), [.alt, .shift])
    }
}

final class InputRoutingTests: XCTestCase {
    func testTypedTextStaysOneInputAndNewlineIsEnter() {
        XCTAssertEqual(InputRouting.route("ls -la\npwd", modifiers: []), [.text("ls -la"), .key("Enter"), .text("pwd")])
    }

    func testAnArmedModifierTurnsTheTypedCharacterIntoAKeyAsTyped() {
        XCTAssertEqual(InputRouting.route("x", modifiers: [.ctrl]), [.key("Ctrl-x")])
        XCTAssertEqual(InputRouting.route("c", modifiers: [.ctrl]), [.key("Ctrl-C")], "Ctrl-C is the interrupt key")
        XCTAssertEqual(InputRouting.route("b", modifiers: [.alt]), [.key("Alt-b")])
        XCTAssertEqual(InputRouting.route("a", modifiers: [.shift]), [.key("Shift-a")], "the dock's Shift applies to a letter from the iOS keyboard")
        XCTAssertEqual(InputRouting.route("日", modifiers: [.ctrl, .shift]), [.key("Ctrl-Shift-日")])
    }

    func testOnlyTheFirstCharacterTakesTheModifiers() {
        XCTAssertEqual(InputRouting.route("Cx", modifiers: [.ctrl]), [.key("Ctrl-C"), .text("x")])
    }

    func testNamedKeysTakeTheArmedModifiersInFront() {
        XCTAssertEqual(InputRouting.key("Tab", modifiers: [.shift]), "Shift-Tab")
        XCTAssertEqual(InputRouting.key("Escape", modifiers: []), "Escape")
    }

    func testOnlyACtrlCWithNoOtherModifierIsTheInterrupt() {
        XCTAssertTrue(InputRouting.isInterrupt("Ctrl-C"))
        XCTAssertTrue(InputRouting.isInterrupt("ctrl-c"))
        XCTAssertFalse(InputRouting.isInterrupt("Shift-Ctrl-C"))
        XCTAssertFalse(InputRouting.isInterrupt("Ctrl-A"))
        XCTAssertFalse(InputRouting.isInterrupt("c"))
    }

    func testAShortcutKeyPutsTheArmedModifiersBeforeItsOwnAndNamesEachOnce() {
        XCTAssertEqual(InputRouting.key("Ctrl-C", modifiers: [.shift]), "Shift-Ctrl-C")
        XCTAssertEqual(InputRouting.key("Ctrl-A", modifiers: [.ctrl]), "Ctrl-A")
        XCTAssertEqual(InputRouting.key("Ctrl-Shift-Right", modifiers: [.ctrl]), "Ctrl-Shift-Right")
    }

    func testStripKeyNamesBecomeTheNamesTheServerTakes() {
        XCTAssertEqual(InputRouting.key("Del", modifiers: []), "Delete")
        XCTAssertEqual(InputRouting.key("Esc", modifiers: [.alt]), "Alt-Escape")
        XCTAssertEqual(InputRouting.key("`", modifiers: []), "`")
        XCTAssertEqual(InputRouting.key("←", modifiers: [.ctrl]), "Ctrl-Left")
        XCTAssertEqual(InputRouting.key("PgDn", modifiers: []), "PageDown")
    }

    func testArrowsAndEscapeAreNamedKeys() {
        XCTAssertEqual(InputRouting.hardwareKey(code: .keyboardUpArrow, characters: "", modifiers: []), "Up")
        XCTAssertEqual(InputRouting.hardwareKey(code: .keyboardEscape, characters: "", modifiers: []), "Escape")
        XCTAssertEqual(InputRouting.hardwareKey(code: .keyboardTab, characters: "\t", modifiers: .shift), "Shift-Tab")
    }

    func testHardwareControlSendsTheCharacterUppercasedWithAltAndShift() {
        XCTAssertEqual(InputRouting.hardwareKey(code: .keyboardC, characters: "c", modifiers: .control), "Ctrl-C")
        XCTAssertEqual(InputRouting.hardwareKey(code: .keyboardA, characters: "a", modifiers: [.control, .shift, .alternate]), "Ctrl-Alt-Shift-A")
    }

    func testHardwareNavigationKeysAndOptionCharactersAreNotNamedKeys() {
        XCTAssertNil(InputRouting.hardwareKey(code: .keyboardHome, characters: "", modifiers: []))
        XCTAssertNil(InputRouting.hardwareKey(code: .keyboardPageDown, characters: "", modifiers: []))
        XCTAssertNil(InputRouting.hardwareKey(code: .keyboardE, characters: "´", modifiers: .alternate), "Option characters arrive as text")
        XCTAssertEqual(InputRouting.hardwareKey(code: .keyboardDeleteOrBackspace, characters: "", modifiers: .alternate), "Alt-Backspace")
        XCTAssertEqual(InputRouting.hardwareKey(code: .keyboardReturnOrEnter, characters: "\r", modifiers: .shift), "Shift-Enter")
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

final class SwipeZonesTests: XCTestCase {
    private let side: CGFloat = 400

    func testShortSwipeArmsTheAdjacentTabOnlyAtFullDistance() {
        XCTAssertEqual(SwipeZones.state(dx: -13, shortSide: side, hasPrevious: true, hasNext: true), .tab(direction: 1, progress: 0.5, armed: false))
        XCTAssertEqual(SwipeZones.state(dx: -26, shortSide: side, hasPrevious: true, hasNext: true), .tab(direction: 1, progress: 1, armed: true))
    }

    func testRightSwipeAtTheDrawerZoneOpensTheSidebarOnReleaseWithNoFurtherTravel() {
        XCTAssertEqual(SwipeZones.state(dx: 49, shortSide: side, hasPrevious: true, hasNext: true), .tab(direction: -1, progress: 1, armed: true))
        XCTAssertEqual(SwipeZones.state(dx: 50, shortSide: side, hasPrevious: true, hasNext: true), .drawer(.left, distance: 50, opens: true))
    }

    func testLeftSwipeAtTheDrawerZoneOpensTheMenuOnReleaseWithNoFurtherTravel() {
        XCTAssertEqual(SwipeZones.state(dx: -50, shortSide: side, hasPrevious: true, hasNext: true), .drawer(.right, distance: 50, opens: true))
    }

    func testWithNoTabToSwitchToTheDrawerFollowsFromTheFirstPointButOpensOnlyPastTheTabDistance() {
        XCTAssertEqual(SwipeZones.state(dx: 10, shortSide: side, hasPrevious: false, hasNext: true), .drawer(.left, distance: 10, opens: false))
        XCTAssertEqual(SwipeZones.state(dx: 26, shortSide: side, hasPrevious: false, hasNext: true), .drawer(.left, distance: 26, opens: true))
        XCTAssertEqual(SwipeZones.state(dx: -26, shortSide: side, hasPrevious: true, hasNext: false), .drawer(.right, distance: 26, opens: true))
    }
}

final class WheelTests: XCTestCase {
    func testTravelBecomesWholeLinesAndKeepsTheFraction() {
        var wheel = WheelAccumulator()
        XCTAssertEqual(wheel.lines(forTravel: 18), 1)
        XCTAssertEqual(wheel.lines(forTravel: 18), 2, "6 pt left over plus 18 pt makes 2 lines")
        XCTAssertEqual(wheel.lines(forTravel: -30), -2)
    }

    func testMomentumTravelsVelocityTimesTauAndStops() {
        var momentum = Momentum(velocity: 1000)
        var total: CGFloat = 0
        for _ in 0..<600 { total += momentum.advance(by: 1.0 / 60) }
        XCTAssertEqual(total, 1000 * 0.3, accuracy: 1)
        XCTAssertFalse(momentum.isMoving)
    }
}

final class InputQueueTests: XCTestCase {
    func testWheelLinesAtOnePositionMergeUpToOneHundred() {
        var queue: [TerminalSession.Input] = [.scroll(lines: 60, col: 3, row: 4), .scroll(lines: 30, col: 3, row: 4), .scroll(lines: 30, col: 3, row: 4)]
        XCTAssertEqual(InputQueue.takeNext(from: &queue), .scroll(lines: 90, col: 3, row: 4))
        XCTAssertEqual(queue, [.scroll(lines: 30, col: 3, row: 4)])
    }

    func testOppositeDirectionsAndOtherInputsStayInOrder() {
        var queue: [TerminalSession.Input] = [.scroll(lines: 2, col: 0, row: 0), .scroll(lines: -2, col: 0, row: 0), .key("Enter")]
        XCTAssertEqual(InputQueue.takeNext(from: &queue), .scroll(lines: 2, col: 0, row: 0))
        XCTAssertEqual(InputQueue.takeNext(from: &queue), .scroll(lines: -2, col: 0, row: 0))
        XCTAssertEqual(InputQueue.takeNext(from: &queue), .key("Enter"))
    }

    func testTextStillMerges() {
        var queue: [TerminalSession.Input] = [.text("a"), .text("b"), .key("Enter")]
        XCTAssertEqual(InputQueue.takeNext(from: &queue), .text("ab"))
    }
}

/// gestures.md GEST-9: a terminal wider than the view pans first; only travel past the edge drives the tab chip and the drawers.
final class OverscrollTests: XCTestCase {
    func testWithNothingToPanEveryPointOfTravelIsOverscroll() {
        XCTAssertEqual(SwipeTravel.overscroll(dx: 40, startOffset: 0, maxOffset: 0), 40)
        XCTAssertEqual(SwipeTravel.overscroll(dx: -40, startOffset: 0, maxOffset: 0), -40)
    }

    func testContentPansFirstAndOnlyTheTravelPastTheEdgeCounts() {
        // Finger right moves the content right: 30 pt of room to the left edge.
        XCTAssertEqual(SwipeTravel.overscroll(dx: 20, startOffset: 30, maxOffset: 100), 0)
        XCTAssertEqual(SwipeTravel.overscroll(dx: 50, startOffset: 30, maxOffset: 100), 20)
        // Finger left: 70 pt of room to the right edge.
        XCTAssertEqual(SwipeTravel.overscroll(dx: -60, startOffset: 30, maxOffset: 100), 0)
        XCTAssertEqual(SwipeTravel.overscroll(dx: -90, startOffset: 30, maxOffset: 100), -20)
    }

    func testMovingBackScrollsTheContentBackAndEndsTheOverscroll() {
        XCTAssertEqual(SwipeTravel.overscroll(dx: 50, startOffset: 30, maxOffset: 100), 20)
        XCTAssertEqual(SwipeTravel.overscroll(dx: 10, startOffset: 30, maxOffset: 100), 0)
    }
}
