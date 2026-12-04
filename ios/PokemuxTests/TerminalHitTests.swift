import XCTest
@testable import Pokemux

/// Ported from the web client's tests/visible-links.test.mjs, so both clients find the same link under a tap.
final class TerminalLinkTests: XCTestCase {
    private func span(_ column: Int, _ text: String, invisible: Bool = false, cellWidth: Int? = nil) -> Span {
        var style = CellStyle()
        style.invisible = invisible
        return Span(row: 0, column: column, text: text, cellWidth: cellWidth ?? CellWidth.of(text), style: style)
    }

    func testURLsKeepCellIdentityAcrossStyledRunsWideGraphemesAndPunctuation() {
        let lines = [[span(0, "日本 e\u{301} ("), span(8, "https://example.test/a_(b)"), span(34, "). next")], [span(0, "https://example.test/?x=1&y=2")], []]
        XCTAssertEqual(TerminalLinks.url(in: lines, line: 0, column: 10, columns: 80)?.absoluteString, "https://example.test/a_(b)")
        XCTAssertEqual(TerminalLinks.url(in: lines, line: 0, column: 31, columns: 80)?.absoluteString, "https://example.test/a_(b)")
        for column in [0, 1, 7, 34, 35, 38] { XCTAssertNil(TerminalLinks.url(in: lines, line: 0, column: column, columns: 80), "column \(column)") }
        XCTAssertEqual(TerminalLinks.url(in: lines, line: 1, column: 2, columns: 80)?.absoluteString, "https://example.test/?x=1&y=2")
    }

    func testUnsafeSchemesLabelsInvisibleTextAndBackslashesAreNotLinks() {
        for text in ["javascript:alert(1)", "file:///tmp/test", "Open the benchmark report", "javascript:https://example.test", "https://example.test\\evil"] {
            let lines = [[span(0, text)], [], []]
            for column in 0..<text.count { XCTAssertNil(TerminalLinks.url(in: lines, line: 0, column: column, columns: 80), text) }
        }
        XCTAssertNil(TerminalLinks.url(in: [[span(0, "https://example.test", invisible: true)], []], line: 0, column: 5, columns: 80))
    }

    func testAURLEndingInTheLastColumnOpensOnlyWhenTheNextRowProvesItsEnd() {
        let value = "https://example.test/path"
        for (next, expected) in [(" next line", value), ("", value), ("wrapped-path", nil)] as [(String, String?)] {
            let lines = [[span(0, value)], next.isEmpty ? [] : [span(0, next)], []]
            XCTAssertEqual(TerminalLinks.url(in: lines, line: 0, column: 6, columns: value.count)?.absoluteString, expected, next)
        }
        let query = [[span(0, value + "?")], [span(0, "continuation=value")], []]
        XCTAssertNil(TerminalLinks.url(in: query, line: 0, column: 6, columns: value.count + 1), "trailing punctuation still reaches the edge before trimming")
        XCTAssertNil(TerminalLinks.url(in: [[span(0, "https://example.test/")], [span(0, "remaining-path")]], line: 0, column: 5, columns: 21))
    }

    func testInconsistentWidthsGapsAndClippedDestinationsAreNotLinks() {
        for spans in [[span(0, "https://example.test", cellWidth: 18)], [span(0, "https://"), span(9, "example.test")], [span(0, "https://example.test/" + String(repeating: "a", count: 80))]] {
            XCTAssertNil(TerminalLinks.url(in: [spans, [], []], line: 0, column: 5, columns: 80))
        }
    }
}

final class TerminalHitTests: XCTestCase {
    /// 10 pt cells, 20 pt lines, 12 pt padding above the first line, 3 history lines, 80 x 24 screen.
    private let geometry = TerminalHit(cellWidth: 10, lineHeight: 20, offset: .zero, padding: 12, historyLines: 3, columns: 80, rows: 24)

    func testAPointMapsToTheCellUnderItCountingScrollbackLines() {
        XCTAssertEqual(geometry.cell(at: CGPoint(x: 25, y: 12 + 20 * 4 + 1)), TerminalHit.Cell(column: 2, line: 4))
        XCTAssertEqual(geometry.cell(at: CGPoint(x: 25, y: 12 + 20 * 4 + 1))?.screenRow(geometry), 1)
    }

    func testScrollbackAndPointsOutsideTheGridHaveNoScreenRow() {
        XCTAssertNil(geometry.cell(at: CGPoint(x: 25, y: 13))?.screenRow(geometry), "line 0 is scrollback")
        XCTAssertNil(geometry.cell(at: CGPoint(x: 805, y: 200)), "column 80 is past the grid")
        XCTAssertNil(geometry.cell(at: CGPoint(x: 5, y: 5)), "above the first line")
    }
}

/// grid.mjs gives a grapheme the bundled symbol faces unless it asks for emoji presentation.
final class SymbolFontTests: XCTestCase {
    func testTextPresentationSymbolsUseTheBundledFacesAndEmojiPresentationUsesTheSystem() {
        for text in ["⏺", "⏺\u{FE0E}", "✻", "✽", "✶", "✳", "∗", "·", "●", "◐", "\u{E0B0}", "\u{F0001}", "日"] {
            XCTAssertTrue(SymbolFonts.usesBundledFaces(Character(text)), text)
        }
        for text in ["⏺\u{FE0F}", "😀", "👍🏽"] { XCTAssertFalse(SymbolFonts.usesBundledFaces(Character(text)), text) }
    }

    func testEveryBundledFaceLoads() throws {
        _ = SymbolFonts.registered
        for name in SymbolFonts.faceNames { XCTAssertNotNil(UIFont(name: name, size: 12), name) }
    }
}
