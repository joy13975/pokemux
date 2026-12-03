import UIKit

enum Modifier: String, CaseIterable {
    case ctrl = "Ctrl", alt = "Alt", shift = "Shift", cmd = "Cmd"
}

/// Modifiers armed from the shortcut dock: one tap arms the next key, a second tap locks it, a third releases it.
struct ModifierState: Equatable {
    enum Mode { case once, locked }
    private var modes = [Modifier: Mode]()

    func mode(_ modifier: Modifier) -> Mode? { modes[modifier] }

    mutating func tap(_ modifier: Modifier) {
        switch modes[modifier] {
        case nil: modes[modifier] = .once
        case .once?: modes[modifier] = .locked
        case .locked?: modes[modifier] = nil
        }
    }

    /// The armed modifiers for the next key, in Ctrl, Alt, Shift, Cmd order; one-shot arms are spent.
    mutating func consume() -> [Modifier] {
        let active = Modifier.allCases.filter { modes[$0] != nil }
        for modifier in active where modes[modifier] == .once { modes[modifier] = nil }
        return active
    }
}

/// Turns what the keyboards deliver into the inputs the Pokemux server takes.
enum InputRouting {
    /// Newlines are the Enter key; text is sent as typed. With modifiers, the first character becomes a chord key such as `Ctrl-c`.
    static func route(_ text: String, modifiers: [Modifier]) -> [TerminalSession.Input] {
        var inputs = [TerminalSession.Input]()
        var pending = ""
        func flush() { if !pending.isEmpty { inputs.append(.text(pending)); pending = "" } }
        var first = true
        for character in text {
            defer { first = false }
            if character == "\n" || character == "\r\n" || character == "\r" { flush(); inputs.append(.key(key("Enter", modifiers: modifiers))); continue }
            if first, let chord = chord(for: character, modifiers: modifiers) { inputs.append(.key(chord)); continue }
            pending.append(character)
        }
        flush()
        return inputs
    }

    /// A named key with the armed modifiers in front, as the server spells it.
    static func key(_ name: String, modifiers: [Modifier]) -> String { (modifiers.map(\.rawValue) + [name]).joined(separator: "-") }

    /// Shift alone is already applied by the keyboard. Ctrl pairs with ASCII letters and `@ [ \\ ] ^ _`; Alt and Cmd with any character.
    private static func chord(for character: Character, modifiers: [Modifier]) -> String? {
        let chorded = modifiers.filter { $0 != .shift }
        guard !chorded.isEmpty else { return nil }
        if chorded.contains(.ctrl), !(character.isASCII && (character.isLetter || "@[\\]^_".contains(character))) { return nil }
        return key(character.lowercased(), modifiers: modifiers.contains(.shift) ? modifiers : chorded)
    }

    private static let namedKeys: [UIKeyboardHIDUsage: String] = [
        .keyboardUpArrow: "Up", .keyboardDownArrow: "Down", .keyboardLeftArrow: "Left", .keyboardRightArrow: "Right",
        .keyboardEscape: "Escape", .keyboardTab: "Tab", .keyboardHome: "Home", .keyboardEnd: "End",
        .keyboardPageUp: "PageUp", .keyboardPageDown: "PageDown", .keyboardDeleteForward: "Delete",
    ]

    /// The server key name for a hardware key press that the text system does not deliver as text, or nil to leave it to the text system.
    static func hardwareKey(code: UIKeyboardHIDUsage, characters: String, modifiers: UIKeyModifierFlags) -> String? {
        guard !modifiers.contains(.command) else { return nil }
        var prefix = ""
        if modifiers.contains(.control) { prefix += "Ctrl-" }
        if modifiers.contains(.alternate) { prefix += "Alt-" }
        if modifiers.contains(.shift), code == .keyboardTab || namedKeys[code] != nil { prefix += "Shift-" }
        if let name = namedKeys[code] { return prefix + name }
        guard !prefix.isEmpty, characters.count == 1, let character = characters.first, character.isLetter || character.isNumber || character.isPunctuation || character.isSymbol else { return nil }
        return prefix + (modifiers.contains(.shift) && !modifiers.contains(.control) ? character.uppercased() : character.lowercased())
    }
}

/// Sends queued inputs in order, merging neighbours that mean the same thing as one request.
enum InputQueue {
    static let maxTextBytes = 4096
    static let maxWheelLines = 100

    static func takeNext(from queue: inout [TerminalSession.Input]) -> TerminalSession.Input {
        let first = queue.removeFirst()
        switch first {
        case .text(var text):
            while case .text(let more)? = queue.first, text.utf8.count + more.utf8.count <= maxTextBytes { text += more; queue.removeFirst() }
            return .text(text)
        case .scroll(var lines, let col, let row):
            // One wheel request takes at most 100 lines, and lines of one direction at one position add up.
            while case .scroll(let more, let nextCol, let nextRow)? = queue.first, nextCol == col, nextRow == row,
                  more.signum() == lines.signum(), abs(lines + more) <= maxWheelLines { lines += more; queue.removeFirst() }
            return .scroll(lines: lines, col: col, row: row)
        case .key, .paste:
            return first
        }
    }
}
