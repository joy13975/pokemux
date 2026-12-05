import XCTest
@testable import Pokemux

/// Expected bytes come from running the real `screen-relay/protocol` module (desktop.md: the wire format is defined there).
final class DesktopWireTests: XCTestCase {
    private func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }

    func testInputRecordsMatchTheRelayProtocolBytes() throws {
        let cases: [(DesktopInput, String)] = [
            (.pointerMove(x: 0.5, y: 0.25), "4e534c310103000000000007000000000000001003000000000000008000400000000000"),
            (.buttonDown(button: 3, x: 1, y: 0), "4e534c31010300000000000700000000000000100400000300000000ffff000000000000"),
            (.wheel(horizontal: false, delta: -120, x: 0.5, y: 0.5), "4e534c310103000000000007000000000000001006000000ffffff888000800000000000"),
            (.wheel(horizontal: true, delta: 240, x: 0, y: 1), "4e534c310103000000000007000000000000001006000001000000f00000ffff00000000"),
            (.keyDown(6), "4e534c310103000000000007000000000000001001000006000000000000000000000000"),
            (.text(233), "4e534c310103000000000007000000000000001008000000000000e90000000000000000"),
            (.releaseAll, "4e534c310103000000000007000000000000001007000000000000000000000000000000"),
        ]
        for (input, bytes) in cases { XCTAssertEqual(hex(try DesktopWire.encode(input, generation: 7)), bytes, "\(input)") }
    }

    func testAnAckCarriesTheViewerWaitInMicroseconds() {
        XCTAssertEqual(hex(DesktopWire.ack(generation: 7, sequence: 3, waitMilliseconds: 1.5)), "4e534c3101020000000000070000000300000004000005dc")
    }

    func testChordsPressModifiersThenTheKeyAndReleaseInReverse() throws {
        XCTAssertEqual(try DesktopWire.chord("Ctrl+c"), [.keyDown(224), .keyDown(6), .keyUp(6), .keyUp(224)])
        XCTAssertEqual(try DesktopWire.chord("Ctrl+Alt+Left"), [.keyDown(224), .keyDown(226), .keyDown(80), .keyUp(80), .keyUp(226), .keyUp(224)])
        XCTAssertEqual(try DesktopWire.chord("Enter"), [.keyDown(40), .keyUp(40)])
    }

    func testACapitalOrShiftedSymbolAlsoHoldsShift() throws {
        XCTAssertEqual(try DesktopWire.chord("A"), [.keyDown(225), .keyDown(4), .keyUp(4), .keyUp(225)])
        XCTAssertEqual(try DesktopWire.chord("!"), [.keyDown(225), .keyDown(30), .keyUp(30), .keyUp(225)])
        XCTAssertEqual(try DesktopWire.chord("Ctrl++"), [.keyDown(224), .keyDown(225), .keyDown(46), .keyUp(46), .keyUp(225), .keyUp(224)])
    }

    func testAnUnknownKeyIsRefusedLoudly() {
        XCTAssertThrowsError(try DesktopWire.chord("Ctrl+Nope"))
        XCTAssertThrowsError(try DesktopWire.chord("Bogus+c"))
    }

    func testTextIsOneEventPerUnicodeCharacter() throws {
        XCTAssertEqual(try DesktopWire.text("a😀"), [.text(97), .text(128512)])
    }

    /// A frame message: header, then width, height, a 64-bit timestamp and the encoded picture (the engine's layout).
    private func frame(generation: UInt32 = 7, sequence: UInt32 = 1, keyframe: Bool = true, width: UInt16 = 1280, height: UInt16 = 720, timestamp: UInt64 = 33, picture: [UInt8] = [0, 0, 0, 1, 0x65]) -> Data {
        var payload = Data()
        payload.append(contentsOf: [UInt8(width >> 8), UInt8(width & 255), UInt8(height >> 8), UInt8(height & 255)])
        payload.append(contentsOf: (0..<8).map { UInt8((timestamp >> UInt64(56 - 8 * $0)) & 255) })
        payload.append(contentsOf: picture)
        return envelope(type: 1, flags: keyframe ? 1 : 0, generation: generation, sequence: sequence, payload: payload)
    }

    private func envelope(type: UInt8, flags: UInt16 = 0, generation: UInt32 = 7, sequence: UInt32 = 0, payload: Data = Data()) -> Data {
        var data = Data([0x4e, 0x53, 0x4c, 0x31, 1, type, UInt8(flags >> 8), UInt8(flags & 255)])
        for value in [generation, sequence, UInt32(payload.count)] { data.append(contentsOf: (0..<4).map { UInt8((value >> UInt32(24 - 8 * $0)) & 255) }) }
        return data + payload
    }

    func testAFrameMessageParses() throws {
        let message = try DesktopWire.parse(frame())
        XCTAssertEqual(message, .frame(DesktopFrame(generation: 7, sequence: 1, keyframe: true, width: 1280, height: 720, timestamp: 33, picture: Data([0, 0, 0, 1, 0x65]))))
    }

    func testACursorMessageParsesAndIsNotAFrame() throws {
        XCTAssertEqual(try DesktopWire.parse(envelope(type: 6, payload: Data(repeating: 0, count: 8))), .cursor)
    }

    func testABrokenEnvelopeIsAProtocolError() {
        var bad = frame(); bad[0] = 0
        XCTAssertThrowsError(try DesktopWire.parse(bad))
        XCTAssertThrowsError(try DesktopWire.parse(Data(frame().dropLast())), "payload length must match the header")
        XCTAssertThrowsError(try DesktopWire.parse(frame(sequence: 0)), "a frame has a sequence")
    }

    func testTheAvcConfigurationComesFromTheKeyframesParameterSets() throws {
        let sps: [UInt8] = [0x67, 0x64, 0x00, 0x1f, 0xac], pps: [UInt8] = [0x68, 0xee, 0x3c], idr: [UInt8] = [0x65, 0x88, 0x84]
        let startCode4: [UInt8] = [0, 0, 0, 1], startCode3: [UInt8] = [0, 0, 1]
        let annexB = Data(startCode4 + sps + startCode3 + pps + startCode4 + idr)
        let picture = try H264Picture(annexB: annexB)
        XCTAssertEqual(picture.sps, Data(sps))
        XCTAssertEqual(picture.pps, Data(pps))
        // Decoders take each NAL unit with a 4-byte length instead of a start code.
        let length5: [UInt8] = [0, 0, 0, 5], length3: [UInt8] = [0, 0, 0, 3]
        XCTAssertEqual(picture.lengthPrefixed, Data(length5 + sps + length3 + pps + length3 + idr))
    }

    func testAKeyframeWithoutAnSpsIsRefused() throws {
        XCTAssertThrowsError(try H264Picture(annexB: Data([0, 0, 0, 1, 0x65, 1, 2, 3])).parameterSets())
    }
}

