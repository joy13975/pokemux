import Foundation

/// The device's one customization record, with the web client's field names and shapes (floating.md FLOAT-70, FLOAT-71). Absent fields mean defaults.
struct Customizations: Codable, Equatable {
    static let defaultsKey = "cmux-pocket-customizations"

    var floatingPosition: [Double]?
    var joystickPosition: [Double]?
    var lastShortcut: String?

    static func load() -> Customizations {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey) else { return Customizations() }
        do { return try JSONDecoder().decode(Customizations.self, from: data) }
        catch { fatalError("Saved customizations are unreadable: \(error)") }
    }

    func save() {
        do { UserDefaults.standard.set(try JSONEncoder().encode(self), forKey: Self.defaultsKey) }
        catch { fatalError("Could not save customizations: \(error)") }
    }
}
