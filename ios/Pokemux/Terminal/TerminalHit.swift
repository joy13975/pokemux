import CoreGraphics
import Foundation

/// Maps a point on the terminal to a cell, as the web client's `cellAt` does. Lines count the drawn lines: scrollback, then the screen.
struct TerminalHit {
    struct Cell: Equatable {
        let column: Int, line: Int

        /// The row on the live screen, or nil for a scrollback line (a mouse click cannot reach those).
        func screenRow(_ hit: TerminalHit) -> Int? { line >= hit.historyLines ? line - hit.historyLines : nil }
    }

    let cellWidth: CGFloat, lineHeight: CGFloat, offset: CGPoint, padding: CGFloat
    let historyLines: Int, columns: Int, rows: Int

    func cell(at point: CGPoint) -> Cell? {
        let column = Int(floor((point.x + offset.x) / cellWidth)), line = Int(floor((point.y + offset.y - padding) / lineHeight))
        guard (0..<columns).contains(column), (0..<(historyLines + rows)).contains(line) else { return nil }
        return Cell(column: column, line: line)
    }
}

/// Finds the web address under a cell, with the web client's rules (`urlAt` in grid.mjs): http and https only, not glued to a
/// preceding word, trailing punctuation and unbalanced closing brackets dropped, and a link that reaches the last column only when the
/// next line proves where it ends.
enum TerminalLinks {
    private static let pattern = try! NSRegularExpression(pattern: #"https?://[^\s<>"'`\\]+"#, options: [.caseInsensitive])
    private static let glued = try! NSRegularExpression(pattern: #"^[\p{L}\p{N}_:/\\@.-]$"#)
    private static let boundary = try! NSRegularExpression(pattern: #"^[\s<>"'`]"#)

    static func url(in lines: [[Span]], line: Int, column: Int, columns: Int) -> URL? {
        guard lines.indices.contains(line) else { return nil }
        var text = "", at = 0, hit = -1
        var cells = [(index: Int, end: Int)]()
        for span in lines[line] {
            if span.column < at { return nil }
            text += String(repeating: " ", count: span.column - at); at = span.column
            let start = at
            for character in span.text {
                let size = CellWidth.of(character), index = text.utf16.count
                if column >= at, column < at + size, !span.style.invisible { hit = index }
                cells.append((index, at + size))
                text += span.style.invisible ? String(repeating: " ", count: character.utf16.count) : String(character)
                at += size
            }
            if at - start != span.cellWidth { return nil }
        }
        let string = text as NSString
        for match in pattern.matches(in: text, range: NSRange(location: 0, length: string.length)) {
            let range = match.range
            if range.location > 0, matches(glued, string.substring(with: NSRange(location: range.location - 1, length: 1))) { continue }
            if range.upperBound < string.length, string.substring(with: NSRange(location: range.upperBound, length: 1)) == "\\" { continue }
            var value = string.substring(with: range)
            while let last = value.last, ".,;:!?".contains(last) { value.removeLast() }
            for (open, close) in [("(", ")"), ("[", "]"), ("{", "}")] as [(Character, Character)] {
                while value.last == close, value.filter({ $0 == close }).count > value.filter({ $0 == open }).count { value.removeLast() }
            }
            guard hit >= range.location, hit < range.location + value.utf16.count,
                  let last = cells.last(where: { $0.index < range.upperBound }), last.end <= columns else { continue }
            if last.end == columns {
                guard lines.indices.contains(line + 1) else { continue }
                if let first = lines[line + 1].first(where: { $0.column == 0 }), !matches(boundary, first.text) { continue }
            }
            if let url = URL(string: value), ["http", "https"].contains(url.scheme?.lowercased()), url.host?.isEmpty == false { return url }
        }
        return nil
    }

    private static func matches(_ expression: NSRegularExpression, _ text: String) -> Bool {
        expression.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }
}

/// Where following the cursor scrolls (terminal.md TERM-79, TERM-80): nil while the cursor row and the footer under it are in view.
enum CursorReveal {
    static let margin: CGFloat = 8

    static func offset(current: CGFloat, viewHeight: CGFloat, contentHeight: CGFloat, cursorTop: CGFloat, cursorBottom: CGFloat, footerBottom: CGFloat) -> CGFloat? {
        let bottom = max(cursorBottom, footerBottom)
        let target: CGFloat
        if cursorTop < current { target = cursorTop - margin }
        else if bottom > current + viewHeight { target = min(bottom - viewHeight + margin, cursorTop) }
        else { return nil }
        return min(max(0, target), max(0, contentHeight - viewHeight))
    }
}
