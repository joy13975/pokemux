import XCTest
@testable import Pokemux

/// terminal.md "Phone-size viewport lease" and "Connection state, errors and reconnect".
final class PhoneFitTests: XCTestCase {
    private func answer(_ json: String) throws -> ViewportAnswer {
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(ViewportAnswer.self, from: Data(json.utf8))
    }

    func testASizedAnswerIsTheFitAndAReleasedAnswerMeansCmuxTookTheSizeBack() throws {
        XCTAssertEqual(LeaseStep(try answer(#"{"columns":52,"rows":30}"#)), .fitted(columns: 52, rows: 30))
        XCTAssertEqual(LeaseStep(try answer(#"{"pending":true}"#)), .pending)
        XCTAssertEqual(LeaseStep(try answer(#"{"released":true}"#)), .released)
    }

    func testNetworkFailuresAndGatewayErrorsKeepTheFitAndOtherErrorsPauseIt() {
        XCTAssertEqual(LeaseStep(error: URLError(.notConnectedToInternet)), .waiting)
        XCTAssertEqual(LeaseStep(error: PokemuxError.server(status: 503, message: "bridge down")), .waiting)
        XCTAssertEqual(LeaseStep(error: PokemuxError.server(status: 400, message: "Choose Last Active first")), .failed("Choose Last Active first"))
    }

    func testPendingAnswersRetryQuicklyThenSlowDownAfterFourSeconds() {
        XCTAssertEqual(LeaseStep.pendingDelay(sinceDeadline: 0), .milliseconds(200))
        XCTAssertEqual(LeaseStep.pendingDelay(sinceDeadline: 3.9), .milliseconds(200))
        XCTAssertEqual(LeaseStep.pendingDelay(sinceDeadline: 4), .milliseconds(2000))
    }

    func testTheStreamRequestCarriesTheFitClientAndGeneration() {
        let items = StreamFit(columns: 52, rows: 30).query(clientId: "C", generation: 7)
        XCTAssertEqual(items.map { "\($0.name)=\($0.value ?? "")" }, ["fit=52x30", "client=C", "generation=7"])
    }

    func testOneClientIdAndAGenerationThatOnlyGoesUp() async {
        let sizing = await PhoneSizing()
        let first = await sizing.next(), second = await sizing.next()
        XCTAssertEqual(second, first + 1)
        await sizing.raise(to: 40)
        let third = await sizing.next()
        XCTAssertEqual(third, 41)
        await sizing.raise(to: 3)
        let fourth = await sizing.next()
        XCTAssertEqual(fourth, 42)
    }
}

final class StreamIdTests: XCTestCase {
    func testAnEventCarriesTheLastIdSeenAndTheIdSurvivesEventsThatSendNone() {
        var parser = SSEParser()
        XCTAssertNil(parser.feed(line: "id: 1")); XCTAssertNil(parser.feed(line: "event: phone.fit")); XCTAssertNil(parser.feed(line: "data: {}"))
        XCTAssertEqual(parser.feed(line: "")?.id, "1")
        XCTAssertNil(parser.feed(line: "event: terminal.render_grid")); XCTAssertNil(parser.feed(line: "data: {}"))
        XCTAssertEqual(parser.feed(line: "")?.id, "1", "the last event id persists across events")
    }
}

final class FrameHoldTests: XCTestCase {
    private let fit = StreamFit(columns: 55, rows: 30)

    func testBeforeAFitEveryFramePaints() {
        XCTAssertFalse(FrameHold.holds(columns: 99, rows: 35, fitted: nil, fittedFor: 0))
    }

    func testAFrameOfTheFitSizePaints() {
        XCTAssertFalse(FrameHold.holds(columns: 55, rows: 30, fitted: fit, fittedFor: 0))
    }

    func testAFrameOfAnotherSizeIsHeldWhileTheResizeIsLanding() {
        XCTAssertTrue(FrameHold.holds(columns: 55, rows: 34, fitted: fit, fittedFor: 1))
    }

    /// cmux can report a fit it never applied; the terminal's real frames then paint instead of freezing the screen.
    func testAFrameOfAnotherSizePaintsOnceTheGraceHasPassed() {
        XCTAssertFalse(FrameHold.holds(columns: 55, rows: 34, fitted: fit, fittedFor: 10))
    }
}

/// terminal.md TERM-145: a stream opens carrying the phone size, so its first frame is phone sized.
@MainActor
final class FirstStreamTests: XCTestCase {
    private func session(_ sizing: PhoneSizing) -> TerminalSession {
        TerminalSession(client: PokemuxClient(origin: URL(string: "http://localhost:1")!), sizing: sizing, workspace: "w", surface: "s", onTree: { _ in }, onSignedOut: {})
    }

    func testTheFirstStreamOfALaunchWaitsForTheLayoutSoItCarriesThePhoneSize() {
        let tab = session(PhoneSizing())
        tab.activate()
        XCTAssertFalse(tab.hasStream, "the phone size is not known yet")
        tab.setViewport(columns: 55, rows: 34)
        XCTAssertTrue(tab.hasStream)
        tab.deactivate()
    }

    func testATabOpenedAfterTheSizeIsKnownStreamsAtOnce() {
        let sizing = PhoneSizing()
        sizing.known = StreamFit(columns: 55, rows: 34)
        let tab = session(sizing)
        tab.activate()
        XCTAssertTrue(tab.hasStream)
        tab.deactivate()
    }
}

/// terminal.md TERM-126, TERM-127: a tab opened while the keyboard or the Scratchpad covers part of the terminal asks for the size the
/// uncovered terminal has, not a size guessed from the covered area.
@MainActor
final class CoveredTabFitTests: XCTestCase {
    private var windows = [UIWindow]()

    private func measure(_ sizing: PhoneSizing, height: CGFloat, keyboard: KeyboardState, scratchpadOpen: Bool = false) -> StreamFit? {
        let session = TerminalSession(client: PokemuxClient(origin: URL(string: "http://localhost:1")!), sizing: sizing, workspace: "w", surface: "s", onTree: { _ in }, onSignedOut: {})
        let view = TerminalContainerView(frame: CGRect(x: 0, y: 0, width: 300, height: height))
        view.session = session
        view.input.keyboard = keyboard
        view.holdFit = { scratchpadOpen }
        let window = UIWindow(frame: view.frame)
        window.addSubview(view)
        windows.append(window)
        sizing.known = nil
        view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        return sizing.known
    }

    func testATabOpenedWithTheKeyboardUpAsksForTheSizeTheUncoveredTerminalHas() throws {
        let sizing = PhoneSizing(), keyboard = KeyboardState()
        let resting = try XCTUnwrap(measure(sizing, height: 400, keyboard: keyboard))
        NotificationCenter.default.post(name: UIResponder.keyboardWillShowNotification, object: nil, userInfo: [UIResponder.keyboardFrameEndUserInfoKey: CGRect(x: 0, y: 0, width: 300, height: 100)])
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        XCTAssertEqual(measure(sizing, height: 270, keyboard: keyboard), resting, "the area above the keyboard plus the keyboard is not the resting terminal")
    }

    func testATabOpenedWithTheScratchpadOpenAsksForTheSizeTheUncoveredTerminalHas() throws {
        let sizing = PhoneSizing(), keyboard = KeyboardState()
        let resting = try XCTUnwrap(measure(sizing, height: 400, keyboard: keyboard))
        XCTAssertEqual(measure(sizing, height: 200, keyboard: keyboard, scratchpadOpen: true), resting)
    }
}
