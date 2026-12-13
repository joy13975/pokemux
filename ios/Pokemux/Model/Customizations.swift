import Foundation

/// The device's one customization record, with the web client's field names and shapes (floating.md FLOAT-70, FLOAT-71, input.md INPUT-72,
/// navigation.md NAV-102). Absent fields mean defaults; the accessors below apply the defaults and ranges.
struct Customizations: Codable, Equatable {
    static let defaultsKey = "cmux-pocket-customizations"

    /// A custom shortcut: a name and either the key or chord it sends, or text it pastes, then Enter when `pressEnter`. New ids are the
    /// creation time in milliseconds (INPUT-72).
    struct Shortcut: Codable, Equatable, Identifiable {
        enum Content: Equatable { case key(String), text(String, pressEnter: Bool) }
        var id: String
        var name: String
        private var key: String?
        private var text: String?
        private var pressEnter: Bool?

        init(id: String, name: String, content: Content) {
            self.id = id; self.name = name
            switch content {
            case .key(let key): self.key = key
            case .text(let text, let pressEnter): self.text = text; self.pressEnter = pressEnter
            }
        }

        var content: Content { key.map(Content.key) ?? .text(text ?? "", pressEnter: pressEnter ?? false) }
    }
    /// Text shortcuts were saved apart, as snippets, before they joined the shortcuts; read only to carry them over.
    private struct Snippet: Codable, Equatable { var id: String; var name: String; var text: String }

    var floatingPosition: [Double]?
    var joystickPosition: [Double]?
    var lastShortcut: String?
    var floatingFunctions: [String]?
    var floatingTransparency: Int?
    var floatingButtonsTransparency: Int?
    var dismissedUpdate: String?
    private var shortcuts: [Shortcut]?
    private var snippets: [Snippet]?
    /// The strip's order before the strip held any library key; read only to build the strip of a record that has none (INPUT-74).
    private var groupOrder: [[String]]?
    /// The strip's keys in order, as library ids (INPUT-109); absent means the strip an older record showed.
    private var strip: [String]?
    private var _blockSelection: Bool?
    private var _shortcutRows: Int?
    private var _typingSize: Int?
    private var _restoreOverview: Bool?
    private var _confirmInterrupt: Bool?
    private var _scrollSensitivity: Double?
    private var _scrollInertia: Int?
    private var _desktopCursorSize: Double?
    private var _desktopPanSensitivity: Double?
    private var _desktopPinchSensitivity: Double?

    private enum CodingKeys: String, CodingKey {
        case shortcuts, snippets, groupOrder, strip, _blockSelection = "blockSelection", floatingPosition, joystickPosition, lastShortcut, floatingFunctions, floatingTransparency, floatingButtonsTransparency, dismissedUpdate
        case _shortcutRows = "shortcutRows", _typingSize = "typingSize", _restoreOverview = "restoreOverview"
        case _confirmInterrupt = "confirmInterrupt", _scrollSensitivity = "scrollSensitivity", _scrollInertia = "scrollInertia"
        case _desktopCursorSize = "desktopCursorSize", _desktopPanSensitivity = "desktopPanSensitivity", _desktopPinchSensitivity = "desktopPinchSensitivity"
    }

    // MARK: Values

    static let functionDefaults = ["zoom", "recent", "paste", "keyboard", "selection"]

    var shortcutRows: Int {
        get { [1, 2, 3].contains(_shortcutRows ?? 2) ? _shortcutRows ?? 2 : 2 }
        set { _shortcutRows = newValue }
    }
    var typingSize: Int {
        get { min(max(_typingSize ?? 12, 10), 22) }
        set { _typingSize = newValue }
    }
    /// Block text selection, on by default; off gives the system's own text selection (TERM-99).
    var blockSelection: Bool {
        get { _blockSelection ?? true }
        set { _blockSelection = newValue }
    }
    var restoreOverview: Bool {
        get { _restoreOverview ?? true }
        set { _restoreOverview = newValue }
    }
    var confirmInterrupt: Bool {
        get { _confirmInterrupt ?? false }
        set { _confirmInterrupt = newValue }
    }
    var scrollSensitivity: Double {
        get { min(max(_scrollSensitivity ?? 0.5, 0.5), 4) }
        set { _scrollSensitivity = newValue }
    }
    var scrollInertia: Int {
        get { min(max(_scrollInertia ?? 50, 0), 100) }
        set { _scrollInertia = newValue }
    }
    /// Remote Desktop: the pointer arrow's width in points, and how far a drag or pinch moves it (navigation.md NAV-102).
    var desktopCursorSize: Double {
        get { min(max(_desktopCursorSize ?? 12, 6), 36) }
        set { _desktopCursorSize = newValue }
    }
    var desktopPanSensitivity: Double {
        get { min(max(_desktopPanSensitivity ?? 1.3, 0.25), 3) }
        set { _desktopPanSensitivity = newValue }
    }
    var desktopPinchSensitivity: Double {
        get { min(max(_desktopPinchSensitivity ?? 1, 0.25), 3) }
        set { _desktopPinchSensitivity = newValue }
    }

