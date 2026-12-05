import UIKit

enum Modifier: String, CaseIterable {
    case ctrl = "Ctrl", alt = "Alt", shift = "Shift", cmd = "Cmd"
}

/// Modifiers armed from the shortcut dock: one tap arms the next key, a second tap locks it, a third releases it.
struct ModifierState: Equatable {
    enum Mode { case once, locked }
    /// In the order they were turned on, which is the order a chord names them in.
    private var armed = [(modifier: Modifier, mode: Mode)]()

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.armed.elementsEqual(rhs.armed) { $0 == $1 } }

    var isEmpty: Bool { armed.isEmpty }
    func mode(_ modifier: Modifier) -> Mode? { armed.first { $0.modifier == modifier }?.mode }

    mutating func tap(_ modifier: Modifier) {
        switch mode(modifier) {
        case nil: armed.append((modifier, .once))
        case .once?: armed[armed.firstIndex { $0.modifier == modifier }!].mode = .locked
        case .locked?: armed.removeAll { $0.modifier == modifier }
        }
    }

    /// The armed modifiers for the next key; one-shot arms are spent.
    mutating func consume() -> [Modifier] {
        defer { armed.removeAll { $0.mode == .once } }
        return armed.map(\.modifier)
    }
}

/// Turns what the keyboards deliver into the inputs the Pokemux server takes.
enum InputRouting {
    /// Newlines are the Enter key; text is sent as typed. With armed modifiers the first character becomes a key with them in front,
    /// as typed (`Shift-a`, `Alt-b`), like the web client's `directInput`; Ctrl with c is the interrupt key `Ctrl-C`. With the on-screen
    /// keyboard's Caps Lock on, Enter is Shift-Enter: Safari reports Caps Lock as Shift on that key and the web client sends it that way.
    static func route(_ text: String, modifiers: [Modifier], capsLock: Bool = false) -> [TerminalSession.Input] {
        let enterModifiers = capsLock && !modifiers.contains(.shift) ? modifiers + [.shift] : modifiers
        var inputs = [TerminalSession.Input]()
        var pending = ""
        func flush() { if !pending.isEmpty { inputs.append(.text(pending)); pending = "" } }
        var first = true
        for character in text {
            defer { first = false }
            if character == "\n" || character == "\r\n" || character == "\r" { flush(); inputs.append(.key(key("Enter", modifiers: enterModifiers))); continue }
            if first, !modifiers.isEmpty {
                inputs.append(.key(modifiers == [.ctrl] && character.lowercased() == "c" ? "Ctrl-C" : key(character == " " ? "Space" : String(character), modifiers: modifiers)))
                continue
            }
            pending.append(character)
        }
        flush()
        return inputs
    }

    /// The interrupt: Ctrl-C with no other modifier (input.md INPUT-33), which "Confirm Ctrl-C" asks about first.
    static func isInterrupt(_ key: String) -> Bool { key.lowercased() == "ctrl-c" }

    /// Short labels the strip uses for keys the server spells out (`normalizedKey` in index.html).
    private static let serverNames = ["Esc": "Escape", "Del": "Delete", "PgUp": "PageUp", "PgDn": "PageDown", "Ins": "Insert", "←": "Left", "→": "Right", "↑": "Up", "↓": "Down"]

    /// A key with the armed modifiers in front of its own, each named once, as the server spells it (`Shift-Ctrl-C`).
    static func key(_ name: String, modifiers: [Modifier]) -> String {
        var own = name.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        var chord = modifiers.map(\.rawValue)
        while own.count > 1, Modifier(rawValue: own[0]) != nil {
            let modifier = own.removeFirst()
            if !chord.contains(modifier) { chord.append(modifier) }
        }
        let base = own.joined(separator: "-")
        return (chord + [serverNames[base] ?? base]).joined(separator: "-")
    }

    private static let namedKeys: [UIKeyboardHIDUsage: String] = [
        .keyboardReturnOrEnter: "Enter", .keypadEnter: "Enter", .keyboardUpArrow: "Up", .keyboardDownArrow: "Down",
        .keyboardLeftArrow: "Left", .keyboardRightArrow: "Right", .keyboardEscape: "Escape", .keyboardTab: "Tab",
        .keyboardDeleteOrBackspace: "Backspace",
    ]

    /// The server key name for a hardware key the web client sends as a key, with the hardware Ctrl, Alt and Shift held, or nil to
    /// leave it to the text system (printable keys, Option characters, forward Delete, Cmd shortcuts, and the keys it ignores).
    static func hardwareKey(code: UIKeyboardHIDUsage, characters: String, modifiers: UIKeyModifierFlags) -> String? {
        guard !modifiers.contains(.command) else { return nil }
        let held = [(UIKeyModifierFlags.control, "Ctrl-"), (.alternate, "Alt-"), (.shift, "Shift-")].filter { modifiers.contains($0.0) }.map(\.1).joined()
        if let name = namedKeys[code] { return held + name }
        guard modifiers.contains(.control), characters.count == 1 else { return nil }
        return held + characters.uppercased()
    }
}

/// The on-screen keyboard's state, which UIKit keeps in its keyboard object and offers no public way to read.
enum SoftKeyboard {
    private static let capsLockGetter = Selector(("isShiftLocked"))

    private static var active: NSObject? {
        (NSClassFromString("UIKeyboardImpl") as? NSObject.Type)?.perform(Selector(("activeInstance")))?.takeUnretainedValue() as? NSObject
    }

    /// False means the keyboard object no longer answers, so Caps Lock cannot be read at all.
    static var exposesCapsLock: Bool {
        (NSClassFromString("UIKeyboardImpl") as? NSObject.Type)?.instancesRespond(to: capsLockGetter) == true
    }

    static var isCapsLockOn: Bool {
        guard let keyboard = active else { return false }
        return keyboard.value(forKey: "shiftLocked") as? Bool ?? false
    }
}

/// How wheel steps are sent (gestures.md GEST-58): Claude Code scrolls a lone step about 3 rows, and steps closer than about 40 ms
/// together accelerate it to 4 to 13 rows each, so steps start at least 50 ms apart. Up to 3 requests are in flight, so a slow link does not
/// slow the scroll to one step per round trip.
enum WheelPacing {
    static let minGap = Duration.milliseconds(50)
    static let maxInFlight = 3
}

/// Sends queued inputs in order, merging neighbouring text as one request.
enum InputQueue {
    static let maxTextBytes = 4096

    /// Wheel input goes out one line at a time: Claude Code scrolls about 3 rows for a lone step and up to 13 rows per step when steps arrive
    /// together, so a merged burst makes a drag jump. A step's rows cannot be known, so each is its own request.
    static func steps(_ input: TerminalSession.Input) -> [TerminalSession.Input] {
        guard case .scroll(let lines, let col, let row) = input, abs(lines) > 1 else { return [input] }
        return Array(repeating: .scroll(lines: lines.signum(), col: col, row: row), count: abs(lines))
    }

    static func takeNext(from queue: inout [TerminalSession.Input]) -> TerminalSession.Input {
        let first = queue.removeFirst()
        switch first {
        case .text(var text):
            while case .text(let more)? = queue.first, text.utf8.count + more.utf8.count <= maxTextBytes { text += more; queue.removeFirst() }
            return .text(text)
        case .key, .paste, .image, .mouse, .scroll:
            return first
        }
    }
}
