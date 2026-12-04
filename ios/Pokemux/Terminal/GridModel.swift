import Foundation

struct RGB: Equatable {
    var red: UInt8, green: UInt8, blue: UInt8

    /// Accepts only `#rrggbb`, as the web client does; anything else means "default color".
    init?(hex: String?) {
        guard let hex, hex.count == 7, hex.hasPrefix("#"), let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        red = UInt8(value >> 16 & 0xFF); green = UInt8(value >> 8 & 0xFF); blue = UInt8(value & 0xFF)
    }
}

struct CellStyle: Equatable {
    var foreground: RGB?
    var background: RGB?
    var bold = false, italic = false, underline = false, faint = false
    var invisible = false, strikethrough = false, inverse = false
}

struct Span: Equatable {
    var row: Int
    var column: Int
    var text: String
    var cellWidth: Int
    var style: CellStyle
}

struct Cursor: Decodable, Equatable {
    var row: Int
    var column: Int
    var visible: Bool
    var style: String?
}

struct TerminalMode: Decodable, Equatable {
    var code: Int
    var ansi: Bool
    var on: Bool
}

private struct StyleRecord: Decodable {
    var id: Int
    var foreground: String?
    var background: String?
    var bold: Bool?, italic: Bool?, underline: Bool?, faint: Bool?, invisible: Bool?, strikethrough: Bool?, inverse: Bool?
}

struct SpanRecord: Decodable {
    var row: Int
    var column: Int
    var text: String
    var styleId: Int?
    var cellWidth: Int?
}

/// `row_spans` arrives either as an array of records or, with `grid=columns-v1`, as parallel arrays per field.
struct SpanList: Decodable {
    var records: [SpanRecord]

    private struct Columns: Decodable {
        var row: [Int], column: [Int], text: [String]
        var styleId: [Int]?, cellWidth: [Int]?
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let array = try? container.decode([SpanRecord].self) { records = array; return }
        let columns = try container.decode(Columns.self)
        let count = columns.row.count
        guard columns.column.count == count, columns.text.count == count,
              columns.styleId.map({ $0.count == count }) ?? true, columns.cellWidth.map({ $0.count == count }) ?? true
        else { throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid terminal span columns") }
        records = (0..<count).map { SpanRecord(row: columns.row[$0], column: columns.column[$0], text: columns.text[$0], styleId: columns.styleId?[$0], cellWidth: columns.cellWidth?[$0]) }
    }
}

/// A `cmux.render-grid.v1` frame. Field meanings follow grid.mjs `apply()`.
struct RenderFrame: Decodable {
    var format: String
    var renderEpoch: String
    var renderRevision: Int
    var full: Bool
    var rows: Int
    var columns: Int
    var anchor: String?
    var activeScreen: String?
    var cursor: Cursor?
    var modes: [TerminalMode]?
    fileprivate var styles: [StyleRecord]?
    var rowSpans: SpanList
    var scrollbackSpans: SpanList?
    var scrollbackRows: Int?
    var historyRows: Int?
    var scrolledRows: Int?
    var clearedRows: [Int]?
    var deltaBaseRenderRevision: Int?
    var terminalBackground: String?
    var terminalForeground: String?
}

enum GridError: LocalizedError {
    case invalid, lostContinuity, geometryChanged, missingScrollback
    var errorDescription: String? {
        switch self {
        case .invalid: "Invalid cmux render grid"
        case .lostContinuity: "cmux stream lost continuity; reconnect for a full replay"
        case .geometryChanged: "cmux changed geometry without a full frame"
        case .missingScrollback: "Missing streamed scrollback rows"
        }
    }
}

/// The terminal as the app draws it: spans bucketed per row, plus scrollback, cursor and modes.
final class GridModel {
    private(set) var rows = 0, columns = 0
    private(set) var screen = [[Span]]()
    private(set) var history = [[Span]]()
    private(set) var cursor: Cursor?
    private(set) var modes = [TerminalMode]()
    private(set) var activeScreen = "primary"
    private(set) var foreground = RGB(hex: "#e0e6ef")!
    private(set) var background = RGB(hex: "#11151c")!
    private var epoch: String?
    private var revision = -1

    /// A full-screen application that takes the wheel (mouse modes 9, 1000, 1002, 1003 or alternate-scroll 1007): swipes become wheel lines, not scrollback.
    var wheelMode: Bool { activeScreen == "alternate" && modes.contains { !$0.ansi && $0.on && [9, 1000, 1002, 1003, 1007].contains($0.code) } }

