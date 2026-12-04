import XCTest
@testable import Pokemux

/// floating.md: positions, pills, wings and the customization record.
final class FloatingGeometryTests: XCTestCase {
    private let space = FloatingGeometry.Space(width: 400, height: 800, dock: 200, notice: 0)

    func testTheHandleSitsAtItsFractionAndStaysClearOfTheDockAndEdges() {
        XCTAssertEqual(FloatingGeometry.center(fraction: CGPoint(x: 0.9, y: 0.7), in: space), CGPoint(x: 360, y: 560))
        XCTAssertEqual(FloatingGeometry.center(fraction: CGPoint(x: 1, y: 0.95), in: space), CGPoint(x: 376, y: 576), "24 from the right edge and 24 above the dock")
        XCTAssertEqual(FloatingGeometry.center(fraction: CGPoint(x: 0, y: 0), in: space), CGPoint(x: 24, y: 24))
        let noticed = FloatingGeometry.Space(width: 400, height: 800, dock: 200, notice: 100)
        XCTAssertEqual(FloatingGeometry.center(fraction: CGPoint(x: 0, y: 0), in: noticed).y, 124, "below the update notice")
    }

    func testAFractionIsTheCenterOverTheSpaceClampedToTheView() {
        XCTAssertEqual(FloatingGeometry.fraction(of: CGPoint(x: 100, y: 400), in: space), CGPoint(x: 0.25, y: 0.5))
        XCTAssertEqual(FloatingGeometry.fraction(of: CGPoint(x: -50, y: 900), in: space), CGPoint(x: 0, y: 1))
    }

    func testPillsOpenTowardTheCenterOfTheScreen() {
        XCTAssertEqual(FloatingGeometry.pillCenters(handle: CGPoint(x: 360, y: 560), in: space),
                       [CGPoint(x: 232, y: 560), CGPoint(x: 232, y: 504), CGPoint(x: 344, y: 504), CGPoint(x: 232, y: 448), CGPoint(x: 344, y: 448)])
    }

    func testAllFivePillsStayInsideAndApartAtEveryCornerOfAShortView() {
        let short = FloatingGeometry.Space(width: 400, height: 300, dock: 0, notice: 0)
        for corner in [CGPoint(x: 24, y: 24), CGPoint(x: 376, y: 24), CGPoint(x: 24, y: 276), CGPoint(x: 376, y: 276)] {
            let pills = FloatingGeometry.pillCenters(handle: corner, in: short)
            for pill in pills {
                XCTAssertGreaterThanOrEqual(pill.x, 48); XCTAssertLessThanOrEqual(pill.x, 352)
                XCTAssertGreaterThanOrEqual(pill.y, 22); XCTAssertLessThanOrEqual(pill.y, 278)
            }
            for (i, a) in pills.enumerated() { for b in pills[(i + 1)...] { XCTAssertTrue(abs(a.x - b.x) >= 96 || abs(a.y - b.y) >= 44, "\(a) and \(b) at \(corner)") } }
        }
    }

    func testDraggingChoosesOnlyBeyondTwentyEightAndOnlyAnEnabledPillNearTheFinger() {
        let pills = FloatingGeometry.pillCenters(handle: CGPoint(x: 360, y: 560), in: space)
        let press = CGPoint(x: 360, y: 560)
        XCTAssertNil(FloatingGeometry.choice(finger: CGPoint(x: 340, y: 560), press: press, pills: pills, enabled: Array(repeating: true, count: 5)), "within 28 of the press")
        XCTAssertEqual(FloatingGeometry.choice(finger: CGPoint(x: 232 + 40, y: 560 - 20), press: press, pills: pills, enabled: Array(repeating: true, count: 5)), 0)
        XCTAssertNil(FloatingGeometry.choice(finger: CGPoint(x: 232, y: 560), press: press, pills: pills, enabled: [false, true, true, true, true]), "disabled pills are never chosen")
        XCTAssertNil(FloatingGeometry.choice(finger: CGPoint(x: 120, y: 300), press: press, pills: pills, enabled: Array(repeating: true, count: 5)))
    }

    func testWingsFillTheRoomAboveTheDockAndTheJoystickMovesInsideWhileTheyAreOpen() {
        let wings = FloatingGeometry.wings(in: space)
        XCTAssertEqual(wings.stride, 48); XCTAssertEqual(wings.size, 44); XCTAssertEqual(wings.radius, 122)
        XCTAssertEqual(FloatingGeometry.openJoystickCenter(CGPoint(x: 30, y: 40), wings: wings, in: space), CGPoint(x: 122 - 24 + 24, y: 122))
        let tight = FloatingGeometry.Space(width: 400, height: 300, dock: 100, notice: 0)
        XCTAssertEqual(FloatingGeometry.wings(in: tight).room, 300, "less than 240 above the dock uses the whole view")
    }
}

final class CustomizationsTests: XCTestCase {
    func testTheRecordKeepsTheWebClientsFieldNamesAndShapes() throws {
        var record = Customizations()
        record.floatingPosition = [0.5, 0.25]; record.joystickPosition = [0.12, 0.7]; record.lastShortcut = "Ctrl-W"
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any]
        XCTAssertEqual(json?["floatingPosition"] as? [Double], [0.5, 0.25])
        XCTAssertEqual(json?["joystickPosition"] as? [Double], [0.12, 0.7])
        XCTAssertEqual(json?["lastShortcut"] as? String, "Ctrl-W")
        XCTAssertNil(json?["floatingFunctions"], "an absent field means the default")
    }
}
