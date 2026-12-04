import XCTest
@testable import Pokemux

final class SSETests: XCTestCase {
    private func events(_ text: String) -> [SSEEvent] {
        var splitter = SSELineSplitter(), parser = SSEParser(), result = [SSEEvent]()
        for byte in Array(text.utf8) {
            if let line = splitter.feed(byte), let event = parser.feed(line: line) { result.append(event) }
        }
        return result
    }

    func testNamedEventsKeepBlankLineDispatch() {
        XCTAssertEqual(events("event: phone.fit\ndata: {\"a\":1}\n\nevent: terminal.render_grid\ndata: x\n\n"),
                       [SSEEvent(name: "phone.fit", data: "{\"a\":1}"), SSEEvent(name: "terminal.render_grid", data: "x")])
    }

    func testKeepaliveCommentsAndCRLFAreIgnored() {
        XCTAssertEqual(events(": keepalive\n\r\nevent: a\r\ndata: 1\r\n\r\n"), [SSEEvent(name: "a", data: "1")])
    }

    func testEventNameResetsAfterDispatchAndDataLinesJoin() {
        XCTAssertEqual(events("event: a\ndata: 1\ndata: 2\n\ndata: 3\n\n"),
                       [SSEEvent(name: "a", data: "1\n2"), SSEEvent(name: "message", data: "3")])
    }
}

final class CellWidthTests: XCTestCase {
    func testWidthsMatchTheWebClient() {
        XCTAssertEqual(CellWidth.of("a"), 1)
        XCTAssertEqual(CellWidth.of("日"), 2)
        XCTAssertEqual(CellWidth.of("😀"), 2)
        XCTAssertEqual(CellWidth.of("\u{0301}"), 0)
        XCTAssertEqual(CellWidth.of("日本語a"), 7)
    }
}

final class GridModelTests: XCTestCase {
    private let decoder: JSONDecoder = { let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase; return d }()

    private func frame(_ json: String) throws -> RenderFrame { try decoder.decode(RenderFrame.self, from: Data(json.utf8)) }

    private func full(revision: Int, spans: String, extra: String = "") -> String {
        """
        {"format":"cmux.render-grid.v1","render_epoch":"E","render_revision":\(revision),"full":true,"rows":3,"columns":10,
         "active_screen":"primary","anchor":"screen","cursor":{"row":1,"column":2,"visible":true,"style":"block"},
         "styles":[{"id":1,"foreground":"#ff0000","bold":true,"inverse":false}],
         "row_spans":\(spans),"terminal_background":"#1E1E1E"\(extra)}
        """
    }

