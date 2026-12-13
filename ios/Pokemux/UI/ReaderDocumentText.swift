import UIKit

@MainActor final class ReaderText {
    static let margin: CGFloat = 16, inset: CGFloat = 8
    private static let cache = NSCache<NSString, NSArray>()
    private static let token = try! NSRegularExpression(pattern: #""(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|//[^\n]*|\b\d+(?:\.\d+)?\b|[{}()\[\]:=]+"#)
    let value: NSAttributedString
    let wide: Bool
    private var measurement: (width: CGFloat, size: CGSize)?

    static func prepare(_ source: String) -> [ReaderText] {
        if let old = cache.object(forKey: source as NSString) as? [ReaderText] { return old }
        let parts: [ReaderPart]
        do {
            parts = try ReaderPart.parse(source)
        } catch {
            return [ReaderText(ReaderPart(kind: .quote, body: AttributedString("Markdown error: \(error.localizedDescription)"))),
                    ReaderText(ReaderPart(kind: .text, body: AttributedString(source)))]
        }
        let result = parts.map(ReaderText.init)
        cache.totalCostLimit = 2 * 1024 * 1024
        cache.setObject(result as NSArray, forKey: source as NSString, cost: source.utf8.count)
        return result
    }

    init(_ part: ReaderPart) {
        wide = part.kind == .code || part.kind == .table
        let text = NSMutableAttributedString()
        let style = NSMutableParagraphStyle()
        style.lineSpacing = DockMetrics.padding
        if part.kind == .quote { style.firstLineHeadIndent = Self.inset; style.headIndent = Self.inset }
        let mono = MonoFont.regular(14)
        for run in part.body.runs {
            let span = String(part.body[run.range].characters)
            let intent = run.inlinePresentationIntent ?? []
            let strong = intent.contains(.stronglyEmphasized)
            var font = UIFont.preferredFont(forTextStyle: .body)
            var color = part.kind == .quote ? Theme.muted : Theme.ink
            if case .heading(let level) = part.kind {
                font = .preferredFont(forTextStyle: level <= 2 ? .title3 : .headline)
            }
            var traits: UIFontDescriptor.SymbolicTraits = []
            if strong || part.kind.isHeading { traits.insert(.traitBold) }
            if intent.contains(.emphasized) { traits.insert(.traitItalic) }
            if let descriptor = font.fontDescriptor.withSymbolicTraits(traits) { font = UIFont(descriptor: descriptor, size: 0) }
            if wide || intent.contains(.code) {
                font = strong ? MonoFont.bold(mono.pointSize) : mono
                if !wide { color = Theme.blue }
            }
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(color)]
            if let url = run.link { attributes[.link] = url }
            else if intent.contains(.code), TerminalReference.parse(span) != nil { attributes[.link] = span }
            if intent.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            text.append(NSAttributedString(string: span, attributes: attributes))
        }
        let range = NSRange(location: 0, length: text.length)
        if part.kind == .table {
            let rows = text.string.components(separatedBy: "\n")
            var widths = [Int: CGFloat]()
            for row in rows {
                for (i, cell) in row.components(separatedBy: "\t").enumerated() {
                    let width = (cell as NSString).size(withAttributes: [.font: mono]).width
                    widths[i] = max(widths[i] ?? 0, ceil(width) + Self.margin)
                }
            }
            var x: CGFloat = 0
            style.tabStops = widths.keys.sorted().map { i in
                x += widths[i]!
                return NSTextTab(textAlignment: .left, location: x)
            }
            text.addAttributes([.foregroundColor: UIColor(Theme.blue), .font: MonoFont.bold(mono.pointSize)],
                               range: NSRange(location: 0, length: rows[0].utf16.count))
        }
        if part.kind == .code {
            for token in Self.token.matches(in: text.string, range: range) {
                let first = (text.string as NSString).substring(with: token.range).first
                let color = first == "/" ? Theme.muted : first == "\"" || first == "'" ? Theme.green : first?.isNumber == true ? Theme.amber : Theme.blue
                text.addAttribute(.foregroundColor, value: UIColor(color), range: token.range)
            }
        }
        text.addAttribute(.paragraphStyle, value: style, range: range)
        value = text
    }

    func size(width: CGFloat) -> CGSize {
        if let measurement, measurement.width == width { return measurement.size }
        let available = max(1, width - 2 * Self.margin - (wide ? 2 * Self.inset : 0))
        let bounds = value.boundingRect(with: CGSize(width: wide ? .greatestFiniteMagnitude : available, height: .greatestFiniteMagnitude),
                                        options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        let size = CGSize(width: wide ? max(available, ceil(bounds.width)) : available, height: ceil(bounds.height))
        measurement = (width, size)
        return size
    }

    func ranges(matching query: String) -> [NSRange] {
        guard !query.isEmpty else { return [] }
        let text = value.string as NSString
        var ranges = [NSRange]()
        var start = 0
        while start < text.length {
            let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive],
                                   range: NSRange(location: start, length: text.length - start), locale: .current)
            guard range.location != NSNotFound else { break }
            ranges.append(range)
            start = NSMaxRange(range)
        }
        return ranges
    }
}

private extension ReaderPart.Kind {
    var isHeading: Bool { if case .heading = self { return true }; return false }
}
