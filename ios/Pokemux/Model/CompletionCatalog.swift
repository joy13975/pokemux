import Foundation

struct CompletionCatalog: Decodable {
    struct Command: Decodable {
        let name, description: String
    }

    struct Match {
        let name, detail, insert: String
        let range: NSRange
    }

    let agent: String?
    let commands: [Command]
    let files: [String]

    func matches(_ text: String, caret: NSRange) -> [Match] {
        guard let agent, caret.length == 0, let cursor = Range(caret, in: text)?.lowerBound else { return [] }
        let left = text[..<cursor]
        var start = left.lastIndex(where: \.isWhitespace).map { text.index(after: $0) } ?? text.startIndex
        let end = text[cursor...].firstIndex(where: \.isWhitespace) ?? text.endIndex
        let shell = agent == "Shell"
        let line = left[(left.lastIndex(of: "\n").map { text.index(after: $0) } ?? text.startIndex)...]
        if shell && line.hasPrefix("git ") && !line.dropFirst(4).contains(where: \.isWhitespace) {
            start = line.startIndex
        }
        let token = String(text[start..<cursor])
        let command = shell ? start == line.startIndex : (token.hasPrefix("/") && text[..<start].allSatisfy(\.isWhitespace)) || (agent == "Codex" && token.hasPrefix("$"))
        let path = shell ? !command || token.hasPrefix("./") : token.hasPrefix("@")
        guard !token.isEmpty, path || command else { return [] }
        let range = NSRange(start..<end, in: text)
        let space = end == text.endIndex ? " " : ""
        if !path {
            let query = token.lowercased()
            return commands.lazy.filter {
                $0.name.lowercased().hasPrefix(query) && (!shell || $0.name.contains(" ") == token.contains(" "))
            }
                .prefix(24).map { Match(name: $0.name, detail: $0.description, insert: $0.name + space, range: range) }
        }

        let dot = shell && token.hasPrefix("./")
        let query = token.dropFirst(shell ? (dot ? 2 : 0) : 1).lowercased()
        var prefix = [String](), basename = [String](), partial = [String]()
        for file in files {
            if file == query && file.hasSuffix("/") { continue }
            let key = file.lowercased()
            if query.isEmpty || key.hasPrefix(query) { prefix.append(file) }
            else if key.contains("/" + query) { basename.append(file) }
            else if key.contains(query) { partial.append(file) }
            if prefix.count == 24 { break }
        }
        return (prefix + basename + partial).prefix(24).map { file in
            var value = (dot ? "./" : "") + file
            if shell && value.contains(where: { !$0.isLetter && !$0.isNumber && !"._/-".contains($0) }) {
                value = "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
            }
            if agent == "Claude" { value = "@" + value }
            if !file.hasSuffix("/") { value += space }
            return Match(name: file, detail: "", insert: value, range: range)
        }
    }
}
