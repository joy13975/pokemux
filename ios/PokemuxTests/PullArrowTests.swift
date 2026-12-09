import XCTest
@testable import Pokemux

/// The pull arrow comes out of the button on the side of the pull, with its icon clear of the finger (scratchpad.md SCRATCH-61c).
final class PullArrowTests: XCTestCase {
    private let button = CGSize(width: 69, height: 300)
    /// The text area is the bottom 64 pt of the button.
    private let text = (top: CGFloat(236), bottom: CGFloat(300))

    private func frame(_ zone: SendPull.Zone, start: CGPoint, finger: CGPoint, progress: CGFloat = 1) -> CGRect {
        PullArrow.frame(zone: zone, button: button, textTop: text.top, textBottom: text.bottom, start: start, finger: finger, progress: progress)
    }

    func testALeftArrowStartsAtTheButtonsLeadingEdgeAndItsIconStaysAheadOfTheFinger() {
        let start = CGPoint(x: 30, y: 268)
        for dx in [0, 40, 100, 300] as [CGFloat] {
            let finger = CGPoint(x: start.x - dx, y: start.y)
            let arrow = frame(.left, start: start, finger: finger)
            XCTAssertEqual(arrow.maxX, 0, "it comes out of the button's leading edge")
            XCTAssertEqual(arrow.midY, start.y, accuracy: 0.001, "centred on where the contact began")
            XCTAssertGreaterThanOrEqual(arrow.width, PullArrow.minLength)
            XCTAssertGreaterThanOrEqual(finger.x - PullArrow.iconCenter(in: arrow, zone: .left).x, PullArrow.clearance, "the finger does not cover the icon at \(dx)")
        }
    }

    func testAnUpArrowStartsAtTheButtonsTopEdgeAndStaysInsideTheButtonsWidth() {
        let start = CGPoint(x: 5, y: 250)
        let arrow = frame(.up, start: start, finger: start)
        XCTAssertEqual(arrow.maxY, 0)
        XCTAssertGreaterThanOrEqual(arrow.minX, 0, "an arrow is centred on the contact but never wider than the column's edge")
        XCTAssertLessThanOrEqual(arrow.maxX, button.width)
    }

    func testADownArrowStandsAgainstTheButtonsLeadingEdgeWithItsTipOnTheKeyboardAndSlidesOut() {
        let start = CGPoint(x: 30, y: 280)
        let out = frame(.down, start: start, finger: CGPoint(x: 30, y: 300))
        XCTAssertEqual(out.maxX, 0, "flush against the button once the pull is complete")
        XCTAssertEqual(out.maxY, button.height, "its tip on the button's bottom edge, which is the keyboard's top edge")
        XCTAssertGreaterThanOrEqual(out.height, PullArrow.minLength)
        let hidden = frame(.down, start: start, finger: start, progress: 0)
        XCTAssertEqual(hidden.minX, 0, "it starts wholly behind the button")
    }

    func testAButtonShorterThanItsTextAreaStillGetsAnArrow() {
        let stowed = PullArrow.frame(zone: .up, button: CGSize(width: 69, height: 52), textTop: 60, textBottom: 52, start: CGPoint(x: 30, y: 30), finger: CGPoint(x: 30, y: 30), progress: 1)
        XCTAssertEqual(stowed.maxY, 0, "the stowed button has no text area, and its up arrow still comes out of its top")
        let sideways = PullArrow.frame(zone: .left, button: CGSize(width: 69, height: 52), textTop: 60, textBottom: 52, start: CGPoint(x: 30, y: 30), finger: CGPoint(x: 30, y: 30), progress: 1)
        XCTAssertEqual(sideways.maxX, 0)
    }

    func testASidewaysArrowStaysInsideTheTextArea() {
        let low = frame(.left, start: CGPoint(x: 30, y: button.height - 4), finger: CGPoint(x: -50, y: button.height - 4))
        XCTAssertLessThanOrEqual(low.maxY, text.bottom, "never over the keyboard")
        let high = frame(.left, start: CGPoint(x: 30, y: 40), finger: CGPoint(x: -50, y: 40))
        XCTAssertGreaterThanOrEqual(high.minY, text.top, "a contact up in the grip rows does not pull the arrow over them")
    }
}
