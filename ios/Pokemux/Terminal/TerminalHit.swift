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

    /// The row under a tap joined with the rows the terminal wrapped it with (TERM-91): their text, the cells it was made from, the index of the
    /// tapped cell in it, and the last row used.
    private struct Joined { let text: String, cells: [Cell], hit: Int, lastRow: Int }

    private static func joined(_ lines: [[Span]], line: Int, column: Int, columns: Int) -> Joined? {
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
        return Joined(text: text, cells: cells, hit: hit, lastRow: first + rows.count - 1)
    }

    /// Whether the candidate ends inside the painted columns and not ambiguously at the last one of the last row (TERM-91).
    private static func ends(_ joined: Joined, at end: Int, columns: Int, lines: [[Span]]) -> Bool {
        guard let last = joined.cells.last(where: { $0.index < end }), last.end <= columns else { return false }
        return !(end == (joined.text as NSString).length && last.end == columns && !lines.indices.contains(joined.lastRow + 1))
    }

    static func url(in lines: [[Span]], line: Int, column: Int, columns: Int) -> URL? {
        guard let joined = joined(lines, line: line, column: column, columns: columns) else { return nil }
        let text = joined.text, string = text as NSString
        for match in pattern.matches(in: text, range: NSRange(location: 0, length: string.length)) {
            let range = match.range
            if range.location > 0, matches(glued, string.substring(with: NSRange(location: range.location - 1, length: 1))) { continue }
            if range.upperBound < string.length, string.substring(with: NSRange(location: range.upperBound, length: 1)) == "\\" { continue }
            var value = string.substring(with: range)
            while let last = value.last, ".,;:!?".contains(last) { value.removeLast() }
            for (open, close) in brackets {
                while value.last == close, value.filter({ $0 == close }).count > value.filter({ $0 == open }).count { value.removeLast() }
            }
            guard joined.hit >= range.location, joined.hit < range.location + value.utf16.count, ends(joined, at: range.upperBound, columns: columns, lines: lines) else { continue }
            if let url = URL(string: value), ["http", "https"].contains(url.scheme?.lowercased()), url.host?.isEmpty == false { return url }
        }
        return nil
    }

    private static let brackets: [(Character, Character)] = [("(", ")"), ("[", "]"), ("{", "}")]
    private static let pathBreak = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "<>\"'`\\"))
    private static let location = try! NSRegularExpression(pattern: #":\d+(:\d+)?$"#)
    private static let extensionPattern = try! NSRegularExpression(pattern: #"\.[A-Za-z0-9]{1,8}$"#)

    /// The file path under a cell for the server to confirm (terminal.md TERM-98a): the run of characters around it without whitespace or
    /// quotes, less its closing punctuation, surrounding or unbalanced brackets and `:line:column`, when it has a slash or an extension.
    static func path(in lines: [[Span]], line: Int, column: Int, columns: Int) -> String? {
        guard let joined = joined(lines, line: line, column: column, columns: columns), joined.hit >= 0 else { return nil }
        let string = joined.text as NSString
        func breaks(_ index: Int) -> Bool { string.substring(with: NSRange(location: index, length: 1)).unicodeScalars.allSatisfy(pathBreak.contains) }
        guard joined.hit < string.length, !breaks(joined.hit) else { return nil }
        var start = joined.hit, end = joined.hit + 1
        while start > 0, !breaks(start - 1) { start -= 1 }
        while end < string.length, !breaks(end) { end += 1 }
        var value = string.substring(with: NSRange(location: start, length: end - start))

        func unbalanced(_ open: Character, _ close: Character) -> Bool { value.filter { $0 == open }.count > value.filter { $0 == close }.count }
        var changed = true
        while changed {
            changed = false
            if let last = value.last, ".,;:!?".contains(last) { value.removeLast(); changed = true }
            for (open, close) in brackets {
                if value.count > 2, value.first == open, value.last == close { value.removeFirst(); value.removeLast(); start += 1; changed = true }
                if value.last == close, value.filter({ $0 == close }).count > value.filter({ $0 == open }).count { value.removeLast(); changed = true }
                if value.first == open, unbalanced(open, close) { value.removeFirst(); start += 1; changed = true }
            }
            if let found = location.firstMatch(in: value, range: NSRange(location: 0, length: (value as NSString).length)) {
                value = (value as NSString).substring(to: found.range.location); changed = true
            }
        }
        let length = (value as NSString).length
        guard length > 0, joined.hit >= start, joined.hit < start + length, ends(joined, at: start + length, columns: columns, lines: lines) else { return nil }
        guard !value.contains("://"), !value.hasPrefix("-"), value.unicodeScalars.contains(where: CharacterSet.letters.contains) else { return nil }
        let hasExtension = extensionPattern.firstMatch(in: value, range: NSRange(location: 0, length: length)).map { match in
            (value as NSString).substring(with: match.range).contains { $0.isLetter }
        } ?? false
        return value.contains("/") || hasExtension ? value : nil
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
