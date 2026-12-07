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

    func testAURLEndingInTheLastColumnEndsThereOnlyWhenTheNextRowHasNothingToContinueItOrBeginsAFreshToken() {
        let value = "https://example.test/path"
        for (next, expected) in [("", value), ("   ", value), ("<next", value), ("\"quoted\"", value)] as [(String, String?)] {
            let lines = [[span(0, value)], next.isEmpty ? [] : [span(0, next)], []]
            XCTAssertEqual(TerminalLinks.url(in: lines, line: 0, column: 6, columns: value.count)?.absoluteString, expected, next)
        }
        XCTAssertNil(TerminalLinks.url(in: [[span(0, value)]], line: 0, column: 6, columns: value.count), "the last row cannot prove where the link ends")
        let query = [[span(0, value + "?")], [span(0, "continuation=value")], []]
        XCTAssertEqual(TerminalLinks.url(in: query, line: 0, column: 6, columns: value.count + 1)?.absoluteString, value + "?continuation=value")
    }

    func testALinkTheTerminalWrappedOpensWhole() {
        let value = "https://artiport.example/a/abcdef0123456789/report.html?token=xyz"
        let columns = 26
        for indent in ["", "  "] {
            let size = columns - indent.count
            let rows = stride(from: 0, to: value.count, by: size).map { String(value.dropFirst($0).prefix(size)) }
            let lines = rows.map { [span(0, indent + $0)] } + [[], []]
            for (row, text) in rows.enumerated() {
                for column in [0, text.count / 2, text.count - 1] {
                    XCTAssertEqual(TerminalLinks.url(in: lines, line: row, column: indent.count + column, columns: columns)?.absoluteString, value, "row \(row) column \(column) indent '\(indent)'")
                }
            }
        }
    }

    /// terminal.md TERM-98a: the text under a tap that looks like a file path, for the server to confirm.
    private func path(_ text: String, column: Int, columns: Int = 200) -> String? {
        TerminalLinks.path(in: [[span(0, text)], []], line: 0, column: column, columns: columns)
    }

    func testPathsOfEveryShapeAreCandidatesAndTheirPunctuationIsNot() {
        let text = "wrote manuals/ao-app/images/source-mode.png, then /tmp/a b.txt and ~/notes.md; see (src/App.swift:12:5). Done."
        XCTAssertEqual(path(text, column: 10), "manuals/ao-app/images/source-mode.png")
        XCTAssertEqual(path(text, column: 6), "manuals/ao-app/images/source-mode.png", "the first cell counts")
        XCTAssertNil(path(text, column: 43), "the comma after the path is not part of it")
        XCTAssertEqual(path(text, column: 52), "/tmp/a")
        XCTAssertEqual(path(text, column: 75), "~/notes.md")
        XCTAssertEqual(path(text, column: 90), "src/App.swift", "a trailing closing bracket, full stop and :line:column are not the file")
        XCTAssertEqual(path("open README.md now", column: 7), "README.md", "an extension alone is enough")
        XCTAssertEqual(path("ao-app/ao-マニュアル.pdf rebuilt", column: 12), "ao-app/ao-マニュアル.pdf", "wide characters keep their cells")
    }

    func testTextThatIsNotAPathIsNoCandidate() {
        for text in ["plain words only", "version 1.2.3 and v2.0", "Dec 7 6:39pm", "-rf/x", "https://example.test/a/b.png", "see --verbose", "...", "3/4 done"] {
            for column in 0..<text.count { XCTAssertNil(path(text, column: column), "\(text) column \(column)") }
        }
        XCTAssertNil(path("a/b c", column: 3), "the space between words is no path")
    }

    func testAPathTheTerminalWrappedIsReadWhole() {
        let value = "manuals/ao-app/images/source-mode.png"
        let columns = 20
        let rows = stride(from: 0, to: value.count, by: columns).map { String(value.dropFirst($0).prefix(columns)) }
        let lines = rows.map { [span(0, $0)] } + [[], []]
        for (row, text) in rows.enumerated() {
            XCTAssertEqual(TerminalLinks.path(in: lines, line: row, column: text.count / 2, columns: columns), value, "row \(row)")
        }
        XCTAssertNil(TerminalLinks.path(in: [[span(0, value.prefix(columns).description)]], line: 0, column: 3, columns: columns), "the last row cannot prove where a path ends")
    }

    func testAWrappedLinkWithTextAroundItOpensOnlyTheLink() {
        let lines = [[span(0, "see https://example.test/ab")], [span(0, "  cdef. Then more text")], []]
        XCTAssertEqual(TerminalLinks.url(in: lines, line: 1, column: 5, columns: 27)?.absoluteString, "https://example.test/abcdef")
        XCTAssertNil(TerminalLinks.url(in: lines, line: 1, column: 9, columns: 27))
        XCTAssertNil(TerminalLinks.url(in: lines, line: 0, column: 1, columns: 27))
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

/// terminal.md TERM-79 and TERM-80: following the cursor scrolls only when its row (or the footer under it) is out of view.
final class CursorRevealTests: XCTestCase {
    func testAVisibleCursorRowLeavesTheScrollPositionAlone() {
        XCTAssertNil(CursorReveal.offset(current: 100, viewHeight: 400, contentHeight: 2000, cursorTop: 200, cursorBottom: 218, footerBottom: 260))
    }

    func testACursorRowAboveTheViewEndsUpEightBelowTheTop() {
        XCTAssertEqual(CursorReveal.offset(current: 500, viewHeight: 400, contentHeight: 2000, cursorTop: 300, cursorBottom: 318, footerBottom: 318), 292)
    }

    func testAFooterBelowTheViewEndsUpEightAboveTheBottomWithoutPushingTheCursorOffTheTop() {
        XCTAssertEqual(CursorReveal.offset(current: 0, viewHeight: 400, contentHeight: 2000, cursorTop: 600, cursorBottom: 618, footerBottom: 700), 308)
        XCTAssertEqual(CursorReveal.offset(current: 0, viewHeight: 400, contentHeight: 2000, cursorTop: 600, cursorBottom: 618, footerBottom: 1200), 600)
    }

    /// With the Scratchpad open the pane is about 3.5 rows high and Claude's prompt, rule, status and mode lines are 4 rows: the footer cannot
    /// fit. Every reveal must end where the next one leaves it alone, or each repaint moves the screen half a row (the phone's two frames).
    func testAFooterTallerThanTheViewSettlesAfterOneReveal() {
        let row: CGFloat = 16, view: CGFloat = 56
        for cursorRow in [10, 20, 33] {
            let top = CGFloat(cursorRow) * row + 8, bottom = top + row, footer = top + 4 * row
            for start in stride(from: top - 3 * view, through: top + 3 * view, by: 4) {
                var offset = max(0, start)
                if let moved = CursorReveal.offset(current: offset, viewHeight: view, contentHeight: 4000, cursorTop: top, cursorBottom: bottom, footerBottom: footer) { offset = moved }
                let again = CursorReveal.offset(current: offset, viewHeight: view, contentHeight: 4000, cursorTop: top, cursorBottom: bottom, footerBottom: footer) ?? offset
                XCTAssertEqual(again, offset, "cursor row \(cursorRow), started at \(start): settled at \(offset) but a second reveal moved it to \(again)")
            }
        }
    }

    func testTheOffsetStaysInsideTheContent() {
        XCTAssertEqual(CursorReveal.offset(current: 0, viewHeight: 400, contentHeight: 1000, cursorTop: 980, cursorBottom: 998, footerBottom: 998), 600)
    }
}

/// A repaint must not move a terminal being read (terminal.md TERM-78, TERM-82, TERM-85); input turns following on.
@MainActor
final class ScrollPositionTests: XCTestCase {
    private func container() throws -> (TerminalContainerView, TerminalSession) {
        let session = TerminalSession(client: PokemuxClient(origin: URL(string: "http://localhost:1")!), sizing: PhoneSizing(), workspace: "w", surface: "s", onTree: { _ in }, onSignedOut: {})
        let json = """
        {"format":"cmux.render-grid.v1","render_epoch":"E","render_revision":1,"full":true,"rows":3,"columns":10,"active_screen":"primary",
         "cursor":{"row":1,"column":0,"visible":true,"style":"block"},"row_spans":[],"scrollback_rows":100,"scrollback_spans":[]}
        """
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        try session.grid.apply(decoder.decode(RenderFrame.self, from: Data(json.utf8)))
        let view = TerminalContainerView(frame: CGRect(x: 0, y: 0, width: 300, height: 400))
        view.session = session
        let window = UIWindow(frame: view.frame)
        window.addSubview(view)
        view.layoutIfNeeded()
        view.render()
        return (view, session)
    }

    /// A drag that starts at the bottom moves the view a few points at a time, and a streaming line repaints in between.
    func testARepaintLeavesAViewTheUserHasNudgedAwayFromTheBottomWhereItIs() throws {
        let (view, _) = try container()
        let bottom = view.scrollView.contentSize.height - view.bounds.height
        view.scrollView.contentOffset.y = bottom - 20
        view.render()
        XCTAssertEqual(view.scrollView.contentOffset.y, bottom - 20, accuracy: 0.5, "snapped back toward the bottom")
        view.scrollView.contentOffset.y = 500
        view.render()
        XCTAssertEqual(view.scrollView.contentOffset.y, 500)
    }

    func testFollowingTheCursorRevealsItsRowOnTheNextRepaint() throws {
        let (view, session) = try container()
        view.scrollView.contentOffset.y = 500
        session.followsCursor = true
        view.render()
        XCTAssertGreaterThan(view.scrollView.contentOffset.y, 1000, "the cursor row is near the bottom of 103 lines")
    }

    /// The phone's two frames: the pane above the Scratchpad shows 3.5 rows, Claude's prompt, rule, status and mode lines are 4. However the
    /// view got where it is (pinned to the bottom, nudged, or following), it comes to rest within three repaints and further repaints of the same screen leave it still.
    func testRepaintsOfAFooterTallerThanThePaneNeverMoveIt() throws {
        let session = TerminalSession(client: PokemuxClient(origin: URL(string: "http://localhost:1")!), sizing: PhoneSizing(), workspace: "w", surface: "s", onTree: { _ in }, onSignedOut: {})
        let json = """
        {"format":"cmux.render-grid.v1","render_epoch":"E","render_revision":1,"full":true,"rows":30,"columns":20,"active_screen":"primary",
         "cursor":{"row":26,"column":2,"visible":true,"style":"block"},
         "row_spans":[{"row":26,"column":0,"text":"> prompt","cell_width":8},{"row":27,"column":0,"text":"--------","cell_width":8},
                      {"row":28,"column":0,"text":"status line","cell_width":11},{"row":29,"column":0,"text":"bypass on","cell_width":9}],
         "scrollback_rows":100,"scrollback_spans":[]}
        """
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        try session.grid.apply(decoder.decode(RenderFrame.self, from: Data(json.utf8)))
        let view = TerminalContainerView(frame: CGRect(x: 0, y: 0, width: 300, height: 56))
        view.session = session
        let window = UIWindow(frame: view.frame)
        window.addSubview(view)
        view.layoutIfNeeded()
        session.followsCursor = true
        let maxOffset = view.scrollView.contentSize.height - view.bounds.height
        for start in [0, 700, maxOffset - 40, maxOffset - 16, maxOffset] {
            view.scrollView.contentOffset.y = start
            for _ in 0..<3 { view.render() }
            let settled = view.scrollView.contentOffset.y
            for repaint in 1...6 {
                view.render()
                XCTAssertEqual(view.scrollView.contentOffset.y, settled, "started at \(start): repaint \(repaint) moved the view from \(settled) to \(view.scrollView.contentOffset.y)")
            }
        }
    }

    func testInputIsDroppedAndReportedUndeliveredWhileThereIsNoConnection() async throws {
        let (_, session) = try container()
        let delivered = await session.deliver([.text("x"), .key("Enter")])
        XCTAssertFalse(delivered)
        XCTAssertFalse(session.followsCursor, "dropped input does not move the view")
    }
}

/// terminal.md TERM-135: a frame of another size waits for the fit, and is painted as soon as the fit says that size.
@MainActor
final class FitHoldTests: XCTestCase {
    private func frame(columns: Int, revision: Int) -> SSEEvent {
        SSEEvent(name: "terminal.render_grid", data: """
        {"format":"cmux.render-grid.v1","render_epoch":"E","render_revision":\(revision),"full":true,"rows":3,"columns":\(columns),
         "active_screen":"primary","row_spans":[],"scrollback_rows":0,"scrollback_spans":[]}
        """)
    }

    func testAHeldFrameIsPaintedWhenTheFitCatchesUpWithoutWaitingForAnotherFrame() throws {
        let session = TerminalSession(client: PokemuxClient(origin: URL(string: "http://localhost:1")!), sizing: PhoneSizing(), workspace: "w", surface: "s", onTree: { _ in }, onSignedOut: {})
        session.adopt(fit: StreamFit(columns: 10, rows: 3))
        try session.handle(frame(columns: 10, revision: 1))
        XCTAssertEqual(session.grid.columns, 10)
        // The terminal is resized (keyboard, Scratchpad): its frames no longer match the fit, so the last matching frame stays.
        try session.handle(frame(columns: 12, revision: 2))
        XCTAssertEqual(session.grid.columns, 10, "held while the fit says 10")
        // The fit then says 12: nothing else arrives on an idle terminal, so it must paint now.
        session.adopt(fit: StreamFit(columns: 12, rows: 3))
        XCTAssertEqual(session.grid.columns, 12, "painted as soon as the fit matches")
    }
}
