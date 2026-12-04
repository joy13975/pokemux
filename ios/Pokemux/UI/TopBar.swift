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

/// A tab label of more than 24 characters is cut to its first 24 and an ellipsis (NAV-62).
func tabLabel(_ title: String) -> String {
    let name = title.isEmpty ? "Terminal" : title
    let characters = Array(name.unicodeScalars)
    return characters.count > 24 ? String(String.UnicodeScalarView(characters.prefix(24))) + "…" : name
}

/// `.panetabs` / `.surfacetab`: rectangular tabs with a hairline border; the active one is paper-colored with a 2 pt blue underline.
/// A double tap renames a tab; holding it 550 ms opens its actions on release instead of selecting it; holding 350 ms and dragging
/// sideways moves it within its pane (NAV-71 to NAV-74).
struct TabStrip: View {
    @ObservedObject var model: AppModel
    @State private var pressStart: Date?
    @State private var dragging: String?
    @State private var drop: TabDrop.Drop?
    @State private var slots = [String: TabDrop.Slot]()

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 1) {
                    ForEach(model.tabs) { tab in tabButton(tab) }
                }
                .coordinateSpace(name: "tabs")
            }
            .scrollDisabled(dragging != nil)
            .onChange(of: model.surfaceId) { _, id in if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } } }
        }
    }

    private func paneId(of tab: String) -> String {
        model.workspace?.panes.first { $0.surfaces.contains { $0.id == tab } }?.id ?? ""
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
        .opacity(dragging == tab.id ? 0.45 : 1)
        .contentShape(Rectangle())
        .id(tab.id)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("tabs")) } action: { frame in
            slots[tab.id] = TabDrop.Slot(id: tab.id, pane: paneId(of: tab.id), minX: frame.minX, maxX: frame.maxX)
        }
        .accessibilityElement().accessibilityLabel(tab.title.isEmpty ? "Terminal" : tab.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.surfaceId = tab.id }
        .onTapGesture(count: 2) { if let workspace = model.workspaceId { model.startRename(tab: tab, workspace: workspace) } }
        .onTapGesture { if heldLongEnough == false { model.surfaceId = tab.id } }
        .simultaneousGesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in if pressStart == nil { pressStart = Date() } }
            .onEnded { value in
                let held = pressStart.map { Date().timeIntervalSince($0) >= 0.55 } ?? false
                if held, dragging == nil, hypot(value.translation.width, value.translation.height) < 8, let workspace = model.workspaceId {
                    model.dialog = .tabActions(workspace: workspace, surface: tab.id)
                }
                DispatchQueue.main.async { pressStart = nil }
            })
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.35, maximumDistance: 8)
            .sequenced(before: DragGesture(minimumDistance: 8, coordinateSpace: .named("tabs")))
            .onChanged { state in
                guard case .second(true, let drag?) = state, abs(drag.translation.width) > abs(drag.translation.height) || dragging != nil else { return }
                dragging = tab.id
                drop = TabDrop.target(source: tab.id, finger: drag.location.x, slots: Array(slots.values))
            }
            .onEnded { state in
                defer { dragging = nil; drop = nil }
                guard case .second(true, let drag?) = state, let landing = TabDrop.target(source: tab.id, finger: drag.location.x, slots: Array(slots.values)) else { return }
                Task { await model.dropTab(tab.id, on: landing) }
            })
    }

    /// The press that is ending was a hold, which opens the actions rather than selecting.
    private var heldLongEnough: Bool? { pressStart.map { Date().timeIntervalSince($0) >= 0.55 } }
}
