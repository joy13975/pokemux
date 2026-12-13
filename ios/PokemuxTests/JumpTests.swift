import XCTest
@testable import Pokemux

final class JumpTests: XCTestCase {
    func testRepeatedPairSurvivesUnrelatedVisitsWithoutDuplicatingRecentTargets() {
        var history = JumpHistory()
        let pairing = ["editor", "benchmark", "editor", "benchmark", "editor", "benchmark"]
        for id in pairing + ["research", "music", "atlas", "draft", "other", "deleted", "editor"] {
            history.visit(id)
        }
        let available = Set(["editor", "benchmark", "research", "music", "atlas", "draft"])
        let picks = history.choices(from: "editor", eligible: available)
        XCTAssertEqual(picks[.upperLeft], "draft")
        XCTAssertEqual(picks[.upperRight], "atlas")
        XCTAssertEqual(picks[.lowerLeft], "benchmark")
        XCTAssertEqual(Set(picks.values).count, picks.count)
        XCTAssertNil(picks[.lowerRight])
        history.visit("benchmark")
        let next = history.choices(from: "benchmark", eligible: available)
        XCTAssertEqual(next[.upperLeft], "editor")
    }

    func testAStillRelevantPredictionStaysUnderTheSameThumb() {
        var history = JumpHistory()
        let available: Set = ["editor", "diagnostics", "review", "music", "planner"]
        let visits = ["editor", "diagnostics", "editor", "review", "music", "planner", "editor"]
        for id in visits { history.visit(id) }
        let first = history.choices(from: "editor", eligible: available)
        for id in ["diagnostics", "music", "planner", "editor"] { history.visit(id) }
        let next = history.choices(from: "editor", eligible: available)
        XCTAssertEqual(first, next)
    }

    func testSteeringOutOfSingleTabDrawerAndBack() {
        let target = JumpDestination(workspace: "notes", surface: "entry", workspaceTitle: "Journal", title: "December")
        func pull(_ x: CGFloat, _ y: CGFloat) -> SwipeZones.State {
            SwipeZones.state(dx: x, shortSide: 400, hasPrevious: false, hasNext: false, dy: y, choices: [.upperLeft: target])
        }
        guard case .drawer(.left, _, true, _) = pull(120, -12) else { return XCTFail("ordinary pull must open sidebar") }
        guard case .jump(let destination, .upperLeft, _, true) = pull(120, -80) else { return XCTFail("steer above sidebar") }
        XCTAssertEqual(destination, target)
        guard case .jump(_, _, _, false) = pull(25, -22) else { return XCTFail("retracting must disarm") }
        XCTAssertEqual(pull(0, -10), .idle)
        guard case .drawer(.right, _, true, _) = pull(-120, 0) else { return XCTFail("straight pull must restore menu") }
    }
}
