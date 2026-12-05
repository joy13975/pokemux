import XCTest
@testable import Pokemux

/// terminal.md TERM-113 and TERM-117.
final class BlockSelectionTests: XCTestCase {
    private func span(_ column: Int, _ text: String, invisible: Bool = false) -> Span {
        var style = CellStyle(); style.invisible = invisible
        return Span(row: 0, column: column, text: text, cellWidth: CellWidth.of(text), style: style)
    }

    private func cell(_ column: Int, _ line: Int) -> TerminalHit.Cell { .init(column: column, line: line) }

    func testOnlyTheChosenColumnsOfATableAreCopiedInEitherDragDirection() {
        let lines = [[span(0, "name  size")], [span(0, "abc   123")], [span(0, "de    45")]]
        XCTAssertEqual(BlockSelection.text(lines: lines, from: cell(6, 0), to: cell(9, 2)), "size\n123\n45")
        XCTAssertEqual(BlockSelection.text(lines: lines, from: cell(9, 2), to: cell(6, 0)), "size\n123\n45")
    }

    func testGapsAreSpacesBlankRowsAreKeptAndTrailingSpacesGo() {
        let lines = [[span(0, "a"), span(4, "b")], [], [span(1, "c")]]
        XCTAssertEqual(BlockSelection.text(lines: lines, from: cell(0, 0), to: cell(6, 2)), "a   b\n\n c")
        XCTAssertEqual(BlockSelection.text(lines: lines, from: cell(2, 0), to: cell(5, 0)), "  b", "missing cells from the left edge are spaces")
    }

    func testAWideGraphemeThatOverlapsTheColumnsIsIncludedWhole() {
        let lines = [[span(0, "日本語")]]
        XCTAssertEqual(BlockSelection.text(lines: lines, from: cell(1, 0), to: cell(2, 0)), "日本", "cells 1 and 2 touch the first two characters")
        XCTAssertEqual(BlockSelection.text(lines: lines, from: cell(5, 0), to: cell(5, 0)), "語")
    }

    func testConcealedTextBecomesSpacesAndZeroWidthGraphemesAreSkipped() {
        let lines = [[span(0, "ab"), span(2, "secret", invisible: true), span(8, "cd")]]
        XCTAssertEqual(BlockSelection.text(lines: lines, from: cell(0, 0), to: cell(9, 0)), "ab      cd")
        let combining = [[span(0, "e\u{0301}x")]]
        XCTAssertEqual(BlockSelection.text(lines: combining, from: cell(0, 0), to: cell(1, 0)), "e\u{0301}x")
    }

    func testDragPointsNearAnEdgeAreEasedSoTheEdgeCellCanBeReached() {
        XCTAssertEqual(BlockSelection.eased(100, min: 0, max: 400, rim: 24), 100, "far from an edge: unchanged")
        XCTAssertEqual(BlockSelection.eased(48, min: 0, max: 400, rim: 24), 48, "at twice the rim: unchanged")
        XCTAssertEqual(BlockSelection.eased(24, min: 0, max: 400, rim: 24), 0, accuracy: 0.0001, "at the rim: on the edge")
        XCTAssertEqual(BlockSelection.eased(36, min: 0, max: 400, rim: 24), 21, accuracy: 0.0001, "t = 0.5 gives 24 × 0.25 × 3.5")
        XCTAssertEqual(BlockSelection.eased(376, min: 0, max: 400, rim: 24), 400 - 0.01, accuracy: 0.0001, "the far edge stays inside the last cell")
    }

    func testTheRimIsAQuarterOfASmallVisibleExtent() {
        XCTAssertEqual(BlockSelection.rim(extent: 60), 15)
        XCTAssertEqual(BlockSelection.rim(extent: 400), 24)
    }
}

/// terminal.md TERM-103 and TERM-27: the painted rows as text.
final class PlainTextTests: XCTestCase {
    private func span(_ column: Int, _ text: String, invisible: Bool = false) -> Span {
        var style = CellStyle(); style.invisible = invisible
        return Span(row: 0, column: column, text: text, cellWidth: CellWidth.of(text), style: style)
    }

    func testGapsAreSpacesEachRowIsALineAndConcealedTextIsBlanked() {
        let lines = [[span(0, "ab"), span(4, "cd")], [], [span(1, "x"), span(2, "hid", invisible: true)]]
        XCTAssertEqual(PlainText.rows(lines), ["ab  cd", "", " x   "])
        XCTAssertEqual(PlainText.string(lines), "ab  cd\n\n x   ")
    }

    func testSpansOutOfColumnOrderAreRead() {
        XCTAssertEqual(PlainText.rows([[span(3, "b"), span(0, "a")]]), ["a  b"])
    }
}
