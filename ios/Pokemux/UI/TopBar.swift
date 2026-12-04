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
                Button { withAnimation(.easeOut(duration: 0.2)) { model.openDrawer(.right) } } label: { Image(systemName: "ellipsis") }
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
/// A double tap renames a tab; holding it 550 ms opens its actions on release instead of selecting it (NAV-71, NAV-72).
struct TabStrip: View {
    @ObservedObject var model: AppModel
    @State private var pressStart: Date?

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
        let unread = model.workspaceId.map { model.hasUnread(tab: tab.id, in: $0) } ?? false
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
        .contentShape(Rectangle())
        .id(tab.id)
        .accessibilityElement().accessibilityLabel(tab.title.isEmpty ? "Terminal" : tab.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.surfaceId = tab.id }
        .onTapGesture(count: 2) { if let workspace = model.workspaceId { model.startRename(tab: tab, workspace: workspace) } }
        .onTapGesture { if heldLongEnough == false { model.surfaceId = tab.id } }
        .simultaneousGesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in if pressStart == nil { pressStart = Date() } }
            .onEnded { value in
                let held = pressStart.map { Date().timeIntervalSince($0) >= 0.55 } ?? false
                if held, hypot(value.translation.width, value.translation.height) < 8, let workspace = model.workspaceId {
                    model.dialog = .tabActions(workspace: workspace, surface: tab.id)
                }
                DispatchQueue.main.async { pressStart = nil }
            })
    }

    /// The press that is ending was a hold, which opens the actions rather than selecting.
    private var heldLongEnough: Bool? { pressStart.map { Date().timeIntervalSince($0) >= 0.55 } }
}
