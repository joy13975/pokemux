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

    /// The options stand left of Send, 6 pt clear of its leading edge, above its top; Send's middle is where a press starts.
    private let options = CGRect(x: -6 - 92, y: -6 - 180, width: 92, height: 180), press = CGPoint(x: 34, y: 60)

    private func mode(_ drag: CGSize, held: Bool = false, menu: Bool = true, leftPull: SendPull.Action? = .sendAndRead) -> SendPull.Mode {
        SendPull.mode(drag, from: press, options: options, held: held, menuAvailable: menu) {
            switch $0 { case .down: .readMode; case .up: .send; case .left: leftPull }
        }
    }

    func testThePullFollowsTheFingerAcrossTheBorderBetweenZones() {
        XCTAssertEqual(mode(CGSize(width: -40, height: 60)), .pull(.down, .readMode))
        XCTAssertEqual(mode(CGSize(width: -61, height: 60)), .pull(.left, .sendAndRead), "past 45° the same drag is the left pull")
        XCTAssertEqual(mode(CGSize(width: -40, height: 60)), .pull(.down, .readMode), "and back")
        XCTAssertEqual(mode(CGSize(width: -30, height: -40)), .pull(.up, .send), "a drag up is the send pull")
        XCTAssertEqual(mode(CGSize(width: -40, height: -10), leftPull: nil), .none, "a drag with no pull its way does nothing")
        XCTAssertEqual(mode(CGSize(width: 30, height: 0)), .none, "nor does a drag right")
    }

    /// A hold opens the options; open, they give way only to a pull left beneath them or a pull down (SCRATCH-61c).
    func testOpenOptionsGiveWayOnlyToAPullLeftOrDown() {
        XCTAssertEqual(mode(.zero, held: true), .menu, "holding still opens them")
        XCTAssertEqual(mode(.zero), .none)
        XCTAssertEqual(mode(CGSize(width: -60, height: 0), held: true), .pull(.left, .sendAndRead), "a pull left at Send's height sends, options or not")
        XCTAssertEqual(mode(CGSize(width: 0, height: 60), held: true), .pull(.down, .readMode), "and so does a pull down")
        XCTAssertEqual(mode(CGSize(width: 0, height: -80), held: true), .menu, "a move up keeps them")
        XCTAssertEqual(mode(CGSize(width: -120, height: -75), held: true), .menu, "and so does a finger among them, though it lies nearer left")
        XCTAssertEqual(mode(CGSize(width: -62, height: -35), held: true), .menu, "or halfway on the straight way into the lower left option, still beside Send")
        XCTAssertEqual(mode(CGSize(width: 30, height: 0), held: true), .menu, "and a move right")
        XCTAssertEqual(mode(CGSize(width: 40, height: 0), held: true, menu: false), .none, "no options while the Scratchpad is closed")
        XCTAssertEqual(mode(CGSize(width: -40, height: 0), held: true, menu: false, leftPull: .enter), .pull(.left, .enter), "where a held drag left is still the pull")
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
