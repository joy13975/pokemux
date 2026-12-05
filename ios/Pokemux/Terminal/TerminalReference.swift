import Foundation

/// What a selected piece of terminal text refers to: a web address or a file on the Mac (terminal.md TERM-94).
enum TerminalReference: Equatable {
    case url(URL)
    case path(String)

    private static let markdown = try! NSRegularExpression(pattern: #"^\[[^\]]*\]\((.+)\)$"#, options: .dotMatchesLineSeparators)
    private static let shellEscape = try! NSRegularExpression(pattern: #"\\([\\ ()\[\]{}<>"'`!#$&;|*?~\t])"#)

    static func parse(_ text: String) -> TerminalReference? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = markdown.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)), let target = Range(match.range(at: 1), in: value) {
            value = String(value[target])
        }
        if value.hasPrefix("<"), value.hasSuffix(">") { value = String(value.dropFirst().dropLast()) }
        if value.count >= 2, value.hasPrefix("'"), value.hasSuffix("'") {
            value = String(value.dropFirst().dropLast()).replacingOccurrences(of: "'\\''", with: "'")
        } else if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
            value = String(value.dropFirst().dropLast())
        }
        if value.lowercased().hasPrefix("http://") || value.lowercased().hasPrefix("https://") {
            value = value.filter { $0 != "\r" && $0 != "\n" && $0 != "\r\n" }
            guard !value.contains(where: \.isWhitespace), let url = URL(string: value), url.host?.isEmpty == false else { return nil }
            return .url(url)
        }
        if value.lowercased().hasPrefix("file://") {
            guard let components = URLComponents(string: value), components.host?.isEmpty ?? true || components.host == "localhost" else { return nil }
            return .path(components.path)
        }
        value = shellEscape.stringByReplacingMatches(in: value, range: NSRange(value.startIndex..., in: value), withTemplate: "$1")
        guard value.hasPrefix("/") || value.hasPrefix("~/"), !value.unicodeScalars.contains(where: { $0 == "\0" || $0 == "\r" || $0 == "\n" }) else { return nil }
        return .path(value)
    }
}
