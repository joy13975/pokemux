import SwiftUI

/// The keys panel above the strip: Keys, Snippets and Customize (input.md "Keys panel", styling.md "Shortcut panel").
struct KeysPanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var keyboard: KeyboardState
    @ObservedObject var settings: Settings
    let gutter: CGFloat
    /// The panel's height limit: min(260, 40% of the visible height) at rest (STYLE-116), more when expanded (INPUT-56).
    let maxHeight: CGFloat
    /// The panel's height with nothing cut off, which bounds how far its handle can expand it.
    let naturalHeight: (CGFloat) -> Void

    /// The tab row, which is also the handle a pull resizes the panel by (INPUT-56).
    static let handleHeight: CGFloat = 42

    private var record: Customizations { settings.record }

    var body: some View {
        VStack(spacing: 0) {
            tabs
            ScrollView {
                content.padding(4).frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { naturalHeight($0 + Self.handleHeight) }
            }
            .frame(maxHeight: maxHeight - Self.handleHeight)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, DockMetrics.padding)
        .background(Theme.chrome, in: UnevenRoundedRectangle(topLeadingRadius: 10, topTrailingRadius: 10))
        .overlay(UnevenRoundedRectangle(topLeadingRadius: 10, topTrailingRadius: 10).stroke(Theme.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 11, y: -6)
        .accessibilityElement(children: .contain).accessibilityLabel("Keyboard shortcuts")
    }

    /// `.sheetnav`: three tabs along the top, ending 36 short of the right edge, and the 36 × 36 close button in the corner.
    private var tabs: some View {
        HStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(KeyboardState.PanelSection.allCases, id: \.self) { section in
                    let active = keyboard.panelSection == section
                    Button { keyboard.panelSection = section } label: {
                        Text(section.rawValue).font(.system(size: 12, weight: active ? .semibold : .regular)).foregroundStyle(active ? Theme.ink : Theme.muted)
                            .padding(.horizontal, 8).frame(height: 36)
                            .overlay(alignment: .bottom) { Rectangle().fill(active ? Theme.blue : .clear).frame(height: 2) }
                    }
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            Spacer(minLength: 0)
            Button { keyboard.panelOpen = false } label: { Image(systemName: "xmark").font(.system(size: 15)).foregroundStyle(Theme.ink).frame(width: 36, height: 36) }
                .accessibilityLabel("Close")
        }
        .frame(height: Self.handleHeight)
        .gesture(DragGesture(minimumDistance: 20).onEnded { value in
            // A swipe of 40 or more along the tab bar moves to the next or previous category (INPUT-60).
            guard abs(value.translation.width) >= 40, abs(value.translation.width) > abs(value.translation.height) else { return }
            let all = KeyboardState.PanelSection.allCases, index = all.firstIndex(of: keyboard.panelSection) ?? 0
            let next = index + (value.translation.width < 0 ? 1 : -1)
            if all.indices.contains(next) { keyboard.panelSection = all[next] }
        })
    }

    @ViewBuilder private var content: some View {
        switch keyboard.panelSection {
        case .keys: keysGrid
        case .snippets: snippets
        case .customize: customize
        }
    }

    // MARK: Keys

    private var keysGrid: some View {
        GeometryReader { proxy in
            let width = DockMetrics.keyWidth(dockWidth: proxy.size.width + 2 * (gutter + DockMetrics.padding) + 8, gutter: gutter)
            let columns = max(1, Int(((proxy.size.width + DockMetrics.gap) / (width + DockMetrics.gap)).rounded()))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(width), spacing: DockMetrics.gap), count: columns), alignment: .leading, spacing: DockMetrics.gap) {
                ForEach(ShortcutKeys.panelKeys, id: \.self) { key in KeyCap(model: model, keyboard: keyboard, key: ShortcutKeys.Key(key), width: width, height: DockMetrics.keyHeight) }
            }
        }
        .frame(height: 4 * (DockMetrics.keyHeight + DockMetrics.gap))
    }

    // MARK: Snippets

    private var snippets: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { model.dialog = .snippetForm(id: nil) } label: { rowLabel("Add snippet") }
            if record.customSnippets.isEmpty {
                Text("Your saved text appears here. Inserting a snippet does not press Enter.").font(.system(size: 12)).foregroundStyle(Theme.muted).lineSpacing(5)
            }
            ForEach(record.customSnippets) { snippet in
                HStack(spacing: 4) {
                    Button { insert(snippet) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(snippet.name).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.ink)
                            Text(snippet.text.components(separatedBy: .newlines).first ?? "").font(.mono(10)).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                        .padding(13).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.paper, in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.line, lineWidth: 1))
                    }
                    .disabled(!model.connected)
                    Button { model.dialog = .snippetForm(id: snippet.id) } label: { Image(systemName: "ellipsis").foregroundStyle(Theme.ink) }
                        .buttonStyle(IconButtonStyle()).accessibilityLabel("Edit \(snippet.name)")
                }
            }
        }
    }

    /// Tapping a snippet pastes its text without Enter, clears one-shot modifiers and closes the panel (INPUT-63, INPUT-32).
    private func insert(_ snippet: Customizations.Snippet) {
        _ = keyboard.modifiers.consume()
        model.inputTarget?.send(.paste(snippet.text))
        keyboard.panelOpen = false
    }

    // MARK: Customize

    private var customize: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("Custom group · \(record.customShortcuts.count)/10")
            ForEach(record.customShortcuts) { shortcut in
                Button { model.dialog = .shortcutForm(id: shortcut.id) } label: {
                    HStack { Text("\(shortcut.name) · \(shortcut.key)").font(.system(size: 12)).foregroundStyle(Theme.ink); Spacer() }
                        .padding(.vertical, 10).frame(minHeight: 44)
                }
                .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
            }
            Button { model.dialog = .shortcutForm(id: nil) } label: { rowLabel("Add shortcut") }
                .disabled(record.customShortcuts.count >= 10).opacity(record.customShortcuts.count >= 10 ? 0.45 : 1).padding(.top, 8)
            heading("Toolbar group order")
            Text("Enter stays at the right edge.").font(.system(size: 13)).foregroundStyle(Theme.muted).lineSpacing(3).padding(.bottom, 8)
            let groups = record.stripGroups
            ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                HStack(spacing: 8) {
                    Text(group.joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                    orderButton("arrow.up", "Move key group \(index + 1) up", enabled: index > 0) { settings.update { $0.moveGroup(at: index, by: -1) } }
                    orderButton("arrow.down", "Move key group \(index + 1) down", enabled: index < groups.count - 1) { settings.update { $0.moveGroup(at: index, by: 1) } }
                }
                .padding(.vertical, 10).overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
            }
        }
    }

    private func orderButton(_ icon: String, _ label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14)).foregroundStyle(Theme.ink).frame(width: 44, height: 44)
                .background(Theme.paper, in: RoundedRectangle(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.line, lineWidth: 1))
        }
        .disabled(!enabled).opacity(enabled ? 1 : 0.45).accessibilityLabel(label)
    }

    /// `.sectionhead`: 10 pt uppercase muted, letter spaced 0.7, 10 above and 5 below.
    private func heading(_ title: String) -> some View {
        Text(title.uppercased()).font(.system(size: 10)).tracking(0.7).foregroundStyle(Theme.muted).padding(.top, 10).padding(.bottom, 5)
            .accessibilityAddTraits(.isHeader)
    }

    private func rowLabel(_ title: String) -> some View {
        Text(title).font(.system(size: 12)).foregroundStyle(Theme.ink).padding(.horizontal, 13).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Theme.paper, in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line, lineWidth: 1))
    }
}

