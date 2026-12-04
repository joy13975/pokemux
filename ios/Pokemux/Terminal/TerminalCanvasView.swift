import CoreText
import UIKit

private extension RGB {
    var color: UIColor { UIColor(red: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1) }
}

/// Draws the visible rows of a `GridModel`. It is screen-sized and repainted on scroll, so a long scrollback never needs a huge backing store.
final class TerminalCanvasView: UIView {
    /// Text size runs 10...22 (Settings); a local zoom may go below it to fit the whole grid (gestures.md GEST-64, GEST-65).
    static let fontSizes: ClosedRange<CGFloat> = 3...22
    static let defaultFontSize: CGFloat = 12
    private var regular = UIFont.monospacedSystemFont(ofSize: defaultFontSize, weight: .regular)
    private var bold = UIFont.monospacedSystemFont(ofSize: defaultFontSize, weight: .bold)
    private var symbols = SymbolFonts.font(over: .monospacedSystemFont(ofSize: defaultFontSize, weight: .regular))
    private var boldSymbols = SymbolFonts.font(over: .monospacedSystemFont(ofSize: defaultFontSize, weight: .bold))
    /// `.compact-layout .terminalwrap`: 12 pt above and below the text, none at the sides.
    static let blockPadding: CGFloat = 12
    /// `--terminal-leading`.
    static let leading: CGFloat = 1.55
    private(set) var cellWidth: CGFloat = 0
    private(set) var lineHeight: CGFloat = 0
    private(set) var fontSize = TerminalCanvasView.defaultFontSize
    private let cursorColor = UIColor(red: 0.5, green: 0.667, blue: 1, alpha: 1)

    weak var grid: GridModel?
    var offset = CGPoint.zero
    /// IME composition shown at the cursor until it is committed.
    var markedText = "" { didSet { if markedText != oldValue { setNeedsDisplay() } } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setFontSize(Self.defaultFontSize)
        isOpaque = true
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func setFontSize(_ size: CGFloat) {
        fontSize = min(max(size, Self.fontSizes.lowerBound), Self.fontSizes.upperBound)
        regular = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        bold = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .bold)
        symbols = SymbolFonts.font(over: regular)
        boldSymbols = SymbolFonts.font(over: bold)
        (cellWidth, lineHeight) = Self.metrics(forSize: fontSize)
        setNeedsDisplay()
    }

