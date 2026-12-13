import Network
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

    func testEnterWithTheOnScreenCapsLockOnIsShiftEnterAsSafariReportsIt() {
        XCTAssertEqual(InputRouting.route("ls\n", modifiers: [], capsLock: true), [.text("ls"), .key("Shift-Enter")])
        XCTAssertEqual(InputRouting.route("\n", modifiers: [.shift], capsLock: true), [.key("Shift-Enter")], "Shift is named once")
        XCTAssertEqual(InputRouting.route("\n", modifiers: [.ctrl], capsLock: true), [.key("Ctrl-Shift-Enter")])
        XCTAssertEqual(InputRouting.route("Ab", modifiers: [], capsLock: true), [.text("Ab")], "Caps Lock changes only Enter")
        XCTAssertEqual(InputRouting.route("\n", modifiers: [], capsLock: false), [.key("Enter")])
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
    /// Zones at a 400 pt short side: tab change arms at 36, the drawer breaks away at 100 and is opaque at 160 (GEST-12 to GEST-26).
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
        XCTAssertEqual(try XCTUnwrap(drawer(state(130))).fade, 0.55, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(drawer(state(160))).fade, 1, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(drawer(state(300))).fade, 1, accuracy: 1e-9)
    }

    func testWithNoTabToSwitchToTheDrawerFollowsFromTheFirstPointButOpensOnlyPastTheTabDistance() throws {
        let early = try XCTUnwrap(drawer(state(10, previous: false)))
        XCTAssertFalse(early.opens)
        XCTAssertEqual(early.fade, 0.1 + 0.9 * 10 / 60, accuracy: 1e-9)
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
    /// Claude Code scrolls about 3 rows for a lone wheel step and up to 13 rows per step when steps arrive together, so a burst makes a drag jump.
    func testWheelInputGoesOutOneLineAtATimeAndNeverMergesIntoABurst() {
        XCTAssertEqual(InputQueue.steps(.scroll(lines: 3, col: 3, row: 4)), Array(repeating: .scroll(lines: 1, col: 3, row: 4), count: 3))
        XCTAssertEqual(InputQueue.steps(.scroll(lines: -2, col: 0, row: 1)), Array(repeating: .scroll(lines: -1, col: 0, row: 1), count: 2))
        XCTAssertEqual(InputQueue.steps(.key("Enter")), [.key("Enter")])
        var queue: [TerminalSession.Input] = [.scroll(lines: 1, col: 3, row: 4), .scroll(lines: 1, col: 3, row: 4)]
        XCTAssertEqual(InputQueue.takeNext(from: &queue), .scroll(lines: 1, col: 3, row: 4))
        XCTAssertEqual(queue, [.scroll(lines: 1, col: 3, row: 4)], "the second step waits for its own request")
    }

    func testOppositeDirectionsAndOtherInputsStayInOrder() {
        var queue: [TerminalSession.Input] = [.scroll(lines: 1, col: 0, row: 0), .scroll(lines: -1, col: 0, row: 0), .key("Enter")]
        XCTAssertEqual(InputQueue.takeNext(from: &queue), .scroll(lines: 1, col: 0, row: 0))
        XCTAssertEqual(InputQueue.takeNext(from: &queue), .scroll(lines: -1, col: 0, row: 0))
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

@MainActor
final class ContactMonitorTests: XCTestCase {
    func testASecondFingerStartsMultiTouchOnceAndItLastsUntilEveryFingerIsUp() {
        let monitor = ContactMonitor()
        var started = 0, finished = 0
        monitor.onMultiTouch = { started += 1 }
        monitor.onAllUp = { finished += 1 }
        monitor.down(1)
        XCTAssertFalse(monitor.multiTouch)
        monitor.down(2)
        monitor.down(3)
        XCTAssertTrue(monitor.multiTouch)
        XCTAssertEqual(started, 1, "a third finger is not a new second finger")
        monitor.up(2)
        monitor.up(3)
        XCTAssertTrue(monitor.multiTouch, "the first finger keeps the contact abandoned after the others lift (GEST-69)")
        monitor.up(1)
        XCTAssertFalse(monitor.multiTouch)
        XCTAssertEqual(finished, 1)
    }

    func testAFingerThatLandsAfterAnotherCannotStartASwipeOnItsOwn() {
        let monitor = ContactMonitor()
        monitor.down(1)
        monitor.down(2)
        monitor.up(1)
        XCTAssertTrue(monitor.multiTouch, "the second finger alone is still part of the abandoned contact (GEST-2)")
    }

    func testALoneFingerAfterEveryoneLiftedIsAFreshContact() {
        let monitor = ContactMonitor()
        monitor.down(1); monitor.down(2); monitor.up(1); monitor.up(2)
        monitor.down(3)
        XCTAssertFalse(monitor.multiTouch)
    }
}

@MainActor
final class AbandonedSwipeTests: XCTestCase {
    func testASecondFingerClearsAPullInProgressAndTheRestOfTheContactDoesNothing() {
        let model = AppModel(defaults: .empty(#function))
        model.pullEdge(.left, distance: 90, opens: true)
        model.contacts.down(1)
        model.contacts.down(2)
        XCTAssertEqual(model.swipe, .idle, "the drawer preview returns (GEST-69)")
        XCTAssertFalse(model.edgePullOpens, "releasing opens nothing")
        model.pullEdge(.left, distance: 120, opens: true)
        XCTAssertEqual(model.swipe, .idle, "the finger that is still down cannot restart the pull")
        model.handleSwipe(.moved(-200), shortSide: 400)
        XCTAssertEqual(model.swipe, .idle)
    }
}

/// A local web server that records each request's arrival and answers it after a delay, as a slow link would.
final class SlowServer: @unchecked Sendable {
    private let lock = NSLock()
    private var arrivals = [(at: ContinuousClock.Instant, body: [String: Any])](), open = 0, most = 0
    private let listener: NWListener
    let delay: Double
    var port: UInt16 { listener.port!.rawValue }
    var requests: [(at: ContinuousClock.Instant, body: [String: Any])] { lock.lock(); defer { lock.unlock() }; return arrivals }
    var mostInFlight: Int { lock.lock(); defer { lock.unlock() }; return most }

    init(delay: Double) throws {
        self.delay = delay
        listener = try NWListener(using: .tcp, on: .any)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if $0 == .ready { ready.signal() } }
        listener.newConnectionHandler = { [unowned self] connection in serve(connection) }
        listener.start(queue: .global())
        ready.wait()
    }

    deinit { listener.cancel() }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: .global())
        var received = Data()
        func read() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [self] data, _, done, error in
                received.append(data ?? Data())
                if let end = received.range(of: Data("\r\n\r\n".utf8)) {
                    let head = String(decoding: received[..<end.lowerBound], as: UTF8.self).lowercased()
                    let length = head.split(separator: "\r\n").compactMap { $0.hasPrefix("content-length:") ? Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) : nil }.first ?? 0
                    if received.count - end.upperBound >= length {
                        let body = (try? JSONSerialization.jsonObject(with: received[end.upperBound...]) as? [String: Any]) ?? [:]
                        lock.lock(); arrivals.append((.now, body)); open += 1; most = max(most, open); lock.unlock()
                        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [self] in
                            lock.lock(); open -= 1; lock.unlock()
                            connection.send(content: Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}".utf8), completion: .contentProcessed { _ in connection.cancel() })
                        }
                        return
                    }
                }
                if error == nil, !done { read() }
            }
        }
        read()
    }
}