    private static func percent(_ value: Int?) -> Int { min(max(value ?? 0, 0), 70) }

    /// The handle and joystick opacity, `1 − n/100` (FLOAT-67).
    var handleOpacity: Double { 1 - Double(Self.percent(floatingTransparency)) / 100 }

    /// The pills and wings opacity; with only the older shared value saved, it starts equal to it (NAV-103).
    var buttonsOpacity: Double { 1 - Double(Self.percent(floatingButtonsTransparency ?? floatingTransparency)) / 100 }

    /// Every custom shortcut, older snippets included as text shortcuts that keep their ids, which floating slots name (FLOAT-64).
    var customShortcuts: [Shortcut] {
        (shortcuts ?? []) + (snippets ?? []).map { Shortcut(id: $0.id, name: $0.name, content: .text($0.text, pressEnter: false)) }
    }

    /// The strip's library ids in order.
    var stripIds: [String] {
        strip ?? ShortcutKeys.order(saved: groupOrder).flatMap { ShortcutKeys.defaults[$0] }.map { ShortcutKeys.Key($0).id }
            + customShortcuts.map(ShortcutKeys.Key.init(shortcut:)).filter { $0.key != nil }.map(\.id)
    }

    /// The five slot actions, with saved lists from older versions migrated (FLOAT-66).
    var floatingFunctionList: [String] {
        guard var list = floatingFunctions else { return Self.functionDefaults }
        let renamed = ["overview": "zoom", "copy": "paste", "frequent": "recent", "scratchpad": "selection"]
        list = list.map { renamed[$0] ?? $0 }
        if list.count == 3 { list.append("keyboard") }
        if list.count == 4 { list.append("selection") }
        return Array(list.prefix(5))
    }
}

// MARK: Editing shortcuts and arranging the strip (input.md INPUT-66 to INPUT-70, INPUT-109)

extension Customizations {
    enum EditError: LocalizedError {
        case incomplete, badKey

        var errorDescription: String? {
            switch self {
            case .incomplete: "Name and content are required."
            case .badKey: "Use a key or chord such as Enter, Ctrl-C, Alt-Enter, Cmd-Left, or a single character."
            }
        }
    }

    private static func milliseconds(_ date: Date) -> String { String(Int((date.timeIntervalSince1970 * 1000).rounded())) }

    /// Adds a shortcut (`id` nil) at the end of the library and the strip, or replaces one. The name is trimmed to 32 characters and a key
    /// to 40; text is kept exactly as typed but must hold something besides whitespace.
    mutating func saveShortcut(id: String?, name: String, content: Shortcut.Content, now: Date = Date()) throws {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
        let content: Shortcut.Content = switch content {
        case .key(let key): .key(String(key.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)))
        case .text: content
        }
        switch content {
        case .key(let key):
            guard !name.isEmpty, !key.isEmpty else { throw EditError.incomplete }
            guard ShortcutKeys.isValid(key) else { throw EditError.badKey }
        case .text(let text, _):
            guard !name.isEmpty, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw EditError.incomplete }
        }
        let placed = stripIds
        var list = customShortcuts
        if let id, let index = list.firstIndex(where: { $0.id == id }) {
            list[index] = Shortcut(id: id, name: name, content: content)
            strip = placed
        } else {
            let added = Shortcut(id: Self.milliseconds(now), name: name, content: content)
            list.append(added)
            strip = placed + [ShortcutKeys.Key(shortcut: added).id]
        }
        shortcuts = list
        snippets = nil
    }

    mutating func deleteShortcut(id: String) {
        strip = stripIds.filter { $0 != ShortcutKeys.Key.customId(id) }
        shortcuts = customShortcuts.filter { $0.id != id }
        snippets = nil
    }

    /// Puts a library key on the strip at `index`, moving it there when it is already on it.
    mutating func place(_ id: String, at index: Int) {
        var ids = stripIds
        if let from = ids.firstIndex(of: id) {
            ids.remove(at: from)
            ids.insert(id, at: min(from < index ? index - 1 : index, ids.count))
        } else {
            ids.insert(id, at: min(index, ids.count))
        }
        strip = ids
    }

    /// Takes a key off the strip; it stays in the library.
    mutating func unplace(_ id: String) { strip = stripIds.filter { $0 != id } }
}
