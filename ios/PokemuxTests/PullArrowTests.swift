import XCTest
@testable import Pokemux

/// The pull arrow comes out of the button the way the finger pulls and tilts with it, with its icon clear of the finger (scratchpad.md SCRATCH-61c).
final class PullArrowTests: XCTestCase {
    private let button = CGSize(width: 69, height: 300)
    /// The text area is the bottom 64 pt of the button.
    private let text = (top: CGFloat(236), bottom: CGFloat(300))

    private func place(_ zone: SendPull.Zone, drag: CGSize, start: CGPoint, progress: CGFloat = 1, keyboardTop: CGFloat? = nil, size: CGSize? = nil) -> PullArrow.Placement {
        PullArrow.placement(zone: zone, translation: drag, button: size ?? button, textTop: text.top, textBottom: size?.height ?? text.bottom, start: start,
                            finger: CGPoint(x: start.x + drag.width, y: start.y + drag.height), progress: progress, keyboardTop: keyboardTop)
    }

    private func angle(_ v: CGVector) -> CGFloat { atan2(v.dy, v.dx) }

    func testTheArrowPointsTheWayTheFingerPullsAndNoFurtherThanItsZoneAllows() {
        let start = CGPoint(x: 30, y: 268)
        let level = place(.left, drag: CGSize(width: -100, height: 0), start: start)
        XCTAssertEqual(angle(level.direction), .pi, accuracy: 0.001)
        let slanted = place(.left, drag: CGSize(width: -100, height: 40), start: start)
        XCTAssertEqual(angle(slanted.direction), atan2(40, -100), accuracy: 0.001, "the arrow lies at the finger's angle")
        let steep = place(.left, drag: CGSize(width: -10, height: 100), start: start)
        XCTAssertEqual(angle(steep.direction), .pi - .pi / 4, accuracy: 0.001, "held to the zone's 45° when the finger goes steeper")
        let back = place(.up, drag: CGSize(width: -10, height: 30), start: start)
        XCTAssertEqual(angle(back.direction), -.pi / 4 * 3, accuracy: 0.001, "a finger back past its start does not turn the arrow round")
    }

    func testALeftArrowStartsAtTheButtonsLeadingEdgeAndItsIconStaysAheadOfTheFinger() {
        let start = CGPoint(x: 30, y: 268)
        for drag in [CGSize(width: 0, height: 0), CGSize(width: -40, height: 10), CGSize(width: -100, height: -30), CGSize(width: -300, height: 0)] {
            let placed = place(.left, drag: drag, start: start)
            XCTAssertEqual(placed.base, CGPoint(x: 0, y: start.y), "it comes out of the button's leading edge, level with the contact")
            XCTAssertGreaterThanOrEqual(placed.length, PullArrow.minLength)
            let icon = placed.iconDistance, finger = CGPoint(x: start.x + drag.width, y: start.y + drag.height)
            let ahead = (placed.base.x + icon * placed.direction.dx - finger.x) * placed.direction.dx + (placed.base.y + icon * placed.direction.dy - finger.y) * placed.direction.dy
            XCTAssertGreaterThanOrEqual(ahead, PullArrow.clearance - 0.001, "the finger does not cover the icon at \(drag)")
        }
    }

    func testAnUpArrowStartsAtTheButtonsTopEdgeAndStaysInsideTheButtonsWidth() {
        let placed = place(.up, drag: .zero, start: CGPoint(x: 5, y: 250))
        XCTAssertEqual(placed.base.y, 0)
        XCTAssertGreaterThanOrEqual(placed.base.x - PullArrow.thickness / 2, 0, "centred on the contact but never wider than the column's edge")
        XCTAssertLessThanOrEqual(placed.base.x + PullArrow.thickness / 2, button.width)
    }

    func testADownArrowStandsAgainstTheButtonsLeadingEdgeWithItsTipOnTheKeyboardWhicheverWayItTilts() {
        let start = CGPoint(x: 30, y: 280)
        for dx in [-50, 0, 50] as [CGFloat] {
            let placed = place(.down, drag: CGSize(width: dx, height: 60), start: start)
            let tip = placed.base.y + placed.length * placed.direction.dy
            XCTAssertEqual(tip, button.height, accuracy: 0.001, "its tip on the button's bottom edge, which is the keyboard's top edge")
            XCTAssertGreaterThanOrEqual(placed.length, PullArrow.minLength)
        }
        XCTAssertEqual(place(.down, drag: CGSize(width: 0, height: 60), start: start, progress: 1).base.x, -PullArrow.thickness / 2, "flush against the button once the pull is complete")
        XCTAssertEqual(place(.down, drag: .zero, start: start, progress: 0).base.x, PullArrow.thickness / 2, "it starts wholly behind the button")
    }

    func testAnIconThatWouldFallUnderTheKeyboardStopsAtItsTopEdge() {
        let start = CGPoint(x: 30, y: 268)
        let drag = CGSize(width: -120, height: 120)
        let hidden = place(.left, drag: drag, start: start, keyboardTop: button.height)
        let iconY = hidden.base.y + hidden.iconDistance * hidden.direction.dy
        XCTAssertLessThanOrEqual(iconY + PullArrow.thickness / 2, button.height, "the icon's arrow stays above the keyboard")
        let free = place(.left, drag: drag, start: start)
        XCTAssertGreaterThan(free.iconDistance, hidden.iconDistance, "without a keyboard the icon stays ahead of the finger")
    }

    func testAButtonShorterThanItsTextAreaStillGetsAnArrow() {
        let size = CGSize(width: 69, height: 52)
        let stowed = place(.up, drag: .zero, start: CGPoint(x: 30, y: 30), size: size)
        XCTAssertEqual(stowed.base.y, 0, "the stowed button has no text area, and its up arrow still comes out of its top")
        let sideways = place(.left, drag: .zero, start: CGPoint(x: 30, y: 30), size: size)
        XCTAssertEqual(sideways.base.x, 0)
    }

    func testASidewaysArrowsBaseStaysInsideTheTextArea() {
        let low = place(.left, drag: CGSize(width: -50, height: 0), start: CGPoint(x: 30, y: button.height - 4))
        XCTAssertLessThanOrEqual(low.base.y + PullArrow.thickness / 2, text.bottom, "never over the keyboard")
        let high = place(.left, drag: CGSize(width: -50, height: 0), start: CGPoint(x: 30, y: 40))
        XCTAssertGreaterThanOrEqual(high.base.y - PullArrow.thickness / 2, text.top, "a contact up in the grip rows does not pull the arrow over them")
    }
}
