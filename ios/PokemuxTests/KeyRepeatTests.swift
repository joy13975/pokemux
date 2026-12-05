import XCTest
@testable import Pokemux

/// A held wing sends at once, then repeats (floating.md FLOAT-88, FLOAT-89); a tap shorter than one run-loop turn still sends.
@MainActor
final class KeyRepeatTests: XCTestCase {
    func testAPressReleasedBeforeTheTaskStartedStillSendsOnce() async {
        var sent = 0
        let task = Task { await KeyRepeat.run { sent += 1; return true } }
        task.cancel()
        await task.value
        XCTAssertEqual(sent, 1)
    }

    func testAHeldPressSendsAgainAfterTheFirstDeliveryAndStopsOnRelease() async {
        var sent = 0
        let task = Task { await KeyRepeat.run(first: .milliseconds(20), then: .milliseconds(10)) { sent += 1; return true } }
        try? await Task.sleep(for: .milliseconds(120))
        task.cancel()
        await task.value
        let atRelease = sent
        XCTAssertGreaterThan(atRelease, 3)
        try? await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(sent, atRelease, "nothing is sent after release")
    }

    func testARefusedDeliveryEndsTheRepeat() async {
        var sent = 0
        await KeyRepeat.run(first: .milliseconds(5), then: .milliseconds(5)) { sent += 1; return false }
        XCTAssertEqual(sent, 1)
    }
}