    func testFullFrameBucketsSpansByRowAndResolvesStyles() throws {
        let grid = GridModel()
        XCTAssertTrue(try grid.apply(frame(full(revision: 1, spans: #"[{"row":1,"column":4,"text":"b","style_id":1,"cell_width":1},{"row":1,"column":0,"text":"a","cell_width":1}]"#))))
        XCTAssertEqual(grid.screen[1].map(\.text), ["a", "b"], "Spans sort by column")
        XCTAssertEqual(grid.screen[1][1].style.foreground, RGB(hex: "#ff0000"))
        XCTAssertTrue(grid.screen[1][1].style.bold)
        XCTAssertEqual(grid.cursor?.column, 2)
        XCTAssertEqual(grid.background, RGB(hex: "#11151c"), "the frame's terminal_background is ignored: the terminal is --paper")
        XCTAssertEqual(grid.foreground, RGB(hex: "#e0e6ef"), "and default text is --ink")
    }

    func testAColorIsExactlyHashAndSixHexDigits() {
        XCTAssertNotNil(RGB(hex: "#80AAff"))
        XCTAssertNil(RGB(hex: "#+fffff"), "a sign is not a hex digit")
        XCTAssertNil(RGB(hex: "#12345g"))
        XCTAssertNil(RGB(hex: "#fff"))
        XCTAssertNil(RGB(hex: "123456"))
    }

    func testColumnFormatDecodesToTheSameSpans() throws {
        let compact = #"{"row":[1,1],"column":[0,4],"text":["a","b"],"style_id":[0,1],"cell_width":[1,1]}"#
        let grid = GridModel()
        try grid.apply(frame(full(revision: 1, spans: compact)))
        XCTAssertEqual(grid.screen[1].map(\.text), ["a", "b"])
        XCTAssertEqual(grid.screen[1][1].style.foreground, RGB(hex: "#ff0000"))
    }

    func testMismatchedColumnLengthsFailLoudly() {
        XCTAssertThrowsError(try frame(full(revision: 1, spans: #"{"row":[1,1],"column":[0],"text":["a","b"]}"#)))
    }

    func testStaleRevisionIsIgnored() throws {
        let grid = GridModel()
        try grid.apply(frame(full(revision: 5, spans: #"[{"row":0,"column":0,"text":"new","cell_width":3}]"#)))
        XCTAssertFalse(try grid.apply(frame(full(revision: 4, spans: #"[{"row":0,"column":0,"text":"old","cell_width":3}]"#))))
        XCTAssertEqual(grid.screen[0].first?.text, "new")
    }

    func testMissingCellWidthIsComputedFromText() throws {
        let grid = GridModel()
        try grid.apply(frame(full(revision: 1, spans: #"[{"row":0,"column":0,"text":"日本a"}]"#)))
        XCTAssertEqual(grid.screen[0].first?.cellWidth, 5)
    }

    func testDeltaScrollsRowsIntoHistoryAndReplacesChangedRows() throws {
        let grid = GridModel()
        try grid.apply(frame(full(revision: 1, spans: #"[{"row":0,"column":0,"text":"one","cell_width":3},{"row":1,"column":0,"text":"two","cell_width":3}]"#, extra: #","history_rows":0"#)))
        let delta = """
        {"format":"cmux.render-grid.v1","render_epoch":"E","render_revision":2,"full":false,"delta_base_render_revision":1,
         "rows":3,"columns":10,"scrolled_rows":1,"cleared_rows":[2],"row_spans":[{"row":2,"column":0,"text":"three","cell_width":5}]}
        """
        try grid.apply(frame(delta))
        XCTAssertEqual(grid.history.map { $0.first?.text }, ["one"])
        XCTAssertEqual(grid.screen[0].first?.text, "two")
        XCTAssertEqual(grid.screen[2].first?.text, "three")
    }

    func testDeltaAgainstTheWrongBaseThrows() throws {
        let grid = GridModel()
        try grid.apply(frame(full(revision: 1, spans: "[]")))
        let delta = #"{"format":"cmux.render-grid.v1","render_epoch":"E","render_revision":3,"full":false,"delta_base_render_revision":2,"rows":3,"columns":10,"row_spans":[]}"#
        XCTAssertThrowsError(try grid.apply(frame(delta)))
    }

    func testMouseReportingNeedsANonAnsiMouseMode() throws {
        let grid = GridModel()
        try grid.apply(frame(full(revision: 1, spans: "[]", extra: #","modes":[{"code":1000,"ansi":false,"on":true}]"#)))
        XCTAssertTrue(grid.mouseReporting)
        try grid.apply(frame(full(revision: 2, spans: "[]", extra: #","modes":[{"code":1000,"ansi":true,"on":true}]"#)))
        XCTAssertFalse(grid.mouseReporting)
    }

    func testWheelModeNeedsTheAlternateScreenAndAMouseOrAlternateScrollMode() throws {
        let grid = GridModel()
        try grid.apply(frame(full(revision: 1, spans: "[]", extra: #","modes":[{"code":1007,"ansi":false,"on":true}]"#)))
        XCTAssertFalse(grid.wheelMode, "primary screen scrolls its own history")
        let alternate = full(revision: 2, spans: "[]", extra: #","modes":[{"code":1007,"ansi":false,"on":true}]"#).replacingOccurrences(of: "\"primary\"", with: "\"alternate\"")
        try grid.apply(frame(alternate))
        XCTAssertTrue(grid.wheelMode)
    }
}
