import XCTest
@testable import Pokemux

/// The pull arrow comes out of the button straight along its zone and its shadow follows the finger, with the icon clear of the finger (scratchpad.md SCRATCH-61c).
final class PullArrowTests: XCTestCase {
    private let button = CGSize(width: 69, height: 300)
    /// The text area is the bottom 64 pt of the button.
    private let text = (top: CGFloat(236), bottom: CGFloat(300))

    private func place(_ zone: SendPull.Zone, drag: CGSize, start: CGPoint, size: CGSize? = nil) -> PullArrow.Placement {
        PullArrow.placement(zone: zone, button: size ?? button, textTop: text.top, textBottom: size?.height ?? text.bottom, start: start,
                            finger: CGPoint(x: start.x + drag.width, y: start.y + drag.height))
    }

    /// How far the icon's centre lies ahead of the finger along the arrow.
    private func iconLead(_ placed: PullArrow.Placement, finger: CGPoint) -> CGFloat {
        let icon = CGPoint(x: placed.base.x + placed.iconDistance * placed.direction.dx, y: placed.base.y + placed.iconDistance * placed.direction.dy)
        return (icon.x - finger.x) * placed.direction.dx + (icon.y - finger.y) * placed.direction.dy
    }

    private func angle(_ v: CGVector) -> CGFloat { atan2(v.dy, v.dx) }

    private func shadow(drag: CGSize, start: CGPoint) -> PullArrow.Placement {
        PullArrow.shadow(button: button, textTop: text.top, textBottom: text.bottom, start: start, finger: CGPoint(x: start.x + drag.width, y: start.y + drag.height))
    }

    func testTheArrowPointsStraightAlongItsZoneWhileItsShadowPointsAtTheFinger() {
        let start = CGPoint(x: 30, y: 268)
        for drag in [CGSize(width: -100, height: 40), CGSize(width: -100, height: -90)] {
            XCTAssertEqual(angle(place(.left, drag: drag, start: start).direction), .pi, accuracy: 0.001, "the arrow stays level at \(drag)")
            XCTAssertEqual(angle(shadow(drag: drag, start: start).direction), atan2(drag.height, drag.width), accuracy: 0.001, "the shadow lies at the finger's angle")
        }
        let steep = CGSize(width: -80, height: 30)
        XCTAssertEqual(angle(place(.down, drag: steep, start: start).direction), .pi / 2, accuracy: 0.001, "a down arrow stays straight down")
        XCTAssertEqual(angle(shadow(drag: steep, start: start).direction), atan2(30, -80), accuracy: 0.001, "and its shadow goes past 45°")
    }

    func testTheShadowLiesUnderTheArrowOnItsAxisAndSlidesRoundTheCornerWithoutAJump() {
        let start = CGPoint(x: 30, y: 268)
        func tip(_ p: PullArrow.Placement) -> CGPoint { CGPoint(x: p.base.x + p.length * p.direction.dx, y: p.base.y + p.length * p.direction.dy) }
        for (zone, drag) in [(SendPull.Zone.left, CGSize(width: -100, height: 0)), (.down, CGSize(width: 0, height: 100))] {
            let arrow = place(zone, drag: drag, start: start), trail = shadow(drag: drag, start: start)
            XCTAssertEqual(tip(trail).x, tip(arrow).x, accuracy: 0.001); XCTAssertEqual(tip(trail).y, tip(arrow).y, accuracy: 0.001, "the shadow ends under the arrow's tip")
            XCTAssertEqual(angle(trail.direction), angle(arrow.direction), accuracy: 0.001)
        }
        var last: CGPoint?
        for degrees in stride(from: 90.0, through: 180.0, by: 1.0) {
            let a = degrees * .pi / 180, base = shadow(drag: CGSize(width: 100 * cos(a), height: 100 * sin(a)), start: start).base
            if let last { XCTAssertLessThan(hypot(base.x - last.x, base.y - last.y), 4, "the base moves a little for a 1° turn, at \(degrees)°") }
            last = base
        }
    }

    func testALeftArrowStartsAtTheButtonsLeadingEdgeAndItsIconStaysAheadOfTheFinger() {
        let start = CGPoint(x: 30, y: 268)
        for drag in [CGSize(width: 0, height: 0), CGSize(width: -40, height: 10), CGSize(width: -100, height: -30), CGSize(width: -300, height: 0)] {
            let placed = place(.left, drag: drag, start: start)
            XCTAssertEqual(placed.base, CGPoint(x: 0, y: start.y), "it comes out of the button's leading edge, level with the contact")
            XCTAssertGreaterThanOrEqual(placed.length, PullArrow.minLength)
            XCTAssertGreaterThanOrEqual(iconLead(placed, finger: CGPoint(x: start.x + drag.width, y: start.y + drag.height)), PullArrow.clearance - 0.001, "the finger does not cover the icon at \(drag)")
        }
    }

    func testAnUpArrowStartsAtTheButtonsTopEdgeAndStaysInsideTheButtonsWidth() {
        let placed = place(.up, drag: .zero, start: CGPoint(x: 5, y: 250))
        XCTAssertEqual(placed.base.y, 0)
        XCTAssertGreaterThanOrEqual(placed.base.x - PullArrow.thickness / 2, 0, "centred on the contact but never wider than the column's edge")
        XCTAssertLessThanOrEqual(placed.base.x + PullArrow.thickness / 2, button.width)
    }

    func testADownArrowComesOutOfTheButtonsBottomEdgeOverWhereTheKeysWere() {
        let start = CGPoint(x: 30, y: 280)
        for dx in [-50, 0, 50] as [CGFloat] {
            let drag = CGSize(width: dx, height: 60), placed = place(.down, drag: drag, start: start)
            XCTAssertEqual(placed.base, CGPoint(x: start.x, y: button.height), "its base on the button's bottom edge, which is the keyboard's top edge")
            XCTAssertGreaterThanOrEqual(iconLead(placed, finger: CGPoint(x: start.x + dx, y: start.y + 60)), PullArrow.clearance - 0.001, "the finger does not cover the icon at \(drag)")
        }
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
