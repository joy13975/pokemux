import XCTest

/// Rotates the device and saves one screenshot per orientation, so the safe-area layout can be checked on a simulator.
final class SafeAreaScreenshotTests: XCTestCase {
    func testScreenshotsInEveryOrientation() throws {
        let shotDir = try Fixture.env("PMX_SHOT_DIR")
        _ = try Fixture.launch()
        let orientations: [(String, UIDeviceOrientation)] = [
            ("portrait", .portrait), ("landscape-left", .landscapeLeft), ("landscape-right", .landscapeRight),
        ]
        for (name, orientation) in orientations {
            XCUIDevice.shared.orientation = orientation
            Thread.sleep(forTimeInterval: 3)
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(shotDir)/\(name).png"))
        }
        XCUIDevice.shared.orientation = .portrait
    }
}
