import Foundation

/// The device's one customization record, with the web client's field names and shapes (floating.md FLOAT-70, FLOAT-71, input.md INPUT-72,
/// navigation.md NAV-102). Absent fields mean defaults; the accessors below apply the defaults and ranges.
struct Customizations: Codable, Equatable {
    static let defaultsKey = "cmux-pocket-customizations"

    var floatingPosition: [Double]?
    var joystickPosition: [Double]?
    var lastShortcut: String?
    var floatingFunctions: [String]?
    var floatingTransparency: Int?
    var floatingButtonsTransparency: Int?
    var dismissedUpdate: String?
    private var _blockSelection: Bool?
    private var _shortcutRows: Int?
    private var _typingSize: Int?
    private var _restoreOverview: Bool?
    private var _confirmInterrupt: Bool?
    private var _scrollSensitivity: Double?
    private var _scrollInertia: Int?

    private enum CodingKeys: String, CodingKey {
        case _blockSelection = "blockSelection", floatingPosition, joystickPosition, lastShortcut, floatingFunctions, floatingTransparency, floatingButtonsTransparency, dismissedUpdate
        case _shortcutRows = "shortcutRows", _typingSize = "typingSize", _restoreOverview = "restoreOverview"
        case _confirmInterrupt = "confirmInterrupt", _scrollSensitivity = "scrollSensitivity", _scrollInertia = "scrollInertia"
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
        get { min(max(_scrollSensitivity ?? 2, 0.5), 4) }
        set { _scrollSensitivity = newValue }
    }
    var scrollInertia: Int {
        get { min(max(_scrollInertia ?? 50, 0), 100) }
        set { _scrollInertia = newValue }
    }

    private static func percent(_ value: Int?) -> Int { min(max(value ?? 0, 0), 70) }

    /// The handle and joystick opacity, `1 − n/100` (FLOAT-67).
    var handleOpacity: Double { 1 - Double(Self.percent(floatingTransparency)) / 100 }

    /// The pills and wings opacity; with only the older shared value saved, it starts equal to it (NAV-103).
    var buttonsOpacity: Double { 1 - Double(Self.percent(floatingButtonsTransparency ?? floatingTransparency)) / 100 }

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
