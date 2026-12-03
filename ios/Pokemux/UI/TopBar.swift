import SwiftUI

struct BarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Theme.ink)
            .frame(width: 40, height: 40)
            .background(configuration.isPressed ? Theme.raised : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
    }
}

/// The chrome row. It sits below the status bar and Dynamic Island because the root layout respects safe areas;
/// only its background runs under them, so no control is ever behind the island, clock or battery.
struct TopBar: View {
    @ObservedObject var model: AppModel
    var openSidebar: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button(action: openSidebar) { Image(systemName: "sidebar.left") }
                .buttonStyle(BarButtonStyle())
                .accessibilityLabel("Workspaces")
            TabStrip(model: model)
            Button { Task { await model.newTab() } } label: { Image(systemName: "plus") }
                .buttonStyle(BarButtonStyle())
                .accessibilityLabel("New tab")
            Menu {
                Button("Sign out", role: .destructive) { Task { await model.logout() } }
            } label: { Image(systemName: "ellipsis") }
                .buttonStyle(BarButtonStyle())
                .accessibilityLabel("Menu")
        }
        .padding(.horizontal, 4)
        .frame(height: 44)
        .background(alignment: .bottom) {
            Theme.chrome.overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
                .ignoresSafeArea(edges: [.top, .horizontal])
        }
    }
}

struct TabStrip: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(model.tabs) { tab in
                        let selected = tab.id == model.surfaceId
                        Button { model.surfaceId = tab.id } label: {
                            HStack(spacing: 5) {
                                Text(tab.title.isEmpty ? "Terminal" : tab.title).lineLimit(1)
                                if let workspace = model.workspaceId, model.hasUnread(workspace: workspace, surface: tab.id) {
                                    Circle().fill(Theme.accent).frame(width: 6, height: 6)
                                }
                            }
                            .font(.system(size: 14, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Theme.ink : Theme.muted)
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(selected ? Theme.raised : .clear, in: Capsule())
                        }
                        .id(tab.id)
                    }
                }
                .padding(.horizontal, 2)
            }
            .onChange(of: model.surfaceId) { _, id in if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } } }
        }
    }
}
