import UIKit

private extension RGB {
    var color: UIColor { UIColor(red: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1) }
}

/// Draws the visible rows of a `GridModel`. It is screen-sized and repainted on scroll, so a long scrollback never needs a huge backing store.
final class TerminalCanvasView: UIView {
    static let fontSize: CGFloat = 13
    private let regular = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
    private let bold = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .bold)
    /// Space left of column 0 so glyphs never touch the screen edge.
    static let inset: CGFloat = 8
    let cellWidth: CGFloat
    let lineHeight: CGFloat
    private let cursorColor = UIColor(red: 0.5, green: 0.667, blue: 1, alpha: 1)

    weak var grid: GridModel?
    var offset = CGPoint.zero
    /// IME composition shown at the cursor until it is committed.
    var markedText = "" { didSet { if markedText != oldValue { setNeedsDisplay() } } }

    override init(frame: CGRect) {
        cellWidth = ("M" as NSString).size(withAttributes: [.font: regular]).width
        lineHeight = ceil(regular.lineHeight)
        super.init(frame: frame)
        isOpaque = true
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Rows that are drawn: scrollback only exists on the primary screen.
    var lines: [[Span]] {
        guard let grid else { return [] }
        return (grid.activeScreen == "alternate" ? [] : grid.history) + grid.screen
    }

    override func draw(_ rect: CGRect) {
        guard let grid, let context = UIGraphicsGetCurrentContext() else { return }
        context.setFillColor(grid.background.color.cgColor)
        context.fill(bounds)
        let lines = self.lines
        guard !lines.isEmpty else { return }
        let first = max(0, Int(floor(offset.y / lineHeight)))
        let last = min(lines.count - 1, Int(ceil((offset.y + bounds.height) / lineHeight)))
        guard first <= last else { return }
        for index in first...last {
            let y = CGFloat(index) * lineHeight - offset.y
            for span in lines[index] { draw(span, y: y, grid: grid, context: context) }
        }
        drawCursor(grid: grid, historyRows: lines.count - grid.screen.count, context: context)
        drawMarkedText(grid: grid, historyRows: lines.count - grid.screen.count, context: context)
    }

    /// The cursor cell in this view's coordinates, or nil while the terminal has no visible cursor.
    func cursorRect() -> CGRect? {
        guard let grid, let cursor = grid.cursor else { return nil }
        let historyRows = lines.count - grid.screen.count
        return CGRect(x: CGFloat(cursor.column) * cellWidth - offset.x + Self.inset, y: CGFloat(historyRows + cursor.row) * lineHeight - offset.y, width: cellWidth, height: lineHeight)
    }

    private func drawMarkedText(grid: GridModel, historyRows: Int, context: CGContext) {
        guard !markedText.isEmpty, let origin = cursorRect() else { return }
        let width = CGFloat(CellWidth.of(markedText)) * cellWidth
        context.setFillColor(grid.background.color.cgColor)
        context.fill(CGRect(x: origin.minX, y: origin.minY, width: width, height: lineHeight))
        (markedText as NSString).draw(at: origin.origin, withAttributes: [
            .font: regular, .foregroundColor: grid.foreground.color, .underlineStyle: NSUnderlineStyle.single.rawValue,
        ])
    }

    private func draw(_ span: Span, y: CGFloat, grid: GridModel, context: CGContext) {
        let style = span.style
        var foreground = style.foreground ?? grid.foreground
        var background = style.background
        if style.inverse { (foreground, background) = (background ?? grid.background, foreground) }
        let x = CGFloat(span.column) * cellWidth - offset.x + Self.inset
        if let background, background != grid.background {
            context.setFillColor(background.color.cgColor)
            context.fill(CGRect(x: x, y: y, width: CGFloat(span.cellWidth) * cellWidth, height: lineHeight))
        }
        guard !style.invisible else { return }
        var attributes: [NSAttributedString.Key: Any] = [
            .font: style.bold ? bold : regular,
            .foregroundColor: foreground.color.withAlphaComponent(style.faint ? 0.5 : 1),
        ]
        if style.italic { attributes[.obliqueness] = 0.2 }
        if style.underline { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if style.strikethrough { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }

        // ASCII shares the font's advance, so a run is one draw; other glyphs may fall back to fonts with other advances and sit on their own cell.
        var run = "", runColumn = span.column, column = span.column
        func flush() {
            guard !run.isEmpty else { return }
            (run as NSString).draw(at: CGPoint(x: CGFloat(runColumn) * cellWidth - offset.x + Self.inset, y: y), withAttributes: attributes)
            run = ""
        }
        for character in span.text {
            if character.isASCII { if run.isEmpty { runColumn = column }; run.append(character); column += 1; continue }
            flush()
            (String(character) as NSString).draw(at: CGPoint(x: CGFloat(column) * cellWidth - offset.x + Self.inset, y: y), withAttributes: attributes)
            column += CellWidth.of(character)
        }
        flush()
    }

    private func drawCursor(grid: GridModel, historyRows: Int, context: CGContext) {
        guard let cursor = grid.cursor, cursor.visible else { return }
        let x = CGFloat(cursor.column) * cellWidth - offset.x + Self.inset
        let y = CGFloat(historyRows + cursor.row) * lineHeight - offset.y
        context.setFillColor(cursorColor.withAlphaComponent(0.5).cgColor)
        context.setStrokeColor(cursorColor.cgColor)
        switch cursor.style {
        case "bar": context.fill(CGRect(x: x, y: y, width: 2, height: lineHeight))
        case "underline": context.fill(CGRect(x: x, y: y + lineHeight - 2, width: cellWidth, height: 2))
        case "block_hollow": context.stroke(CGRect(x: x + 0.5, y: y + 0.5, width: cellWidth - 1, height: lineHeight - 1))
        default: context.fill(CGRect(x: x, y: y, width: cellWidth, height: lineHeight))
        }
    }
}
