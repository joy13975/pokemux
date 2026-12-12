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
/// only its background runs under them, so no control is ever behind the island, clock or battery. In portrait on a phone the two buttons
/// are hidden and the edge pulls open the drawers (navigation.md NAV-4).
struct TopBar: View {
    @ObservedObject var model: AppModel
    var openSidebar: () -> Void
    @Environment(\.horizontalSizeClass) private var horizontal
    @Environment(\.verticalSizeClass) private var vertical

    private var showsButtons: Bool { !(horizontal == .compact && vertical == .regular) }

    var body: some View {
        HStack(spacing: 0) {
            if showsButtons {
                Button(action: openSidebar) { Image(systemName: "sidebar.left") }
                    .buttonStyle(IconButtonStyle())
                    .accessibilityLabel("Open sidebar")
            }
            TabStrip(model: model)
            if let session = model.activeSession, session.surface == model.surfaceId {
                TerminalProgress(session: session)
            }
            if showsButtons {
                Button { withAnimation(Motion.settle) { model.openDrawer(.right) } } label: { Image(systemName: "ellipsis") }
                    .buttonStyle(IconButtonStyle())
                    .accessibilityLabel("App menu")
            }
        }
        .frame(minHeight: 46)
        .background(alignment: .bottom) {
            Theme.chrome.overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
                .ignoresSafeArea(edges: [.top, .horizontal])
        }
    }
}

private struct TerminalProgress: View {
    @ObservedObject var session: TerminalSession
    @State private var visible = false

    var body: some View {
        let pending = session.updating && !session.lost
        Color.clear.frame(width: 0, height: 0)
            .task(id: pending) {
                visible = false
                guard pending else { return }
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                visible = true
            }
        if visible && pending {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small).tint(Theme.blue)
                Text("Updating…").font(.system(size: 11)).foregroundStyle(Theme.muted)
                    .accessibilityLabel("Updating terminal")
            }
            .padding(.horizontal, 12)
        }
    }
}

/// A tab label of more than 24 characters is cut to its first 24 and an ellipsis (NAV-62).
func tabLabel(_ title: String) -> String {
    let name = title.isEmpty ? "Terminal" : title
    let characters = Array(name.unicodeScalars)
    return characters.count > 24 ? String(String.UnicodeScalarView(characters.prefix(24))) + "…" : name
}

/// `.panetabs` / `.surfacetab`: rectangular tabs with a hairline border; the active one is paper-colored with a 2 pt blue underline.
/// A double tap renames a tab; holding it 550 ms opens its actions on release instead of selecting it; lifting it (the system holds a tab
/// about half a second) and dragging moves it within its pane (NAV-71 to NAV-74). The system's drag and drop keeps the strip scrolling.
struct TabStrip: View {
    @ObservedObject var model: AppModel
    @State private var dragSource: String?
    @State private var drop: TabDrop.Drop?
    @State private var widths = [String: CGFloat]()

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

    private func paneId(of tab: String) -> String? {
        model.workspace?.panes.first { $0.surfaces.contains { $0.id == tab } }?.id
    }

    private func tabButton(_ tab: TreeSurface) -> some View {
        let selected = tab.id == model.surfaceId
        let shape = UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5)
        let unread = model.workspaceId.map { model.hasUnread(tab: tab.id, in: $0) } ?? false
        let isTarget = drop?.reference == tab.id
        return HStack(spacing: 6) {
            Text(tabLabel(tab.title)).lineLimit(1)
            if unread { Circle().fill(Theme.amber).frame(width: 6, height: 6).accessibilityLabel("Unread notification") }
        }
        .font(.system(size: 11, weight: selected ? .semibold : .regular))
        .foregroundStyle(selected ? Theme.ink : Theme.muted)
        .padding(.horizontal, 12)
        .frame(minHeight: 45)
        .background(selected ? Theme.paper : Theme.chrome, in: shape)
        .overlay(shape.stroke(Theme.line, lineWidth: 1))
        .overlay(alignment: .bottom) { Rectangle().fill(selected ? Theme.blue : .clear).frame(height: 2) }
        // The drop target shows a 3 pt blue bar on the inner edge the tab will land beside (STYLE-53).
        .overlay(alignment: drop?.after == true ? .trailing : .leading) { if isTarget { Theme.blue.frame(width: 3) } }
        .contentShape(Rectangle())
        .id(tab.id)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { widths[tab.id] = $0 }
        .accessibilityElement().accessibilityLabel(tab.title.isEmpty ? "Terminal" : tab.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.surfaceId = tab.id }
        .onTapGesture(count: 2) { if let workspace = model.workspaceId { model.startRename(tab: tab, workspace: workspace) } }
        .onTapGesture { model.surfaceId = tab.id }
        // Holding a tab shows its actions; dragging it lifts it for a reorder (NAV-72 to NAV-77).
        .contextMenu { tabMenu(tab) }
        .onDrag {
            dragSource = tab.id
            return NSItemProvider(object: "pokemux-tab:\(tab.id)" as NSString)
        }
        .onDrop(of: [.plainText], delegate: TabDropDelegate(model: model, drop: $drop, source: dragSource, paneOf: paneId(of:), target: tab.id, width: widths[tab.id] ?? 0))
    }

}

extension TabStrip {
    /// A tab's actions: rename, move within its pane, close (NAV-75 to NAV-77); moving and closing need a connection.
    @ViewBuilder func tabMenu(_ tab: TreeSurface) -> some View {
        if let workspace = model.workspaceId,
           let pane = model.workspace?.panes.first(where: { $0.surfaces.contains { $0.id == tab.id } }),
           let index = pane.surfaces.firstIndex(where: { $0.id == tab.id }) {
            Button("Rename") { model.startRename(tab: tab, workspace: workspace) }
            Button("Move left") { Task { await model.dropTab(tab.id, on: .init(reference: pane.surfaces[index - 1].id, after: false)) } }
                .disabled(index == 0 || !model.connected)
            Button("Move right") { Task { await model.dropTab(tab.id, on: .init(reference: pane.surfaces[index + 1].id, after: true)) } }
                .disabled(index == pane.surfaces.count - 1 || !model.connected)
            Button("Close tab", role: .destructive) {
                Task { do { try await model.close(tab: tab.id, workspace: workspace) } catch { model.toast(error.localizedDescription) } }
            }
            .disabled(!model.connected)
        }
    }
}

/// A dragged tab over another tab of its own pane: after it past its midpoint and before it otherwise; released, it asks cmux to reorder
/// (navigation.md NAV-73, NAV-74).
private struct TabDropDelegate: DropDelegate {
    let model: AppModel
    @Binding var drop: TabDrop.Drop?
    let source: String?
    let paneOf: (String) -> String?
    let target: String
    let width: CGFloat

    private func landing(_ info: DropInfo) -> TabDrop.Drop? {
        guard let source, source != target, let pane = paneOf(source), pane == paneOf(target) else { return nil }
        return TabDrop.Drop(reference: target, after: info.location.x > width / 2)
    }

    func validateDrop(info: DropInfo) -> Bool { model.connected && landing(info) != nil }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        drop = landing(info)
        return drop == nil ? DropProposal(operation: .forbidden) : DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { drop = nil }

    func performDrop(info: DropInfo) -> Bool {
        defer { drop = nil }
        guard let source, let landing = landing(info) else { return false }
        Task { await model.dropTab(source, on: landing) }
        return true
    }
}
