import SwiftUI

/// `.iconbtn`: 44 pt square, 8 pt corners, raised background while pressed.
struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17))
            .foregroundStyle(Theme.ink)
            .frame(width: 44, height: 44)
            .background(configuration.isPressed ? Theme.raised : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
    }
}

/// `.workspacehead`: 46 pt, hairline underneath. It sits below the status bar and Dynamic Island because the root layout respects safe areas;
/// only its background runs under them, so no control is ever behind the island, clock or battery.
struct TopBar: View {
    @ObservedObject var model: AppModel
    var openSidebar: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: openSidebar) { Image(systemName: "sidebar.left") }
                .buttonStyle(IconButtonStyle())
                .accessibilityLabel("Workspaces")
            TabStrip(model: model)
            Menu {
                Button("New tab") { Task { await model.newTab() } }
                Button("Sign out", role: .destructive) { Task { await model.logout() } }
            } label: { Image(systemName: "ellipsis") }
                .buttonStyle(IconButtonStyle())
                .accessibilityLabel("Menu")
        }
        .frame(minHeight: 46)
        .background(alignment: .bottom) {
            Theme.chrome.overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
                .ignoresSafeArea(edges: [.top, .horizontal])
        }
    }
}

/// `.panetabs` / `.surfacetab`: rectangular tabs with a hairline border; the active one is paper-colored with a 2 pt blue underline.
struct TabStrip: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 1) {
                    ForEach(model.tabs) { tab in tabButton(tab) }
                }
            }
            .onChange(of: model.surfaceId) { _, id in if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } } }
        }
    }

    private func tabButton(_ tab: TreeSurface) -> some View {
        let selected = tab.id == model.surfaceId
        let shape = UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5)
        return Button { model.surfaceId = tab.id } label: {
            HStack(spacing: 6) {
                Text(tab.title.isEmpty ? "Terminal" : tab.title).lineLimit(1)
                if let workspace = model.workspaceId, model.hasUnread(workspace: workspace, surface: tab.id) {
                    Circle().fill(Theme.green).frame(width: 6, height: 6)
                }
            }
            .font(.system(size: 11, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? Theme.ink : Theme.muted)
            .padding(.horizontal, 12)
            .frame(minHeight: 45)
            .background(selected ? Theme.paper : Theme.chrome, in: shape)
            .overlay(shape.stroke(Theme.line, lineWidth: 1))
            .overlay(alignment: .bottom) { Rectangle().fill(selected ? Theme.blue : .clear).frame(height: 2) }
        }
        .id(tab.id)
    }
}
