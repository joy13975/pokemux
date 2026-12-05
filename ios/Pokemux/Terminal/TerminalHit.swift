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
/// preceding word, trailing punctuation and unbalanced closing brackets dropped. A row that fills the last column continues onto the
/// next row (after its indent), so a link the terminal wrapped is read whole; one that fills the last row ends unproven and never opens.
enum TerminalLinks {
    private static let pattern = try! NSRegularExpression(pattern: #"https?://[^\s<>"'`\\]+"#, options: [.caseInsensitive])
    private static let glued = try! NSRegularExpression(pattern: #"^[\p{L}\p{N}_:/\\@.-]$"#)

    private struct Cell { let index: Int, start: Int, end: Int, blank: Bool, invisible: Bool }
    private struct Row {
        let text: String, cells: [Cell]
        var content: ArraySlice<Cell> { cells.drop(while: \.blank) }
        func reaches(_ columns: Int) -> Bool { cells.last(where: { !$0.blank })?.end == columns }
    }

    /// The spans of one row as text with every invisible character blanked, or nil when the spans disagree with their cell widths.
    private static func row(_ spans: [Span]) -> Row? {
        var text = "", at = 0
        var cells = [Cell]()
        for span in spans {
            if span.column < at { return nil }
            text += String(repeating: " ", count: span.column - at); at = span.column
            let start = at
            for character in span.text {
                let size = CellWidth.of(character), invisible = span.style.invisible
                cells.append(Cell(index: text.utf16.count, start: at, end: at + size, blank: invisible || character.isWhitespace, invisible: invisible))
                text += invisible ? String(repeating: " ", count: character.utf16.count) : String(character)
                at += size
            }
            if at - start != span.cellWidth { return nil }
        }
        return Row(text: text, cells: cells)
    }

    static func url(in lines: [[Span]], line: Int, column: Int, columns: Int) -> URL? {
        guard lines.indices.contains(line), let tapped = row(lines[line]) else { return nil }
        var rows = [tapped], first = line
        while first > 0, let above = row(lines[first - 1]), above.reaches(columns), !rows[0].content.isEmpty { rows.insert(above, at: 0); first -= 1 }
        while lines.indices.contains(first + rows.count), let below = row(lines[first + rows.count]), rows[rows.count - 1].reaches(columns), !below.content.isEmpty { rows.append(below) }

        var text = "", hit = -1
        var cells = [Cell]()
        for (offset, row) in rows.enumerated() {
            let kept = offset == 0 ? row.cells[...] : row.content
            guard let head = kept.first else { continue }
            let shift = text.utf16.count - head.index
            for cell in kept {
                cells.append(Cell(index: cell.index + shift, start: cell.start, end: cell.end, blank: cell.blank, invisible: cell.invisible))
                if first + offset == line, column >= cell.start, column < cell.end, !cell.invisible { hit = cell.index + shift }
            }
            text += (row.text as NSString).substring(from: head.index)
        }
        let string = text as NSString, lastRow = first + rows.count - 1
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
            if range.upperBound == string.length, last.end == columns, !lines.indices.contains(lastRow + 1) { continue }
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
        // A footer too tall to show under the cursor is not required to be in view: only the cursor row is. Otherwise the 8 below the top
        // that scrolling up leaves would fail the footer check, and the next repaint would slide the row to the top edge.
        let footerFits = bottom - viewHeight + margin <= cursorTop
        let target: CGFloat
        if cursorTop < current { target = cursorTop - margin }
        else if (footerFits ? bottom : cursorBottom) > current + viewHeight { target = min(bottom - viewHeight + margin, cursorTop) }
        else { return nil }
        return min(max(0, target), max(0, contentHeight - viewHeight))
    }
}