/// What the server sees of a wheel drag (gestures.md GEST-58): one line per request, 50 ms or more apart, a few requests at once, never more.
@MainActor
final class WheelPacingTests: XCTestCase {
    func testAWheelDragGoesOutOneLineAtATimeSpacedAndOverlappedOnASlowLink() async throws {
        let server = try SlowServer(delay: 0.3)
        let session = TerminalSession(client: PokemuxClient(origin: URL(string: "http://127.0.0.1:\(server.port)")!), sizing: PhoneSizing(), workspace: "w", surface: "s", onTree: { _ in }, onSignedOut: {})
        try session.handle(SSEEvent(name: "open", data: ""))
        let started = ContinuousClock.now
        session.send(.scroll(lines: 10, col: 3, row: 4))
        while server.requests.count < 10, ContinuousClock.now - started < .seconds(10) { try await Task.sleep(for: .milliseconds(20)) }
        let requests = server.requests
        XCTAssertEqual(requests.count, 10)
        XCTAssertTrue(requests.allSatisfy { ($0.body["delta_lines"] as? Int) == 1 && ($0.body["action"] as? String) == "scroll" }, "every request carries one line")
        let gaps = zip(requests, requests.dropFirst()).map { $1.at - $0.at }
        // Steps are sent 50 ms apart; arrival jitters because every request opens its own connection. Claude Code accelerates steps closer than about 40 ms.
        XCTAssertGreaterThanOrEqual(gaps.sorted()[gaps.count / 2], .milliseconds(45), "steps are spaced, not sent as a burst: \(gaps)")
        XCTAssertGreaterThanOrEqual(gaps.min()!, .milliseconds(20), "no two steps arrive together: \(gaps)")
        XCTAssertEqual(server.mostInFlight, WheelPacing.maxInFlight, "a slow link overlaps requests, up to the limit and no further")
        XCTAssertLessThan(ContinuousClock.now - started, .seconds(3), "ten serial 300 ms round trips would take 3 s")
    }

