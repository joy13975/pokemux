import SwiftUI

/// `#sidebar`: brand bar, window picker, search, grouped workspaces, footer (navigation.md "Layout and opening the sidebar" to "Sidebar footer").
struct Sidebar: View {
    @ObservedObject var model: AppModel
    var close: () -> Void
    /// A workspace or group being dragged with the system's drag and drop (which keeps the list scrolling), and where it would land
    /// (navigation.md NAV-45 to NAV-55). The finger's position decides the target through the drop delegates below.
    @State private var dragSource: (id: String, group: Bool)?
    @State private var hover: WorkspaceDrop.Target?
    @State private var rowHeights = [String: CGFloat]()

    var body: some View {
        VStack(spacing: 0) {
            brandBar
            windowSelect
            searchBar
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(entries) { entry in
                        switch entry {
                        case .workspace(let row): workspaceRow(row)
                        case .group(let block): groupBlock(block)
                        }
                    }
                    // Blank space below the list is a drop place too: ungroup and move to the end.
                    Color.clear.frame(height: 80)
                        .overlay(alignment: .top) { if hover == .blank, droppedPin != nil { dropLine(.top) } }
                        .onDrop(of: [.plainText], delegate: WorkspaceDropDelegate(model: model, hover: $hover) { _ in .blank })
                }
                .padding(.horizontal, 8).padding(.bottom, 12)
            }
                        footer
        }
        .background(Theme.chrome.ignoresSafeArea())
        .overlay(alignment: .trailing) { Theme.line.frame(width: 1).ignoresSafeArea() }
        .accessibilityIdentifier("sidebar")
    }

    /// The pin a drop on the hovered spot would apply: set only where the drop crosses the line between pinned and unpinned entries.
    private var droppedPin: Bool? {
        guard let hover, let source = dragSource, let window = model.window else { return nil }
        return WorkspaceDrop.plan(source: source.id, moveGroup: source.group, target: hover, window: window)?.pinned
    }

    /// The insertion line, blue; a drop that also pins or unpins draws it amber with the pin or unpin icon at its end.
    private func dropLine(_ edge: VerticalEdge) -> some View {
        let pin = droppedPin
        return (pin == nil ? Theme.blue : Theme.amber).frame(height: 2)
            .overlay(alignment: .trailing) {
                if let pin {
                    WebIcon(name: pin ? .pin : .pinOff, size: 14, lineWidth: 1.9).foregroundStyle(Theme.amber)
                        .padding(3).background(Theme.chrome, in: Circle())
                        .offset(y: edge == .top ? -9 : 9).padding(.trailing, 6)
                        .accessibilityIdentifier(pin ? "drop-pins" : "drop-unpins")
                }
            }
    }

    private var entries: [SidebarLayout.Entry] {
        _ = model.screenRevision
        guard let window = model.window else { return [] }
        return SidebarLayout.entries(window: window, query: model.search, screenText: model.screenText(for:))
    }

    private var brandBar: some View {
        HStack {
            Button { model.dialog = .about } label: {
                HStack(spacing: 0) {
                    Image("BrandMark").resizable().frame(width: 26, height: 26).clipShape(RoundedRectangle(cornerRadius: 6))
                    Text("Pokemux").font(.system(size: 18, weight: .bold)).tracking(-0.7).foregroundStyle(Theme.ink).padding(.leading, 9)
                }
            }
            .buttonStyle(BrandButtonStyle()).accessibilityLabel("About Pokemux").accessibilityIdentifier("brand")
            // The dot is its own accessibility element beside the button, so the run it names stays readable; the mark is 26 wide.
            .overlay(alignment: .bottomLeading) { TestStatusDot(status: model.testStatus).padding(.leading, 16).allowsHitTesting(false) }
            Spacer()
            Button { model.showCreateChooser() } label: { Image(systemName: "plus") }
                .buttonStyle(IconButtonStyle()).accessibilityLabel("Create workspace or group")
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
    }

    private var windowSelect: some View {
        VStack(alignment: .leading, spacing: 8) {
            Menu {
                if model.windows.isEmpty { Button("Loading windows…") {}.disabled(true) }
                ForEach(Array(model.windows.enumerated()), id: \.element.id) { index, window in
                    Button("Window \(index + 1)") { model.select(window: window.id) }
                }
            } label: {
                HStack {
                    Text(model.windows.isEmpty ? "Loading windows…" : "Window \((model.windows.firstIndex { $0.id == model.window?.id } ?? 0) + 1)").font(.system(size: 16))
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 12))
                }
                .foregroundStyle(Theme.ink).padding(.horizontal, 10).frame(height: 44)
                .background(Theme.paper, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.line, lineWidth: 1))
            }
            HStack(spacing: 6) {
                Circle().fill(Theme.green).frame(width: 6, height: 6)
                Text("Tailscale").font(.system(size: 10)).foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 12)
    }

    @FocusState private var searchFocused: Bool

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 15)).foregroundStyle(Theme.ink)
            TextField("Find a workspace…", text: $model.search).font(.system(size: 16)).foregroundStyle(Theme.ink)
                .focused($searchFocused)
                .textInputAutocapitalization(.never).autocorrectionDisabled().frame(height: 44)
            if !model.search.isEmpty {
                Button { model.search = ""; searchFocused = true } label: { Image(systemName: "xmark") }
                    .buttonStyle(IconButtonStyle()).frame(width: 30).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 9)
        .background(Theme.paper, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(searchFocused ? Theme.blue : Theme.line, lineWidth: searchFocused ? 2 : 1))
        .padding(.horizontal, 16).padding(.bottom, 10)
    }

    private var footer: some View {
        HStack(spacing: 4) {
            footerButton("Inbox", icon: .inbox, badge: model.attentionCount) { model.dialog = .inbox }
            footerButton("Desktop", icon: .host) { model.openDesktop() }
            footerButton("Host", icon: .host) { model.dialog = .host }
            footerButton("Lock", icon: .lock) { Task { await model.logout() } }
        }
        .padding(8)
        .overlay(alignment: .top) { Theme.line.frame(height: 1) }
    }

    private func footerButton(_ title: String, icon: WebIcon.Name, badge: Int? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                WebIcon(name: icon, size: 17).foregroundStyle(Theme.muted)
                HStack(spacing: 5) {
                    Text(title).font(.system(size: 10)).foregroundStyle(Theme.muted)
                    if let badge { Text("\(badge)").font(.system(size: 9)).foregroundStyle(Theme.paper).padding(.horizontal, 5).padding(.vertical, 1).background(Theme.amber, in: Capsule()) }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48)
        }
        .accessibilityLabel(title)
    }

    // MARK: Groups and workspaces

    private var searching: Bool { !model.search.isEmpty }

    /// `.grouprow`: a disclosure, the group name (which selects the anchor) and a `+` that adds a workspace to the group.
    private func groupBlock(_ block: SidebarLayout.GroupBlock) -> some View {
        let expanded = searching || !model.collapsedGroups.contains(block.id)
        let anchorSelected = block.anchor?.id == model.workspaceId
        let shape = RoundedRectangle(cornerRadius: 7)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Button {
                    if model.collapsedGroups.contains(block.id) { model.collapsedGroups.remove(block.id) } else { model.collapsedGroups.insert(block.id) }
                } label: {
                    Text(expanded ? "⌄" : "›").font(.system(size: 15)).foregroundStyle(Theme.muted).frame(width: 32, height: 44)
                }
                .accessibilityLabel(expanded ? "Collapse \(block.group.name)" : "Expand \(block.group.name)")
                Button { if let target = block.selectionTarget { model.select(workspace: target.id); close() } } label: {
                    HStack(spacing: 7) {
                        Text(block.group.name).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(1)
                        if let anchor = block.anchor, model.needsAttention(anchor) { Circle().fill(Theme.amber).frame(width: 6, height: 6) }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityAddTraits(anchorSelected ? .isSelected : [])
                Button {
                    if let window = model.window { model.startNewWorkspace(window: window.id, group: block.group.id) }
                } label: { Image(systemName: "plus") }
                    .buttonStyle(IconButtonStyle()).disabled(!model.connected).opacity(model.connected ? 1 : 0.45)
                    .accessibilityLabel("Add workspace to \(block.group.name)")
            }
            .background(anchorSelected ? Theme.paper : .clear, in: shape)
            .overlay(anchorSelected ? shape.stroke(Theme.line, lineWidth: 1) : nil)
            .onDrag { beginDrag(block.anchor?.id, group: true) }
            .padding(.top, 8)
            if expanded { ForEach(block.members) { workspaceRow($0) } }
        }
        // A drop on the header or on blank space inside the block joins the group: a wash fill and a 1 pt blue outline inside.
        .background(hover == .group(block.id) && dragSource?.group == false ? Theme.wash : .clear, in: RoundedRectangle(cornerRadius: 7))
        .overlay(hover == .group(block.id) && dragSource?.group == false ? RoundedRectangle(cornerRadius: 7).inset(by: 1).stroke(Theme.blue, lineWidth: 1) : nil)
        .onDrop(of: [.plainText], delegate: WorkspaceDropDelegate(model: model, hover: $hover) { _ in .group(block.id) })
    }

    /// What a drag carries: the workspace, or a group's anchor with a group marker. The system holds a row about half a second before it lifts.
    private func beginDrag(_ id: String?, group: Bool) -> NSItemProvider {
        guard let id, model.connected else { return NSItemProvider() }
        dragSource = (id, group)
        return NSItemProvider(object: "\(group ? "pokemux-group" : "pokemux-workspace"):\(id)" as NSString)
    }

    /// `.workspacerow`: name with an unread dot, "Shell · N tabs" under it, and the `···` actions button; matching tabs follow while searching.
    private func workspaceRow(_ row: SidebarLayout.WorkspaceRow) -> some View {
        let workspace = row.workspace
        let selected = workspace.id == model.workspaceId
        let shape = RoundedRectangle(cornerRadius: 8)
        let name = workspace.title.isEmpty ? "Workspace" : workspace.title
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Button { model.select(workspace: workspace.id); close() } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            Spacer(minLength: 0)
                            if workspace.pinned { WebIcon(name: .pin, size: 11, lineWidth: 1.7).foregroundStyle(Theme.muted).accessibilityElement(children: .ignore).accessibilityLabel("Pinned") }
                            if model.needsAttention(workspace) { Circle().fill(Theme.amber).frame(width: 6, height: 6) }
                        }
                        HStack(spacing: 5) {
                            WebIcon(name: .branch, size: 11, lineWidth: 1.7)
                            Text(SidebarLayout.detail(workspace)).lineLimit(1)
                        }
                        .font(.system(size: 10)).foregroundStyle(Theme.muted)
                    }
                    .foregroundStyle(Theme.ink).padding(.leading, 11).padding(.trailing, 7).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
                Button { model.dialog = .workspaceMenu(workspace.id) } label: {
                    Image(systemName: "ellipsis").font(.system(size: 14)).foregroundStyle(Theme.muted).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Actions for \(name)")
            }
            .background(selected ? Theme.paper : .clear, in: shape)
            .overlay(selected ? shape.stroke(Theme.line, lineWidth: 1) : nil)
            // A drop before a row is a 2 pt blue line along its top edge, after it along its bottom edge.
            .overlay(alignment: .top) { if hover == .row(workspace.id, after: false) && dragSource?.group == false { dropLine(.top) } }
            .overlay(alignment: .bottom) { if hover == .row(workspace.id, after: true) && dragSource?.group == false { dropLine(.bottom) } }
            .onDrag { beginDrag(workspace.id, group: false) }
            .onDrop(of: [.plainText], delegate: WorkspaceDropDelegate(model: model, hover: $hover) { location in .row(workspace.id, after: location.y > (rowHeights[workspace.id] ?? 0) / 2) })
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowHeights[workspace.id] = $0 }
            .padding(.leading, 20).padding(.vertical, 2)
            .overlay(alignment: .leading) { Theme.line.frame(width: 1).padding(.leading, 20) }
            ForEach(row.matchingTabs) { tab in
                Button { model.select(workspace: workspace.id, tab: tab.id); close() } label: {
                    Text(tab.title.isEmpty ? "Terminal" : tab.title).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
                        .padding(8).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .padding(.leading, 34)
                .overlay(alignment: .leading) { Theme.line.frame(width: 1).padding(.leading, 34) }
            }
        }
        // The pin icon on the drop line reaches into the next row, so the row that holds the line draws above its neighbors.
        .zIndex(hover.map { if case .row(workspace.id, _) = $0 { 1 } else { 0 } } ?? 0)
    }
}

