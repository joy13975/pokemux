import XCTest
@testable import Pokemux

/// Where a release of a shortcut-strip pull lands (input.md INPUT-53 to INPUT-55).
final class StripPullTests: XCTestCase {
    private func landing(shown: Bool, panel: Bool = false, dy: CGFloat) -> StripPull.Landing {
        StripPull.landing(shown: shown, panelOpen: panel, dy: dy, stripHeight: 74)
    }

    func testAPullUpFromStowedShowsTheStripOrCarriesOnToThePanel() {
        XCTAssertEqual(landing(shown: false, dy: -30), .stay, "under 40 springs back")
        XCTAssertEqual(landing(shown: false, dy: -50), .showStrip)
        XCTAssertEqual(landing(shown: false, dy: -120), .showStrip, "past the strip but not 60 beyond it")
        XCTAssertEqual(landing(shown: false, dy: -140), .openPanel, "the strip's height plus 60 reaches the panel in the same drag")
    }

    func testPullsFromTheStripAndThePanelAreAsBefore() {
        XCTAssertEqual(landing(shown: true, dy: -59), .stay)
        XCTAssertEqual(landing(shown: true, dy: -60), .openPanel)
        XCTAssertEqual(landing(shown: true, dy: 40), .stowStrip)
        XCTAssertEqual(landing(shown: true, dy: 20), .stay)
        XCTAssertEqual(landing(shown: true, panel: true, dy: 60), .closePanel)
        XCTAssertEqual(landing(shown: true, panel: true, dy: 59), .stay)
        XCTAssertEqual(landing(shown: true, panel: true, dy: -80), .stay)
    }
}