    /// True when the application inside the terminal asked for mouse reporting (DEC 9, 1000, 1002, 1003).
    var mouseReporting: Bool { modes.contains { !$0.ansi && $0.on && [9, 1000, 1002, 1003].contains($0.code) } }

    /// The screen rows (no scrollback) as lowercase text, each padded to the column count with spaces, joined by newlines (TERM-27).
    var plainScreenText: String {
        screen.map { spans in
            var cells = Array(repeating: " ", count: columns)
            for span in spans where span.column < columns { cells[span.column] = span.style.invisible ? " " : span.text }
            return cells.joined()
        }.joined(separator: "\n").lowercased()
    }

    /// What is painted: a copy the live grid can move on from, so a frame that is not painted (terminal.md TERM-135) leaves the screen as it was.
    func snapshot() -> GridModel {
        let copy = GridModel()
        copy.rows = rows; copy.columns = columns; copy.screen = screen; copy.history = history; copy.cursor = cursor
        copy.modes = modes; copy.activeScreen = activeScreen; copy.foreground = foreground; copy.background = background
        return copy
    }

    /// Applies a frame; returns false when it is stale and changes nothing.
    @discardableResult
    func apply(_ frame: RenderFrame) throws -> Bool {
        guard frame.format == "cmux.render-grid.v1", frame.rows >= 1, frame.columns >= 1 else { throw GridError.invalid }
        if frame.renderEpoch == epoch && frame.renderRevision <= revision { return false }
        if !frame.full && (frame.renderEpoch != epoch || frame.deltaBaseRenderRevision != revision) { throw GridError.lostContinuity }

        let styles = Dictionary(uniqueKeysWithValues: (frame.styles ?? []).map { ($0.id, Self.style($0)) })
        func ingest(_ record: SpanRecord) -> Span {
            Span(row: record.row, column: record.column, text: record.text,
                 cellWidth: record.cellWidth ?? CellWidth.of(record.text), style: record.styleId.flatMap { styles[$0] } ?? CellStyle())
        }
        func bucket(_ spans: [Span], _ count: Int) -> [[Span]] {
            var rows = Array(repeating: [Span](), count: count)
            for span in spans where span.row >= 0 && span.row < count { rows[span.row].append(span) }
            return rows
        }
        let spans = frame.rowSpans.records.map(ingest)
        let scrollback = (frame.scrollbackSpans?.records ?? []).map(ingest)
        func historyRows() -> [[Span]] { bucket(scrollback, frame.scrollbackRows ?? 0) }

        if frame.full {
            screen = Array(repeating: [], count: frame.rows)
            let keepsNoHistory = frame.anchor == "screen" && (frame.scrollbackRows ?? 0) == 0
            if frame.historyRows != nil || (frame.scrollbackRows ?? 0) > 0 || (!keepsNoHistory && frame.activeScreen != "alternate") {
                history = historyRows()
            }
        } else {
            guard frame.rows == rows, frame.columns == columns else { throw GridError.geometryChanged }
            let scrolled = frame.scrolledRows ?? 0
            if scrolled > screen.count {
                guard frame.scrollbackSpans != nil else { throw GridError.missingScrollback }
                if activeScreen != "alternate" { history += screen + historyRows() }
                screen = Array(repeating: [], count: frame.rows)
            } else {
                let old = Array(screen.prefix(scrolled))
                screen.removeFirst(scrolled)
                if activeScreen != "alternate" { history += old }
                screen += Array(repeating: [], count: scrolled)
            }
        }
        let changed = Set((frame.clearedRows ?? []) + spans.map(\.row))
        let screenRows = bucket(spans, frame.rows)
        for row in changed where row >= 0 && row < frame.rows { screen[row] = screenRows[row].sorted { $0.column < $1.column } }
        epoch = frame.renderEpoch; revision = frame.renderRevision
        rows = frame.rows; columns = frame.columns; cursor = frame.cursor
        activeScreen = frame.activeScreen ?? activeScreen
        if let modes = frame.modes { self.modes = modes }
        if let color = RGB(hex: frame.terminalForeground) { foreground = color }
        if let color = RGB(hex: frame.terminalBackground) { background = color }
        return true
    }

    private static func style(_ record: StyleRecord) -> CellStyle {
        CellStyle(foreground: RGB(hex: record.foreground), background: RGB(hex: record.background),
                  bold: record.bold ?? false, italic: record.italic ?? false, underline: record.underline ?? false, faint: record.faint ?? false,
                  invisible: record.invisible ?? false, strikethrough: record.strikethrough ?? false, inverse: record.inverse ?? false)
    }
}
