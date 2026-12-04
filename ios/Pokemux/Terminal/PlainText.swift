import Foundation

/// The painted rows as text: gaps as spaces, concealed text as spaces, one line per row (terminal.md TERM-103, TERM-117).
enum PlainText {
    static func rows(_ lines: [[Span]]) -> [String] {
        lines.map { spans in
            var text = "", column = 0
            for span in spans.sorted(by: { $0.column < $1.column }) {
                text += String(repeating: " ", count: max(0, span.column - column))
                text += span.style.invisible ? String(repeating: " ", count: span.cellWidth) : span.text
                column = span.column + span.cellWidth
            }
            return text
        }
    }

    static func string(_ lines: [[Span]]) -> String { rows(lines).joined(separator: "\n") }
}
