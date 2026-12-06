import AppIntents
import SwiftUI
import WidgetKit

/// A Lock Screen or Control Center button that opens Pokemux. It holds no connection and no data: the app opens on the tab it left.
@main
struct PokemuxControls: WidgetBundle {
    var body: some Widget { OpenPokemuxControl() }
}

struct OpenPokemuxControl: ControlWidget {
    static let kind = "OpenPokemux"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: OpenPokemuxIntent()) {
                Label("Pokemux", systemImage: "terminal")
            }
        }
        .displayName("Open Pokemux")
        .description("Opens Pokemux.")
    }
}

struct OpenPokemuxIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Pokemux"
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult { .result() }
}
