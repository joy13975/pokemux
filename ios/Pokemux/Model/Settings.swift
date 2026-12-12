import SwiftUI

/// The one owner of the device's customization record: every change saves at once and applies live (navigation.md NAV-100).
@MainActor
final class Settings: ObservableObject {
    @Published private(set) var record: Customizations
    private var saved: SavedData<Customizations>
    /// Where a failed save is reported; the change stays applied until the app closes.
    var onProblem: ((String) -> Void)? {
        get { saved.onProblem }
        set { saved.onProblem = newValue }
    }
    /// Set when the saved customizations could not be read and were set aside.
    let startupProblem: String?

    init(defaults: UserDefaults) {
        let store = SavedData<Customizations>(key: Customizations.defaultsKey, name: "customizations", defaults: defaults)
        let loaded = store.load()
        saved = store
        record = loaded.value ?? Customizations()
        startupProblem = loaded.problem
    }

    func update(_ change: (inout Customizations) -> Void) {
        var next = record
        change(&next)
        guard next != record else { return }
        record = next
        saved.save(next)
    }
}
