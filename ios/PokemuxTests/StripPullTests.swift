import XCTest
@testable import Pokemux

/// Where a release of a shortcut-strip or panel-handle pull lands (input.md INPUT-53 to INPUT-56).
final class StripPullTests: XCTestCase {
    private func landing(shown: Bool, panel: StripPull.Panel = .closed, dy: CGFloat) -> StripPull.Landing {
        StripPull.landing(shown: shown, panel: panel, dy: dy, stripHeight: 74, panelRest: 200, panelMax: 450)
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
        XCTAssertEqual(landing(shown: true, panel: .rest, dy: 60), .closePanel)
        XCTAssertEqual(landing(shown: true, panel: .rest, dy: 59), .stay)
    }

    func testUpFromTheHandleExpandsThePanelAndDownBringsItBackThenClosesIt() {
        XCTAssertEqual(landing(shown: true, panel: .rest, dy: -39), .stay)
        XCTAssertEqual(landing(shown: true, panel: .rest, dy: -40), .expandPanel)
        XCTAssertEqual(landing(shown: true, panel: .expanded, dy: 39), .stay)
        XCTAssertEqual(landing(shown: true, panel: .expanded, dy: 40), .restPanel)
        XCTAssertEqual(landing(shown: true, panel: .expanded, dy: 250 + 59), .restPanel, "short of closing from the rest height")
        XCTAssertEqual(landing(shown: true, panel: .expanded, dy: 250 + 60), .closePanel, "60 below the rest height closes it")
        XCTAssertEqual(StripPull.landing(shown: true, panel: .rest, dy: -80, stripHeight: 74, panelRest: 200, panelMax: 200), .stay,
                       "a panel whose content fits at rest has nothing to expand into")
    }

    private func heights(shown: Bool, panel: StripPull.Panel = .closed, dy: CGFloat) -> StripPull.Heights {
        StripPull.heights(shown: shown, panel: panel, dy: dy, stripHeight: 74, panelRest: 200, panelMax: 450)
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

    func testWithThePanelOpenTheHandleResizesItLiveWithinItsContent() {
        XCTAssertEqual(heights(shown: true, panel: .rest, dy: 70), StripPull.Heights(strip: 74, panel: 130))
        XCTAssertEqual(heights(shown: true, panel: .rest, dy: 900), StripPull.Heights(strip: 74, panel: 0))
        XCTAssertEqual(heights(shown: true, panel: .rest, dy: -40), StripPull.Heights(strip: 74, panel: 240), "up grows it")
        XCTAssertEqual(heights(shown: true, panel: .rest, dy: -900), StripPull.Heights(strip: 74, panel: 450), "never past its content or the limit")
        XCTAssertEqual(heights(shown: true, panel: .expanded, dy: 100), StripPull.Heights(strip: 74, panel: 350))
    }

    func testPastTheStripsMinimumTheDragCarriesOnAsAPushOnTheScratchpad() {
        XCTAssertEqual(heights(shown: true, dy: 74 + 30).push, 30)
        XCTAssertEqual(heights(shown: false, dy: 50).push, 50, "the strip is already stowed, so all of it pushes")
        XCTAssertEqual(heights(shown: true, dy: 40).push, 0, "still shrinking the strip")
        XCTAssertEqual(heights(shown: true, panel: .rest, dy: 400).push, 0, "with the panel open it only shrinks the panel")
        XCTAssertEqual(heights(shown: false, dy: -50).push, 0, "up never pushes")
    }
}
