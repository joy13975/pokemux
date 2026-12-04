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
    /// Zones at a 400 pt short side: tab change arms at 36, the drawer breaks away at 100 and is opaque at 132 (GEST-12 to GEST-26).
    private let side: CGFloat = 400

    private func state(_ dx: CGFloat, previous: Bool = true, next: Bool = true) -> SwipeZones.State {
        SwipeZones.state(dx: dx, shortSide: side, hasPrevious: previous, hasNext: next)
    }

    private func drawer(_ state: SwipeZones.State) -> (edge: SwipeZones.Edge, distance: CGFloat, opens: Bool, fade: CGFloat)? {
        if case .drawer(let edge, let distance, let opens, let fade) = state { return (edge, distance, opens, fade) }
        return nil
    }

    func testNothingShowsBelowEightPointsWhenATabIsAdjacent() {
        XCTAssertEqual(state(-7), .idle)
        XCTAssertEqual(state(-8), .tab(direction: 1, progress: 1 - pow(1 - 8.0 / 36, 2), armed: false, pull: 0))
    }

    func testTheChipEasesInAheadOfTheFingerAndArmsAtFullDistance() {
        XCTAssertEqual(state(-18), .tab(direction: 1, progress: 0.75, armed: false, pull: 0))
        XCTAssertEqual(state(-36), .tab(direction: 1, progress: 1, armed: true, pull: 0))
    }

    func testTheChipStaysArmedAcrossThePlateauAndItsOutlineFillsTowardTheBreakAway() {
        XCTAssertEqual(state(-68), .tab(direction: 1, progress: 1, armed: true, pull: 0.5))
        XCTAssertEqual(state(99), .tab(direction: -1, progress: 1, armed: true, pull: 63.0 / 64))
    }

    func testTheDrawerBreaksAwayAtItsZoneAndOpensOnReleaseWithNoFurtherTravel() throws {
        let right = try XCTUnwrap(drawer(state(-100)))
        XCTAssertEqual(right.edge, .right)
        XCTAssertTrue(right.opens)
        XCTAssertEqual(try XCTUnwrap(drawer(state(100))).edge, .left)
    }

    func testTheDrawerFadesFromTenPercentToOpaqueOverTheFadeLength() throws {
        XCTAssertEqual(try XCTUnwrap(drawer(state(100))).fade, 0.1, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(drawer(state(116))).fade, 0.55, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(drawer(state(132))).fade, 1, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(drawer(state(300))).fade, 1, accuracy: 1e-9)
    }

    func testWithNoTabToSwitchToTheDrawerFollowsFromTheFirstPointButOpensOnlyPastTheTabDistance() throws {
        let early = try XCTUnwrap(drawer(state(10, previous: false)))
        XCTAssertFalse(early.opens)
        XCTAssertEqual(early.fade, 0.1 + 0.9 * 10 / 32, accuracy: 1e-9)
        XCTAssertTrue(try XCTUnwrap(drawer(state(36, previous: false))).opens)
        XCTAssertEqual(try XCTUnwrap(drawer(state(-36, next: false))).edge, .right)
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
