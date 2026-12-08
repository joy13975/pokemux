import Foundation

/// One value kept as JSON on the device. A failure never stops the app: unreadable bytes are set aside under another key and a failed save leaves the last good one; both go to `onProblem`.
struct SavedData<Value: Codable> {
    let key: String
    /// What the user calls the data, for the message.
    let name: String
    let defaults: UserDefaults
    var onProblem: ((String) -> Void)?
    private var saveFailing = false

    init(key: String, name: String, defaults: UserDefaults = .standard) {
        self.key = key
        self.name = name
        self.defaults = defaults
    }

    static func asideKey(_ key: String) -> String { key + ".unreadable" }

    /// The saved value, nil when none is saved or its bytes cannot be read; then the bytes move to `asideKey` and `problem` says so.
    func load() -> (value: Value?, problem: String?) {
        guard let data = defaults.data(forKey: key) else { return (nil, nil) }
        do { return (try JSONDecoder().decode(Value.self, from: data), nil) }
        catch {
            defaults.set(data, forKey: Self.asideKey(key))
            defaults.removeObject(forKey: key)
            return (nil, "Saved \(name) could not be read and were set aside, so the app started without them: \(error.localizedDescription)")
        }
    }

    /// Reports a failure once, until a save works again.
    mutating func save(_ value: Value) {
        do {
            defaults.set(try JSONEncoder().encode(value), forKey: key)
            saveFailing = false
        } catch {
            guard !saveFailing else { return }
            saveFailing = true
            onProblem?("Could not save \(name); the changes stay in the app until it closes: \(error.localizedDescription)")
        }
    }
}
