import Foundation

struct ReaderPart {
    enum Kind: Equatable { case text, heading(Int), quote, code, table }
    let kind: Kind
    var body: AttributedString

    static func parse(_ source: String) throws -> [ReaderPart] {
        let parsed = try AttributedString(markdown: source, options: .init(failurePolicy: .returnPartiallyParsedIfPossible))
        var parts: [ReaderPart] = []
        var previous: Int?, row = 0, column = 0
        for run in parsed.runs {
            let path = run.presentationIntent?.components ?? []
            let table = path.first { if case .table = $0.kind { return true }; return false }
            let id = table?.identity ?? path.first?.identity
            if parts.isEmpty || previous != id {
                previous = id
                row = 0; column = 0
                var kind = Kind.text, prefix = ""
                for intent in path {
                    switch intent.kind {
                    case .header(let level): kind = .heading(level)
                    case .blockQuote where kind == .text: kind = .quote
                    case .codeBlock: kind = .code
                    case .table: kind = .table
                    case .listItem(let index): prefix = "\(index). "
                    case .unorderedList: prefix = "• "
                    default: break
                    }
                }
                parts.append(ReaderPart(kind: kind, body: AttributedString(prefix)))
            }
            let i = parts.count - 1
            if table != nil {
                for item in path.reversed() {
                    switch item.kind {
                    case .tableRow(let index) where index > row:
                        parts[i].body += AttributedString(String(repeating: "\n", count: index - row))
                        row = index; column = 0
                    case .tableCell(let index) where index > column:
                        parts[i].body += AttributedString(String(repeating: "\t", count: index - column))
                        column = index
                    default: break
                    }
                }
            }
            var content = AttributedString(parsed[run.range])
            if parts[i].kind == .code, content.characters.last == "\n" { content.characters.removeLast() }
            parts[i].body += content
        }
        return parts
    }
}