private extension DesktopInput {
    func isClose(to other: DesktopInput) -> Bool {
        func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-6 }
        switch (self, other) {
        case let (.pointerMove(ax, ay), .pointerMove(bx, by)): return close(ax, bx) && close(ay, by)
        case let (.buttonDown(ab, ax, ay), .buttonDown(bb, bx, by)), let (.buttonUp(ab, ax, ay), .buttonUp(bb, bx, by)): return ab == bb && close(ax, bx) && close(ay, by)
        case let (.wheel(ah, ad, ax, ay), .wheel(bh, bd, bx, by)): return ah == bh && ad == bd && close(ax, bx) && close(ay, by)
        default: return self == other
        }
    }
}

final class DesktopPointerTests: XCTestCase {
    private var sent: [DesktopInput] = []
    private var views: [DesktopPointer.View] = []
    private var pointer: DesktopPointer!


    private enum Place { case all, first, last }

    /// Pointer positions are floating point, so they compare to a millionth of the screen.
    private func assertSent(_ expected: [DesktopInput], at place: Place = .all, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        let actual: [DesktopInput] = switch place { case .all: sent; case .first: Array(sent.prefix(1)); case .last: Array(sent.suffix(1)) }
        XCTAssertEqual(actual.count, expected.count, message, file: file, line: line)
        for (a, e) in zip(actual, expected) {
            XCTAssertTrue(a.isClose(to: e), "\(a) is not \(e) \(message)", file: file, line: line)
        }
    }

