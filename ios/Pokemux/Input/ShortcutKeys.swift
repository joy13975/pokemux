import Foundation

/// The shortcut strip's keys, custom shortcuts, and their rules (input.md INPUT-40, INPUT-43, INPUT-67, INPUT-74).
enum ShortcutKeys {
    struct Key: Equatable, Identifiable {
        var key: String
        var label: String
        var id: String
        init(_ key: String) { self.key = key; label = key; id = "default-\(key)" }
        init(shortcut: Customizations.Shortcut) { key = shortcut.key; label = shortcut.name; id = "custom-\(shortcut.id)" }
    }

    /// `defaultKeyGroups` in index.html.
    static let defaults = [["Esc", "Tab", "Ctrl", "Alt", "Shift", "Del"], ["Ctrl-C", "Ctrl-A", "Ctrl-E", "Ctrl-W", "Ctrl-U", "Ctrl-K"], ["Cmd", "`"]]

    /// The panel's Keys category, in order (INPUT-61).
    static let panelKeys = (1...12).map { "F\($0)" } + ["Home", "End", "PgUp", "PgDn", "Ins", "←", "↓", "↑", "→"]

    private static let named = Set(["Esc", "Tab", "Ctrl", "Alt", "Shift", "Cmd", "Enter", "←", "↓", "↑", "→", "Home", "End", "PgUp", "PgDn", "Ins", "Del",
                                    "Backspace", "Space", "1", "2", "3", "4", "5", "6", "Ctrl-C", "Ctrl-A", "Ctrl-E", "Ctrl-W", "Ctrl-U", "Ctrl-K",
                                    "Ctrl-D", "Ctrl-L", "Ctrl-R", "Ctrl-Z", "/", "|", "~", "-", "_", "`"] + (1...12).map { "F\($0)" })
    private static let prefixed = Set(["Enter", "Tab", "Esc", "Backspace", "Space", "Home", "End", "PgUp", "PgDn"] + (1...12).map { "F\($0)" })

    /// A key is accepted when it is a panel or strip key name, or modifiers joined with `-` followed by one non-space character, or
    /// modifiers followed by one of Enter, Tab, Esc, Backspace, Space, Home, End, PgUp, PgDn or F1 to F12 (INPUT-67).
    static func isValid(_ key: String) -> Bool {
        if named.contains(key) { return true }
        var rest = Substring(key), seen = 0
        while let modifier = Modifier.allCases.first(where: { rest.hasPrefix($0.rawValue + "-") }) {
            rest = rest.dropFirst(modifier.rawValue.count + 1); seen += 1
        }
        guard seen > 0 else { return false }
        if prefixed.contains(String(rest)) { return true }
        return rest.unicodeScalars.count == 1 && rest.first?.isWhitespace == false
    }

    enum Parts: Equatable {
        case plain(String)
        case chord(modifiers: [Modifier], base: String)
    }

    /// A chord shows its modifier symbols then its base key, a single character uppercased (INPUT-43).
    static func parts(of key: String) -> Parts {
        var rest = Substring(key), modifiers = [Modifier]()
        while let modifier = Modifier.allCases.first(where: { rest.hasPrefix($0.rawValue + "-") }) {
            modifiers.append(modifier); rest = rest.dropFirst(modifier.rawValue.count + 1)
        }
        guard !modifiers.isEmpty, !rest.isEmpty else { return .plain(key) }
        return .chord(modifiers: modifiers, base: rest.count == 1 ? rest.uppercased() : String(rest))
    }

    /// A saved group order only orders the three default groups: a saved group maps to the first default it contains a key of (group 1's
    /// keys, else a `Ctrl-` key, else Cmd or backtick), the first saved group for each default wins, and unmentioned defaults follow (INPUT-74).
    static func order(saved: [[String]]?) -> [Int] {
        var result = [Int]()
        for group in saved ?? [] {
            let index: Int?
            if group.contains(where: defaults[0].contains) { index = 0 }
            else if group.contains(where: { $0.hasPrefix("Ctrl-") || $0.hasPrefix("Ctrl+") }) { index = 1 }
            else if group.contains(where: { $0 == "Cmd" || $0 == "`" }) { index = 2 }
            else { index = nil }
            if let index, !result.contains(index) { result.append(index) }
        }
        return result + [0, 1, 2].filter { !result.contains($0) }
    }

    /// The strip's groups: the defaults in saved order, then the custom shortcuts as a last group.
    static func groups(saved: [[String]]?, custom: [Customizations.Shortcut]) -> [[Key]] {
        var groups = order(saved: saved).map { defaults[$0].map(Key.init) }
        if !custom.isEmpty { groups.append(custom.map(Key.init(shortcut:))) }
        return groups
    }
}