/// Receives a dragged workspace or group: the finger's position over this view is the target, and a valid drop sends `move-workspace`
/// (navigation.md NAV-50 to NAV-55). Moving over the source itself, or dropping with no valid plan, sends nothing (NAV-54).
private struct WorkspaceDropDelegate: DropDelegate {
    let model: AppModel
    @Binding var hover: WorkspaceDrop.Target?
    let target: (CGPoint) -> WorkspaceDrop.Target

    func validateDrop(info: DropInfo) -> Bool { model.connected && info.hasItemsConforming(to: [.plainText]) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        hover = target(info.location)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { hover = nil }

    func performDrop(info: DropInfo) -> Bool {
        let landing = target(info.location)
        hover = nil
        guard let provider = info.itemProviders(for: [.plainText]).first else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let text = object as? String, let colon = text.firstIndex(of: ":") else { return }
            let kind = text[..<colon], id = String(text[text.index(after: colon)...])
            Task { @MainActor in
                guard kind == "pokemux-workspace" || kind == "pokemux-group", let window = model.window,
                      let move = WorkspaceDrop.plan(source: id, moveGroup: kind == "pokemux-group", target: landing, window: window) else { return }
                await model.moveWorkspace(move)
            }
        }
        return true
    }
}

/// The logo and name open the About dialog; the raised background while pressed is `.iconbtn`'s, kept outside the layout so the bar does not move.
private struct BrandButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(6)
            .background(configuration.isPressed ? Theme.raised : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
            .padding(-6)
    }
}

/// The newest iOS test run as a dot on the logo: green passed, red failed, amber running, none before the first run (NAV-9a).
private struct TestStatusDot: View {
    let status: TestStatus?

    var body: some View {
        if let status {
            Circle().fill(color(status.state)).frame(width: 10, height: 10)
                .overlay(Circle().stroke(Theme.chrome, lineWidth: 2))
                .offset(x: 4, y: 4)
                .accessibilityElement().accessibilityLabel(status.summary)
        }
    }

    private func color(_ state: TestStatus.State) -> Color {
        switch state { case .running: Theme.amber; case .passed: Theme.green; case .failed: Theme.red }
    }
}