    override func setUp() {
        sent = []; views = []
        // A 1600x900 Mac screen in a 400x800 stage: the image is 400x225 at zoom 1.
        pointer = DesktopPointer(sensitivity: { (pan: 1.3, pinch: 1) }, send: { self.sent.append($0) }, view: { self.views.append($0) })
        pointer.resize(width: 1600, height: 900, visibleWidth: 400, visibleHeight: 800)
    }

    func testATapIsALeftClickAtThePointer() {
        pointer.down(1, x: 100, y: 100, at: 0); pointer.up(1, x: 100, y: 100, at: 0.1)
        assertSent([.buttonDown(button: 1, x: 0.5, y: 0.5), .buttonUp(button: 1, x: 0.5, y: 0.5)])
    }

    func testTwoTapsAreTwoClicks() {
        for t in [0.0, 0.3] { pointer.down(1, x: 100, y: 100, at: t); pointer.up(1, x: 100, y: 100, at: t + 0.1) }
        XCTAssertEqual(sent.count, 4)
    }

    func testAHoldThenLiftWithoutMovingIsARightClick() {
        pointer.down(1, x: 100, y: 100, at: 0); pointer.up(1, x: 100, y: 100, at: 0.6)
        assertSent([.buttonDown(button: 3, x: 0.5, y: 0.5), .buttonUp(button: 3, x: 0.5, y: 0.5)])
    }

    func testTheHoldingLookStartsAfterHalfASecond() {
        pointer.down(1, x: 100, y: 100, at: 0)
        pointer.tick(at: 0.49)
        XCTAssertEqual(views.last?.holding, false)
        pointer.tick(at: 0.5)
        XCTAssertEqual(views.last?.holding, true)
    }

    func testMovementWithinSixPointsMovesNothingAndStillClicks() {
        pointer.down(1, x: 100, y: 100, at: 0); pointer.move(1, x: 105, y: 100, at: 0.05); pointer.up(1, x: 105, y: 100, at: 0.1)
        assertSent([.buttonDown(button: 1, x: 0.5, y: 0.5)], at: .first)
        XCTAssertEqual(sent.count, 2)
    }

    func testDraggingMovesThePointerByTheTravelOverTheImageSizeTimesPanSensitivity() {
        pointer.down(1, x: 100, y: 100, at: 0); pointer.move(1, x: 140, y: 100, at: 0.1)
        // 40 / 400 * 1.3 = 0.13
        assertSent([.pointerMove(x: 0.63, y: 0.5)])
        XCTAssertEqual(pointer.x, 0.63, accuracy: 1e-9)
        pointer.up(1, x: 140, y: 100, at: 0.2)
        XCTAssertEqual(sent.count, 1, "a drag that lifts is not a click")
    }

    func testThePointerStopsAtTheScreenEdge() {
        pointer.down(1, x: 0, y: 100, at: 0)
        pointer.move(1, x: 400, y: 100, at: 0.1); pointer.move(1, x: 800, y: 100, at: 0.2)
        XCTAssertEqual(pointer.x, 1)
    }

    func testMovingAfterAHoldDragsWithTheButtonDown() {
        pointer.down(1, x: 100, y: 100, at: 0); pointer.move(1, x: 120, y: 100, at: 0.6)
        assertSent([.buttonDown(button: 1, x: 0.5, y: 0.5), .pointerMove(x: 0.565, y: 0.5)])
        XCTAssertEqual(views.last?.dragging, true)
        pointer.up(1, x: 120, y: 100, at: 0.8)
        assertSent([.buttonUp(button: 1, x: 0.565, y: 0.5)], at: .last)
        XCTAssertEqual(views.last?.dragging, false)
    }

