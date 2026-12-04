import XCTest

/// Launches the app against the Pokemux browser fixture. Inputs come from the test runner's environment
/// (`TEST_RUNNER_PMX_*` on the xcodebuild command line); scripts/sim-shots.sh and scripts/sim-keyboard.sh set them.
enum Fixture {
    static func env(_ key: String) throws -> String { try XCTUnwrap(ProcessInfo.processInfo.environment[key], "\(key) is not set") }

    static func launch(surfaceKey: String = "PMX_SURFACE") throws -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PokemuxOrigin", try env("PMX_ORIGIN"), "-PokemuxSession", try env("PMX_SESSION"),
                               "-PokemuxStartWorkspace", try env("PMX_WORKSPACE"), "-PokemuxStartSurface", try env(surfaceKey)]
        app.launch()
        XCTAssertTrue(app.buttons["Workspaces"].waitForExistence(timeout: 30), "the app did not reach the connected screen")
        return app
    }
}
