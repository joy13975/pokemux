import XCTest
@testable import Pokemux

/// The haptics of a left or right swipe: one at each gate, and a ramp between them (gestures.md GEST-15b).
final class SwipeHapticsTests: XCTestCase {
    private func tab(_ pull: CGFloat, armed: Bool = true) -> SwipeZones.State { .tab(direction: 1, progress: 1, armed: armed, pull: pull) }
    private func drawer(opens: Bool = true) -> SwipeZones.State { .drawer(.right, distance: 100, opens: opens, fade: 1) }

    func testEnteringTheTabZoneTapsOnceAndStartsTheRampAtItsLowEnd() {
        var haptics = SwipeHaptics()
        XCTAssertEqual(haptics.events(for: .idle), [])
        XCTAssertEqual(haptics.events(for: tab(0, armed: false)), [], "nothing before the tab arms")
        XCTAssertEqual(haptics.events(for: tab(0)), [.tabGate, .ramp(SwipeHaptics.rampLow)])
    }

    func testTheRampRisesWithThePullAndOnlyReportsRealChanges() {
        var haptics = SwipeHaptics()
        _ = haptics.events(for: tab(0))
        XCTAssertEqual(haptics.events(for: tab(0.005)), [], "a change too small to feel")
        XCTAssertEqual(haptics.events(for: tab(0.5)), [.ramp(SwipeHaptics.rampLow + 0.5 * (SwipeHaptics.rampHigh - SwipeHaptics.rampLow))])
        XCTAssertEqual(haptics.events(for: tab(1)), [.ramp(SwipeHaptics.rampHigh)])
    }

    func testCrossingIntoTheSidebarZoneEndsTheRampAndGivesADifferentTapOnce() {
        var haptics = SwipeHaptics()
        _ = haptics.events(for: tab(0)); _ = haptics.events(for: tab(1))
        XCTAssertEqual(haptics.events(for: drawer()), [.stop, .drawerGate])
        XCTAssertEqual(haptics.events(for: drawer()), [], "no repeat while the finger stays in the zone")
    }

    func testPullingBackThroughTheGatesPlaysThemAgain() {
        var haptics = SwipeHaptics()
        _ = haptics.events(for: tab(0)); _ = haptics.events(for: drawer())
        XCTAssertEqual(haptics.events(for: tab(0.9)), [.tabGate, .ramp(SwipeHaptics.rampLow + 0.9 * (SwipeHaptics.rampHigh - SwipeHaptics.rampLow))])
        XCTAssertEqual(haptics.events(for: tab(0, armed: false)), [.stop], "leaving the tab zone ends the ramp")
        XCTAssertEqual(haptics.events(for: tab(0)), [.tabGate, .ramp(SwipeHaptics.rampLow)])
    }

    func testWithNoAdjacentTabOnlyTheSidebarGateSounds() {
        var haptics = SwipeHaptics()
        XCTAssertEqual(haptics.events(for: drawer(opens: false)), [], "the drawer has not reached its commit distance")
        XCTAssertEqual(haptics.events(for: drawer()), [.drawerGate])
    }

    func testEndingTheSwipeStopsTheRampOnlyWhenOneIsPlaying() {
        var haptics = SwipeHaptics()
        XCTAssertEqual(haptics.events(for: .idle), [])
        _ = haptics.events(for: tab(0.4))
        XCTAssertEqual(haptics.events(for: .idle), [.stop])
        XCTAssertEqual(haptics.events(for: .idle), [])
        XCTAssertEqual(haptics.events(for: tab(0.4)), [.tabGate, .ramp(SwipeHaptics.rampLow + 0.4 * (SwipeHaptics.rampHigh - SwipeHaptics.rampLow))], "a new swipe starts fresh")
    }
}