    func testASecondFingerDuringADragReleasesTheButton() {
        pointer.down(1, x: 100, y: 100, at: 0); pointer.move(1, x: 120, y: 100, at: 0.6)
        pointer.down(2, x: 200, y: 100, at: 0.7)
        assertSent([.buttonUp(button: 1, x: 0.565, y: 0.5)], at: .last)
    }

    func testTwoFingersMovingTogetherScrollInWholeTwelvePointSteps() {
        pointer.down(1, x: 100, y: 100, at: 0); pointer.down(2, x: 200, y: 100, at: 0)
        pointer.move(1, x: 100, y: 130, at: 0.1)
        assertSent([], "one finger alone has not decided anything")
        pointer.move(2, x: 200, y: 130, at: 0.1)
        assertSent([.wheel(horizontal: false, delta: -240, x: 0.5, y: 0.5)])
        pointer.move(1, x: 100, y: 142, at: 0.2); pointer.move(2, x: 200, y: 142, at: 0.2)
        assertSent([.wheel(horizontal: false, delta: -120, x: 0.5, y: 0.5)], at: .last)
    }

    func testOneFingerOfAPairMovingFarEnoughDecidesAFrameLater() {
        pointer.down(1, x: 100, y: 100, at: 0); pointer.down(2, x: 200, y: 100, at: 0)
        pointer.move(1, x: 100, y: 130, at: 0.1)
        pointer.tick(at: 0.105)
        assertSent([], "not yet: the deferred decision waits 16 ms")
        pointer.tick(at: 0.116)
        // The pair's center travelled 15 pt, one whole step.
        assertSent([.wheel(horizontal: false, delta: -120, x: 0.5, y: 0.5)])
    }

    func testTwoFingersMovingUpScrollTheOtherWay() {
        pointer.down(1, x: 100, y: 300, at: 0); pointer.down(2, x: 200, y: 300, at: 0)
        pointer.move(1, x: 100, y: 270, at: 0.1); pointer.move(2, x: 200, y: 270, at: 0.1)
        assertSent([.wheel(horizontal: false, delta: 240, x: 0.5, y: 0.5)])
    }

    func testSpreadingTwoFingersZoomsByTheSpacingRatioToThePinchSensitivity() {
        pointer.down(1, x: 100, y: 100, at: 0); pointer.down(2, x: 200, y: 100, at: 0)
        pointer.move(1, x: 50, y: 100, at: 0.1); pointer.move(2, x: 250, y: 100, at: 0.1)
        XCTAssertEqual(pointer.zoom, 2, accuracy: 1e-9)
        assertSent([])
    }

    func testZoomStaysBetweenOneAndSix() {
        pointer.down(1, x: 150, y: 100, at: 0); pointer.down(2, x: 160, y: 100, at: 0)
        pointer.move(1, x: 0, y: 100, at: 0.1); pointer.move(2, x: 400, y: 100, at: 0.1)
        XCTAssertEqual(pointer.zoom, 6)
    }

    func testAPairThatNeverDecidesIsARightClickWhenTheLastFingerLifts() {
        pointer.down(1, x: 100, y: 100, at: 0); pointer.down(2, x: 200, y: 100, at: 0)
        pointer.up(1, x: 100, y: 100, at: 0.1)
        assertSent([])
        pointer.up(2, x: 200, y: 100, at: 0.12)
        assertSent([.buttonDown(button: 3, x: 0.5, y: 0.5), .buttonUp(button: 3, x: 0.5, y: 0.5)])
    }

    func testAScrollThatLiftsClicksNothing() {
        pointer.down(1, x: 100, y: 100, at: 0); pointer.down(2, x: 200, y: 100, at: 0)
        pointer.move(1, x: 100, y: 130, at: 0.1); pointer.move(2, x: 200, y: 130, at: 0.1)
        sent = []
        pointer.up(1, x: 100, y: 130, at: 0.2); pointer.up(2, x: 200, y: 130, at: 0.2)
        assertSent([])
    }

