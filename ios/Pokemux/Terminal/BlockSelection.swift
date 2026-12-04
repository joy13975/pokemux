import CoreGraphics
import Foundation

/// The rectangular selection's maths (terminal.md TERM-113, TERM-117).
enum BlockSelection {
    /// The text of the rectangle between two cells, in either drag direction: for each line every grapheme whose cells overlap the columns,
    /// whole; gaps and the missing left edge as spaces; concealed text as spaces; zero-width graphemes skipped; trailing spaces dropped;
    /// blank lines kept.
    static func text(lines: [[Span]], from: TerminalHit.Cell, to: TerminalHit.Cell) -> String {
        let left = min(from.column, to.column), right = max(from.column, to.column)
        let top = min(from.line, to.line), bottom = max(from.line, to.line)
        return (top...bottom).map { line -> String in
            guard lines.indices.contains(line) else { return "" }
            var text = "", column = left
            for span in lines[line].sorted(by: { $0.column < $1.column }) {
                var at = span.column
                for grapheme in span.text {
                    let size = CellWidth.of(String(grapheme)), next = at + size
                    if next > left, at <= right, size > 0 {
                        text += String(repeating: " ", count: max(0, at - column))
                        text += span.style.invisible ? String(repeating: " ", count: min(next, right + 1) - max(at, left)) : String(grapheme)
                        column = next
                    }
                    at = next
                }
            }
            while text.last == " " { text.removeLast() }
            return text
        }.joined(separator: "\n")
    }

    /// 24 points, or a quarter of a small visible extent.
    static func rim(extent: CGFloat) -> CGFloat { min(24, extent / 4) }

    /// A drag point near the nearer edge is eased so the edge cell can be reached from inside the rim: unchanged from twice the rim in,
    /// else placed `rim × t² × (5 − 3t)` from the edge (TERM-113).
    static func eased(_ value: CGFloat, min lower: CGFloat, max upper: CGFloat, rim: CGFloat) -> CGFloat {
        let nearLower = value < (lower + upper) / 2
        let distance = nearLower ? value - lower : upper - value
        guard distance < rim * 2 else { return value }
        let t = max(0, (distance - rim) / rim), offset = rim * t * t * (5 - 3 * t)
        return nearLower ? lower + offset : upper - max(0.01, offset)
    }
}