    func testAReversalWaitsForTheStepsBeforeItToBeAnswered() async throws {
        let server = try SlowServer(delay: 0.3)
        let session = TerminalSession(client: PokemuxClient(origin: URL(string: "http://127.0.0.1:\(server.port)")!), sizing: PhoneSizing(), workspace: "w", surface: "s", onTree: { _ in }, onSignedOut: {})
        try session.handle(SSEEvent(name: "open", data: ""))
        let started = ContinuousClock.now
        session.send(.scroll(lines: 3, col: 3, row: 4))
        session.send(.scroll(lines: -3, col: 3, row: 4))
        while server.requests.count < 6, ContinuousClock.now - started < .seconds(10) { try await Task.sleep(for: .milliseconds(20)) }
        let requests = server.requests
        XCTAssertEqual(requests.compactMap { $0.body["delta_lines"] as? Int }, [1, 1, 1, -1, -1, -1], "up three, then down three")
        XCTAssertGreaterThanOrEqual(requests[3].at - requests[2].at, .milliseconds(250), "the first step down starts after the steps up were answered")
    }
}

@MainActor
final class CapsLockEnterTests: XCTestCase {
    private final class Recorder: InputTarget {
        var connected = true
        var onKeyDelivered: ((String) -> Void)?
        var sent = [TerminalSession.Input]()
        func send(_ input: TerminalSession.Input) { sent.append(input) }
        func deliver(_ inputs: [TerminalSession.Input]) async -> Bool { true }
        func toggleZoom() {}
    }

    private func typed(_ text: String, capsLock: Bool) -> [TerminalSession.Input] {
        let input = TerminalInputView(), target = Recorder()
        input.session = target
        input.capsLockOn = { capsLock }
        input.insertText(text)
        return target.sent
    }

    func testReturnOnTheScreenKeyboardIsShiftEnterOnlyWhileItsCapsLockIsOn() {
        XCTAssertEqual(typed("\n", capsLock: true), [.key("Shift-Enter")])
        XCTAssertEqual(typed("\n", capsLock: false), [.key("Enter")])
    }

    /// Safari gets Caps Lock from UIKit's keyboard object, which is not public API; when an iOS update renames it this fails here
    /// instead of Enter quietly losing its Shift.
    func testUIKitStillExposesTheOnScreenKeyboardsCapsLock() {
        XCTAssertTrue(SoftKeyboard.exposesCapsLock)
    }
}