    func testTheFingerLeftAfterAPairDragsThePointerAndLiftsWithoutAClick() {
        pointer.down(1, x: 100, y: 100, at: 0); pointer.down(2, x: 200, y: 100, at: 0)
        pointer.move(1, x: 100, y: 130, at: 0.1); pointer.move(2, x: 200, y: 130, at: 0.1)
        pointer.up(2, x: 200, y: 130, at: 0.2)
        sent = []
        pointer.move(1, x: 140, y: 130, at: 0.3)
        assertSent([.pointerMove(x: 0.63, y: 0.5)])
        pointer.up(1, x: 140, y: 130, at: 0.4)
        XCTAssertEqual(sent.count, 1)
    }

    func testCancellingForgetsTheTouchesAndReleasesEverythingHeld() {
        pointer.down(1, x: 100, y: 100, at: 0); pointer.move(1, x: 120, y: 100, at: 0.6)
        sent = []
        pointer.cancel()
        assertSent([.releaseAll])
        XCTAssertEqual(views.last?.dragging, false)
        pointer.up(1, x: 120, y: 100, at: 0.7)
        assertSent([.releaseAll], "a lift after cancel is nothing")
    }

    func testTheImageFitsTheStageAndCentersAtZoomOne() {
        let image = views.last!
        XCTAssertEqual([image.left, image.top, image.width, image.height], [0, 287.5, 400, 225])
    }

    func testZoomedTheImagePansToKeepThePointerCenteredButNeverPastTheEdge() {
        pointer.toggleZoom()
        XCTAssertEqual(pointer.zoom, 2)
        XCTAssertEqual([views.last!.left, views.last!.top, views.last!.width, views.last!.height], [-200, 175, 800, 450])
        pointer.down(1, x: 0, y: 100, at: 0); pointer.move(1, x: 400, y: 100, at: 0.1); pointer.move(1, x: 800, y: 100, at: 0.2)
        XCTAssertEqual(pointer.x, 1)
        XCTAssertEqual(views.last!.left, -400, "the right edge of the image meets the stage's right edge")
        pointer.toggleZoom()
        XCTAssertEqual(pointer.zoom, 1)
    }
}

@MainActor
final class DesktopKeyNameTests: XCTestCase {
    func testAStripKeyNameBecomesAChordTheRelayTakes() {
        XCTAssertEqual(DesktopSession.chord("Ctrl-C"), "Ctrl+c")
        XCTAssertEqual(DesktopSession.chord("Shift-Ctrl-C"), "Shift+Ctrl+c")
        XCTAssertEqual(DesktopSession.chord("Cmd-Left"), "Cmd+Left")
        XCTAssertEqual(DesktopSession.chord("Alt-Enter"), "Alt+Enter")
        XCTAssertEqual(DesktopSession.chord("Enter"), "Enter")
        XCTAssertEqual(DesktopSession.chord("Ctrl-a"), "Ctrl+a")
    }

    func testEveryKeyTheStripSendsIsOneTheRelayKnows() throws {
        for name in ["Escape", "Tab", "Enter", "Left", "Down", "Up", "Right", "Home", "End", "PageUp", "PageDown", "Insert", "Delete", "Backspace", "Space", "F1", "F12", "Ctrl-C", "Ctrl-Z", "Shift-Ctrl-C", "/", "|", "~", "-", "_", "`", "Cmd-Left"] {
            XCTAssertNoThrow(try DesktopWire.chord(DesktopSession.chord(name)), name)
        }
    }
}

@MainActor
final class DesktopRetryTests: XCTestCase {
    func testRetriesStartAtHalfASecondAndDoubleToFive() {
        XCTAssertEqual((0..<6).map(DesktopSession.retryDelay), [0.5, 1, 2, 4, 5, 5])
    }

    func testTheStatusEndsInOnePeriodThenReconnecting() {
        XCTAssertEqual(DesktopSession.retryStatus("Desktop disconnected."), "Desktop disconnected. Reconnecting…")
        XCTAssertEqual(DesktopSession.retryStatus("Connecting to your Mac…"), "Connecting to your Mac. Reconnecting…")
        XCTAssertEqual(DesktopSession.retryStatus("Desktop stream lost frame order"), "Desktop stream lost frame order. Reconnecting…")
    }
}
