import XCTest
@testable import Pokemux

/// The direction of a drag on Send chooses its pull: within 45° of down, left or up (scratchpad.md SCRATCH-61c).
final class SendPullTests: XCTestCase {
    func testAPullIsThePullWhoseDirectionTheDragIsWithin45DegreesOf() {
        XCTAssertEqual(SendPull.zone(CGSize(width: 2, height: 8)), .down)
        XCTAssertEqual(SendPull.zone(CGSize(width: 0, height: -20)), .up)
        XCTAssertEqual(SendPull.zone(CGSize(width: -40, height: -30)), .left, "a diagonal nearer left than up is left")
        XCTAssertEqual(SendPull.zone(CGSize(width: -8, height: 2)), .left)
        XCTAssertEqual(SendPull.zone(CGSize(width: -30, height: -40)), .up)
        XCTAssertEqual(SendPull.zone(CGSize(width: -8, height: 8)), .down, "a tie goes to vertical")
        XCTAssertEqual(SendPull.zone(CGSize(width: 8, height: -8)), .up)
    }

    func testADragToTheRightOrUnderTheSlopIsNoPull() {
        XCTAssertNil(SendPull.zone(CGSize(width: 40, height: 0)))
        XCTAssertNil(SendPull.zone(CGSize(width: 12, height: 8)), "more right than down")
        XCTAssertNil(SendPull.zone(CGSize(width: 0, height: 5)), "under the 6 pt slop")
        XCTAssertNil(SendPull.zone(CGSize(width: -5, height: 0)))
    }

    private func mode(_ drag: CGSize, held: Bool = false, inMenu: Bool = false, menu: Bool = true) -> SendPull.Mode {
        SendPull.mode(drag, held: held, inMenu: inMenu, menuAvailable: menu) { $0 == .down ? .readMode : $0 == .up ? .send : menu ? nil : .enter }
    }

    func testThePullFollowsTheFingerAcrossTheBorderBetweenZones() {
        XCTAssertEqual(mode(CGSize(width: -40, height: 60)), .pull(.down, .readMode))
        XCTAssertEqual(mode(CGSize(width: -61, height: 60)), .none, "past 45° the same drag is no pull, and only a hold opens the options")
        XCTAssertEqual(mode(CGSize(width: -40, height: 60)), .pull(.down, .readMode), "and back")
        XCTAssertEqual(mode(CGSize(width: -30, height: -40)), .pull(.up, .send), "a drag up is the send pull")
    }

    func testTheOptionsAndAPullNeverShowTogether() {
        XCTAssertEqual(mode(CGSize(width: -40, height: -10)), .none, "a drag left with no left pull does nothing: only a hold opens the options")
        XCTAssertEqual(mode(CGSize(width: -40, height: -10), held: true), .menu, "a held finger on its way to them keeps them")
        XCTAssertEqual(mode(CGSize(width: -10, height: -80), inMenu: true), .menu, "a finger on its way to or in the options keeps them, whatever its angle")
        XCTAssertEqual(mode(CGSize(width: -10, height: -80)), .pull(.up, .send), "a finger that leaves them upward gets the send pull")
        XCTAssertEqual(mode(CGSize(width: 0, height: 100)), .pull(.down, .readMode), "and one that leaves them downward the down pull")
        XCTAssertEqual(mode(CGSize(width: 30, height: 0)), .none, "nor does a drag right")
        XCTAssertEqual(mode(.zero, held: true), .menu, "holding still opens them")
        XCTAssertEqual(mode(.zero), .none)
        XCTAssertEqual(mode(CGSize(width: 40, height: 0), menu: false), .none, "no options while the Scratchpad is closed")
        XCTAssertEqual(mode(CGSize(width: -40, height: 0), menu: false), .pull(.left, .enter), "where a drag left is the Enter pull")
    }

    /// The options stand left of Send, 6 pt clear of its leading edge, above its top.
    func testTheOptionsHoldTheFingerFromSendAllTheWayToThem() {
        let send = CGRect(x: 0, y: 0, width: 69, height: 123), options = CGRect(x: -6 - 92, y: -6 - 180, width: 92, height: 180)
        func holds(_ x: CGFloat, _ y: CGFloat) -> Bool { SendPull.optionsHold(CGPoint(x: x, y: y), options: options, button: send) }
        XCTAssertTrue(holds(-50, -100), "inside the options")
        XCTAssertTrue(holds(34, 60), "on Send")
        XCTAssertTrue(holds(-3, -3), "in the gap between them")
        XCTAssertTrue(holds(-40, 0), "on the way from Send's middle to the bottom-left option")
        XCTAssertFalse(holds(34, -100), "straight up from Send, where the send pull goes")
        XCTAssertFalse(holds(34, 160), "below Send")
        XCTAssertFalse(holds(-200, 0), "far out to the left")
    }

    func testTheGaugeFillsOverTheCommitDistanceAndArmsWhenFull() {
        let commit = DockMetrics.commitDistance
        func state(_ down: CGFloat) -> SendPull.State { SendPull.state(CGSize(width: 0, height: down), zone: .down, action: .readMode) }
        XCTAssertEqual(state(0).progress, 0)
        XCTAssertEqual(state(commit / 2).progress, 0.5, accuracy: 0.001)
        XCTAssertEqual(state(commit).progress, 1)
        XCTAssertEqual(state(300).progress, 1, "never past full")
        XCTAssertEqual(state(-10).progress, 0)
        XCTAssertFalse(state(commit - 1).armed)
        XCTAssertTrue(state(commit).armed)
    }
}