    /// A cell's width and a line's height at a text size.
    static func metrics(forSize size: CGFloat) -> (cellWidth: CGFloat, lineHeight: CGFloat) {
        (("M" as NSString).size(withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: size, weight: .regular)]).width, size * leading)
    }

    /// Half the leading above the glyphs, as CSS centers text in its line box.
    private var textInset: CGFloat { (lineHeight - regular.lineHeight) / 2 }

    private func rowTop(_ row: Int) -> CGFloat { CGFloat(row) * lineHeight - offset.y + Self.blockPadding }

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
        let first = max(0, Int(floor((offset.y - Self.blockPadding) / lineHeight)))
        let last = min(lines.count - 1, Int(ceil((offset.y + bounds.height - Self.blockPadding) / lineHeight)))
        guard first <= last else { return }
        for index in first...last {
            let y = rowTop(index)
            for span in lines[index] { draw(span, y: y, grid: grid, context: context) }
        }
        drawCursor(grid: grid, historyRows: lines.count - grid.screen.count, context: context)
        drawMarkedText(grid: grid, historyRows: lines.count - grid.screen.count, context: context)
    }

    /// The cursor cell in this view's coordinates, or nil while the terminal has no visible cursor.
    func cursorRect() -> CGRect? {
        guard let grid, let cursor = grid.cursor else { return nil }
        let historyRows = lines.count - grid.screen.count
        return CGRect(x: CGFloat(cursor.column) * cellWidth - offset.x, y: rowTop(historyRows + cursor.row), width: cellWidth, height: lineHeight)
    }

    private func drawMarkedText(grid: GridModel, historyRows: Int, context: CGContext) {
        guard !markedText.isEmpty, let origin = cursorRect() else { return }
        let width = CGFloat(CellWidth.of(markedText)) * cellWidth
        context.setFillColor(grid.background.color.cgColor)
        context.fill(CGRect(x: origin.minX, y: origin.minY, width: width, height: lineHeight))
        (markedText as NSString).draw(at: CGPoint(x: origin.minX, y: origin.minY + textInset), withAttributes: [
            .font: regular, .foregroundColor: grid.foreground.color, .underlineStyle: NSUnderlineStyle.single.rawValue,
        ])
    }

    private func draw(_ span: Span, y: CGFloat, grid: GridModel, context: CGContext) {
        let style = span.style
        var foreground = style.foreground ?? grid.foreground
        var background = style.background
        if style.inverse { (foreground, background) = (background ?? grid.background, foreground) }
        let x = CGFloat(span.column) * cellWidth - offset.x
        // A faint span is drawn at half opacity as a whole, fill included; an invisible one keeps its cells but paints nothing (TERM-66, TERM-67).
        let opacity: CGFloat = style.faint ? 0.5 : 1
        guard !style.invisible else { return }
        if let background, background != grid.background {
            context.setFillColor(background.color.withAlphaComponent(opacity).cgColor)
            context.fill(CGRect(x: x, y: y, width: CGFloat(span.cellWidth) * cellWidth, height: lineHeight))
        }
        let color = foreground.color.withAlphaComponent(opacity)
        let attributes: [NSAttributedString.Key: Any] = [.font: style.bold ? bold : regular, .foregroundColor: color, .obliqueness: style.italic ? 0.2 : 0]
        let baseline = y + textInset + regular.ascender

        // ASCII shares the terminal font's advance, so a run is one draw. Any other grapheme sits on its own cells, on the same baseline,
        // in the bundled symbol faces unless it asks for emoji presentation.
        var run = "", runColumn = span.column, column = span.column
        func flush() {
            guard !run.isEmpty else { return }
            (run as NSString).draw(at: CGPoint(x: CGFloat(runColumn) * cellWidth - offset.x, y: y + textInset), withAttributes: attributes)
            run = ""
        }
        for character in span.text {
            if character.isASCII { if run.isEmpty { runColumn = column }; run.append(character); column += 1; continue }
            flush()
            var glyph = attributes
            if SymbolFonts.usesBundledFaces(character) { glyph[.font] = style.bold ? boldSymbols : symbols }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(character), attributes: glyph))
            context.saveGState()
            context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            context.textPosition = CGPoint(x: CGFloat(column) * cellWidth - offset.x, y: baseline)
            CTLineDraw(line, context)
            context.restoreGState()
            column += CellWidth.of(character)
        }
        flush()

        // Decorations span every cell of the span, whatever face drew each glyph.
        let width = CGFloat(span.cellWidth) * cellWidth
        context.setFillColor(color.cgColor)
        // Strikethrough replaces underline when both are set (TERM-65).
        if style.strikethrough { context.fill(CGRect(x: x, y: baseline - regular.xHeight / 2, width: width, height: 1)) }
        else if style.underline { context.fill(CGRect(x: x, y: baseline + 1, width: width, height: 1)) }
    }

    private func drawCursor(grid: GridModel, historyRows: Int, context: CGContext) {
        guard let cursor = grid.cursor, cursor.visible else { return }
        let x = CGFloat(cursor.column) * cellWidth - offset.x
        let y = rowTop(historyRows + cursor.row)
        // Block is a half-opaque cell; bar and underline are solid 2 pt edges; hollow is a 1 pt outline; an unknown style draws nothing (TERM-72 to TERM-75).
        context.setStrokeColor(cursorColor.cgColor)
        switch cursor.style {
        case "block":
            context.setFillColor(cursorColor.withAlphaComponent(0.5).cgColor)
            context.fill(CGRect(x: x, y: y, width: cellWidth, height: lineHeight))
        case "bar":
            context.setFillColor(cursorColor.cgColor)
            context.fill(CGRect(x: x, y: y, width: 2, height: lineHeight))
        case "underline":
            context.setFillColor(cursorColor.cgColor)
            context.fill(CGRect(x: x, y: y + lineHeight - 2, width: cellWidth, height: 2))
        case "block_hollow": context.stroke(CGRect(x: x + 0.5, y: y + 0.5, width: cellWidth - 1, height: lineHeight - 1))
        default: break
        }
    }
}
