import XCTest
@testable import Pokemux

/// A drag down on Send pulls the keyboard away; any other drag still opens the Send options (scratchpad.md SCRATCH-61).
final class SendPullTests: XCTestCase {
    func testOnlyADragDownThatIsMoreDownThanSidewaysIsAPullDown() {
        XCTAssertTrue(SendPull.isDownward(CGSize(width: 2, height: 8)))
        XCTAssertTrue(SendPull.isDownward(CGSize(width: -8, height: 8)))
        XCTAssertFalse(SendPull.isDownward(CGSize(width: 0, height: 5)), "under the 6 pt slop")
        XCTAssertFalse(SendPull.isDownward(CGSize(width: 12, height: 8)), "more sideways than down")
        XCTAssertFalse(SendPull.isDownward(CGSize(width: 0, height: -20)), "up opens the options")
    }

    func testTheGaugeFillsOverTheCommitDistanceAndArmsWhenFull() {
        XCTAssertEqual(SendPull.progress(0), 0)
        XCTAssertEqual(SendPull.progress(DockMetrics.commitDistance / 2), 0.5, accuracy: 0.001)
        XCTAssertEqual(SendPull.progress(DockMetrics.commitDistance), 1)
        XCTAssertEqual(SendPull.progress(300), 1, "never past full")
        XCTAssertEqual(SendPull.progress(-10), 0)
        XCTAssertFalse(SendPull.isArmed(DockMetrics.commitDistance - 1))
        XCTAssertTrue(SendPull.isArmed(DockMetrics.commitDistance))
    }
}
