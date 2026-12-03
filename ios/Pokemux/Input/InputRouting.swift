import UIKit

/// Ctrl from the on-screen strip: one tap arms the next key, a second tap locks it, a third releases it.
struct ModifierState: Equatable {
    enum Ctrl { case off, once, locked }
    private(set) var ctrl = Ctrl.off

    mutating func tapCtrl() {
        switch ctrl {
        case .off: ctrl = .once
        case .once: ctrl = .locked
        case .locked: ctrl = .off
        }
    }

    /// Whether the next key is a Ctrl key; a one-shot arm is spent by it.
    mutating func consumeCtrl() -> Bool {
        switch ctrl {
        case .off: return false
        case .once: ctrl = .off; return true
        case .locked: return true
        }
    }
}

/// Turns what the keyboards deliver into the inputs the Pokemux server takes.
enum InputRouting {
    /// Newlines are the Enter key; text is sent as typed. With `ctrl`, the first character becomes a Ctrl key.
    static func route(_ text: String, ctrl: Bool) -> [TerminalSession.Input] {
        var inputs = [TerminalSession.Input]()
        var pending = ""
        func flush() { if !pending.isEmpty { inputs.append(.text(pending)); pending = "" } }
        var first = true
        for character in text {
            defer { first = false }
            if character == "\n" || character == "\r\n" || character == "\r" { flush(); inputs.append(.key("Enter")); continue }
            if first, ctrl, let key = ctrlKey(for: character) { inputs.append(.key(key)); continue }
            pending.append(character)
        }
        flush()
        return inputs
    }

    /// Ctrl pairs with ASCII letters and the control punctuation `@ [ \ ] ^ _`.
    private static func ctrlKey(for character: Character) -> String? {
        guard character.isASCII, character.isLetter || "@[\\]^_".contains(character) else { return nil }
        return "Ctrl-" + character.lowercased()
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
        case .key:
            return first
        }
    }
}
