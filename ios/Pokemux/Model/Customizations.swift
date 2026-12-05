import Foundation

/// The device's one customization record, with the web client's field names and shapes (floating.md FLOAT-70, FLOAT-71, input.md INPUT-72,
/// navigation.md NAV-102). Absent fields mean defaults; the accessors below apply the defaults and ranges.
struct Customizations: Codable, Equatable {
    static let defaultsKey = "cmux-pocket-customizations"

    /// A custom shortcut: a name and the key or chord it sends. New ids are the creation time in milliseconds (INPUT-72).
    struct Shortcut: Codable, Equatable, Identifiable { var id: String; var name: String; var key: String }
    struct Snippet: Codable, Equatable, Identifiable { var id: String; var name: String; var text: String }

    var floatingPosition: [Double]?
    var joystickPosition: [Double]?
    var lastShortcut: String?
    var floatingFunctions: [String]?
    var floatingTransparency: Int?
    var floatingButtonsTransparency: Int?
    var dismissedUpdate: String?
    var shortcuts: [Shortcut]?
    var snippets: [Snippet]?
    var groupOrder: [[String]]?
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
        case shortcuts, snippets, groupOrder, _blockSelection = "blockSelection", floatingPosition, joystickPosition, lastShortcut, floatingFunctions, floatingTransparency, floatingButtonsTransparency, dismissedUpdate
        case _shortcutRows = "shortcutRows", _typingSize = "typingSize", _restoreOverview = "restoreOverview"
        case _confirmInterrupt = "confirmInterrupt", _scrollSensitivity = "scrollSensitivity", _scrollInertia = "scrollInertia"
        case _desktopCursorSize = "desktopCursorSize", _desktopPanSensitivity = "desktopPanSensitivity", _desktopPinchSensitivity = "desktopPinchSensitivity"
    }

    static func load() -> Customizations {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey) else { return Customizations() }
        do { return try JSONDecoder().decode(Customizations.self, from: data) }
        catch { fatalError("Saved customizations are unreadable: \(error)") }
    }

    func save() {
        do { UserDefaults.standard.set(try JSONEncoder().encode(self), forKey: Self.defaultsKey) }
        catch { fatalError("Could not save customizations: \(error)") }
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

    var customShortcuts: [Shortcut] { shortcuts ?? [] }
    var customSnippets: [Snippet] { snippets ?? [] }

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

// MARK: Editing shortcuts, snippets and the strip's group order (input.md INPUT-64 to INPUT-70)

extension Customizations {
    enum EditError: LocalizedError {
        case incomplete, badKey, tooMany

        var errorDescription: String? {
            switch self {
            case .incomplete: "Name and content are required."
            case .badKey: "Use a key or chord such as Enter, Ctrl-C, Alt-Enter, Cmd-Left, or a single character."
            case .tooMany: "The custom group allows up to 10 shortcuts."
            }
        }
    }

    private static func milliseconds(_ date: Date) -> String { String(Int((date.timeIntervalSince1970 * 1000).rounded())) }

    /// Adds a shortcut (`id` nil) or replaces one, trimming the name to 32 characters and the key to 40.
    mutating func saveShortcut(id: String?, name: String, key: String, now: Date = Date()) throws {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32)), key = String(key.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !name.isEmpty, !key.isEmpty else { throw EditError.incomplete }
        guard ShortcutKeys.isValid(key) else { throw EditError.badKey }
        var list = customShortcuts
        if let id, let index = list.firstIndex(where: { $0.id == id }) {
            list[index] = Shortcut(id: id, name: name, key: key)
        } else {
            guard list.count < 10 else { throw EditError.tooMany }
            list.append(Shortcut(id: Self.milliseconds(now), name: name, key: key))
        }
        shortcuts = list
    }

    mutating func deleteShortcut(id: String) { shortcuts = customShortcuts.filter { $0.id != id } }

    /// A snippet's text is kept exactly as typed, but it must hold something besides whitespace.
    mutating func saveSnippet(id: String?, name: String, text: String, now: Date = Date()) throws {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
        guard !name.isEmpty, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw EditError.incomplete }
        var list = customSnippets
        if let id, let index = list.firstIndex(where: { $0.id == id }) { list[index] = Snippet(id: id, name: name, text: text) }
        else { list.append(Snippet(id: Self.milliseconds(now), name: name, text: text)) }
        snippets = list
    }

    mutating func deleteSnippet(id: String) { snippets = customSnippets.filter { $0.id != id } }

    /// The default groups in their current order, as arrays of key names (what `groupOrder` saves).
    var stripGroups: [[String]] { ShortcutKeys.order(saved: groupOrder).map { ShortcutKeys.defaults[$0] } }

    /// Moves a strip group up or down one place and saves the whole order.
    mutating func moveGroup(at index: Int, by step: Int) {
        var groups = stripGroups
        guard groups.indices.contains(index), groups.indices.contains(index + step) else { return }
        groups.swapAt(index, index + step)
        groupOrder = groups
    }
}
