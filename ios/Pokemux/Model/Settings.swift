import SwiftUI

/// The one owner of the device's customization record: every change saves at once and applies live (navigation.md NAV-100).
@MainActor
final class Settings: ObservableObject {
    @Published private(set) var record = Customizations.load()

    func update(_ change: (inout Customizations) -> Void) {
        var next = record
        change(&next)
        guard next != record else { return }
        record = next
        next.save()
    }
}
