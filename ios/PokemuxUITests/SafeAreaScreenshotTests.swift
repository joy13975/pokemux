import XCTest

/// Rotates the device and saves one screenshot per orientation, so the safe-area layout can be checked on a simulator.
/// Inputs come from the test runner's environment (`TEST_RUNNER_PMX_*` on the xcodebuild command line); see scripts/sim-shots.sh.
final class SafeAreaScreenshotTests: XCTestCase {
    func testScreenshotsInEveryOrientation() throws {
        let env = ProcessInfo.processInfo.environment
        let required = ["PMX_ORIGIN", "PMX_SESSION", "PMX_WORKSPACE", "PMX_SURFACE", "PMX_SHOT_DIR"]
        let values = try required.map { key in try XCTUnwrap(env[key], "\(key) is not set") }
        let (origin, session, workspace, surface, shotDir) = (values[0], values[1], values[2], values[3], values[4])

        let app = XCUIApplication()
        app.launchArguments = ["-PokemuxOrigin", origin, "-PokemuxSession", session,
                               "-PokemuxStartWorkspace", workspace, "-PokemuxStartSurface", surface]
        app.launch()

        let orientations: [(String, UIDeviceOrientation)] = [
            ("portrait", .portrait), ("landscape-left", .landscapeLeft), ("landscape-right", .landscapeRight),
        ]
        for (name, orientation) in orientations {
            XCUIDevice.shared.orientation = orientation
            Thread.sleep(forTimeInterval: 3)
            let png = XCUIScreen.main.screenshot().pngRepresentation
            try png.write(to: URL(fileURLWithPath: "\(shotDir)/\(name).png"))
        }
        XCUIDevice.shared.orientation = .portrait
    }
}