/// The add and edit forms for a shortcut or a snippet, and the delete question (INPUT-66, INPUT-70).
struct ShortcutFormDialog: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings
    /// A shortcut when `snippet` is false.
    let id: String?
    let snippet: Bool
    @State private var name = ""
    @State private var value = ""
    @State private var error: String?
    @State private var loaded = false
    @State private var confirmDelete = false

    private var title: String { "\(id == nil ? "Add" : "Edit") \(snippet ? "snippet" : "shortcut")" }

    var body: some View {
        if confirmDelete {
            DialogFrame(title: "Delete \(name)?", close: { confirmDelete = false }) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Remove this saved \(snippet ? "snippet" : "shortcut") from this device?").font(.system(size: 12)).foregroundStyle(Theme.muted).lineSpacing(5)
                    HStack(spacing: 7) {
                        Spacer()
                        DialogButton(title: "Keep") { confirmDelete = false }
                        DialogButton(title: "Delete", kind: .danger) {
                            settings.update { if snippet { $0.deleteSnippet(id: id ?? "") } else { $0.deleteShortcut(id: id ?? "") } }
                            model.dialog = nil; model.keyboard.panelOpen = true
                        }
                    }
                    .padding(.top, 20)
                }
            }
        } else {
            DialogFrame(title: title, close: { model.dialog = nil; model.keyboard.panelOpen = true }) {
                VStack(alignment: .leading, spacing: 0) {
                    field("Name", text: $name, limit: 32, height: 44)
                    if snippet {
                        Text("Text").font(.system(size: 12)).foregroundStyle(Theme.muted).padding(.top, 12)
                        TextEditor(text: $value).font(.system(size: 16)).scrollContentBackground(.hidden).foregroundStyle(Theme.ink)
                            .padding(8).frame(height: 100).background(Theme.paper, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.line, lineWidth: 1)).padding(.top, 8)
                            .accessibilityLabel("Text")
                    } else {
                        Text("Key or chord, e.g. Ctrl-C or Enter").font(.system(size: 12)).foregroundStyle(Theme.muted).padding(.top, 12)
                        field("Key", text: $value, limit: 40, height: 44)
                    }
                    if let error { Text(error).font(.system(size: 12)).foregroundStyle(Theme.red).padding(.top, 10) }
                    HStack(spacing: 7) {
                        if id != nil { DialogButton(title: "Delete", kind: .danger) { confirmDelete = true } }
                        Spacer()
                        DialogButton(title: "Cancel") { model.dialog = nil; model.keyboard.panelOpen = true }
                        DialogButton(title: "Save", kind: .primary, action: save)
                    }
                    .padding(.top, 20)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func field(_ label: String, text: Binding<String>, limit: Int, height: CGFloat) -> some View {
        TextField(label, text: text).font(.system(size: 16)).foregroundStyle(Theme.ink).autocorrectionDisabled().textInputAutocapitalization(.never)
            .onChange(of: text.wrappedValue) { _, new in if new.count > limit { text.wrappedValue = String(new.prefix(limit)) } }
            .padding(.horizontal, 11).frame(height: height)
            .background(Theme.paper, in: RoundedRectangle(cornerRadius: 7)).overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.line, lineWidth: 1))
            .padding(.top, 8).accessibilityLabel(label)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let id else { return }
        if snippet, let found = settings.record.customSnippets.first(where: { $0.id == id }) { name = found.name; value = found.text }
        if !snippet, let found = settings.record.customShortcuts.first(where: { $0.id == id }) { name = found.name; value = found.key }
    }

    /// Saving returns to the same category; a refusal is shown under the field (INPUT-66).
    private func save() {
        do {
            var record = settings.record
            if snippet { try record.saveSnippet(id: id, name: name, text: value) } else { try record.saveShortcut(id: id, name: name, key: value) }
            settings.update { $0 = record }
            model.dialog = nil; model.keyboard.panelOpen = true
        } catch { self.error = error.localizedDescription }
    }
}
