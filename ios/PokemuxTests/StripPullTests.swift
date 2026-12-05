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

    private func heights(shown: Bool, panel: Bool = false, dy: CGFloat) -> StripPull.Heights {
        StripPull.heights(shown: shown, panelOpen: panel, dy: dy, stripHeight: 74, panelHeight: 200)
    }

    func testFromStowedTheStripGrowsFirstAndThePanelPullsOutOfItsTopEdgeAfter() {
        XCTAssertEqual(heights(shown: false, dy: -30), StripPull.Heights(strip: 30, panel: nil))
        XCTAssertEqual(heights(shown: false, dy: -74), StripPull.Heights(strip: 74, panel: nil), "the strip is full and the panel has not begun")
        XCTAssertEqual(heights(shown: false, dy: -104), StripPull.Heights(strip: 74, panel: 30))
        XCTAssertEqual(heights(shown: false, dy: -900), StripPull.Heights(strip: 74, panel: 200), "never taller than its own height")
        XCTAssertEqual(heights(shown: false, dy: 40), StripPull.Heights(strip: 0, panel: nil, push: 40), "down from stowed leaves the strip and pushes the Scratchpad")
    }

    func testFromTheStripTheNextPullGrowsThePanelAndDownShrinksTheStrip() {
        XCTAssertEqual(heights(shown: true, dy: -50), StripPull.Heights(strip: 74, panel: 50))
        XCTAssertEqual(heights(shown: true, dy: 30), StripPull.Heights(strip: 44, panel: nil))
        XCTAssertEqual(heights(shown: true, dy: 500), StripPull.Heights(strip: 0, panel: nil, push: 426))
    }

    func testWithThePanelOpenADragDownShrinksItLiveAndUpChangesNothing() {
        XCTAssertEqual(heights(shown: true, panel: true, dy: 70), StripPull.Heights(strip: 74, panel: 130))
        XCTAssertEqual(heights(shown: true, panel: true, dy: 900), StripPull.Heights(strip: 74, panel: 0))
        XCTAssertEqual(heights(shown: true, panel: true, dy: -40), StripPull.Heights(strip: 74, panel: 200))
    }

    func testPastTheStripsMinimumTheDragCarriesOnAsAPushOnTheScratchpad() {
        XCTAssertEqual(heights(shown: true, dy: 74 + 30).push, 30)
        XCTAssertEqual(heights(shown: false, dy: 50).push, 50, "the strip is already stowed, so all of it pushes")
        XCTAssertEqual(heights(shown: true, dy: 40).push, 0, "still shrinking the strip")
        XCTAssertEqual(heights(shown: true, panel: true, dy: 400).push, 0, "with the panel open it only shrinks the panel")
        XCTAssertEqual(heights(shown: false, dy: -50).push, 0, "up never pushes")
    }
}
