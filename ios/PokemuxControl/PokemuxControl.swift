import SwiftUI
import WidgetKit

/// A Lock Screen widget that opens Pokemux. It holds no connection and no data: the app opens on the tab it left.
@main
struct PokemuxWidgets: WidgetBundle {
    var body: some Widget { OpenPokemuxWidget() }
}

private struct Entry: TimelineEntry { let date = Date() }

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry() }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) { completion(Timeline(entries: [Entry()], policy: .never)) }
}

struct OpenPokemuxWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OpenPokemuxWidget", provider: Provider()) { _ in
            Image("PocketMark")
                .resizable()
                .scaledToFit()
                .padding(6)
                .widgetURL(URL(string: "pokemux://open"))
                .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        }
        .configurationDisplayName("Open Pokemux")
        .description("Opens Pokemux.")
        .supportedFamilies([.accessoryCircular])
    }
}
