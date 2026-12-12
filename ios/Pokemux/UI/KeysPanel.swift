import SwiftUI

/// The keys panel above the strip: its handle row, then the shortcut library (input.md "Keys panel", styling.md "Shortcut panel").
struct KeysPanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var keyboard: KeyboardState
    @ObservedObject var settings: Settings
    let gutter: CGFloat
    /// The panel's height limit: min(260, 40% of the visible height) at rest (STYLE-116), more when expanded (INPUT-56).
    let maxHeight: CGFloat
    /// The panel's height with nothing cut off, which bounds how far its handle can expand it.
    let naturalHeight: (CGFloat) -> Void

    /// The handle row a pull resizes the panel by (INPUT-56).
    static let handleHeight: CGFloat = 42
    /// The width inside the library's padding.
    @State private var width: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            handle
            ScrollView {
                library.padding(4).frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { naturalHeight($0 + Self.handleHeight) }
            }
            // The scroll view's width, not the grid's: the grid is sized from it and may come out wider.
            .onGeometryChange(for: CGFloat.self) { $0.size.width - 8 } action: { width = $0 }
            .frame(maxHeight: maxHeight - Self.handleHeight)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, DockMetrics.padding)
        .background(Theme.chrome, in: UnevenRoundedRectangle(topLeadingRadius: 10, topTrailingRadius: 10))
        .overlay(UnevenRoundedRectangle(topLeadingRadius: 10, topTrailingRadius: 10).stroke(Theme.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 11, y: -6)
        .accessibilityElement(children: .contain).accessibilityLabel("Keyboard shortcuts")
    }

    /// Add and Arrange (Done while arranging) on the left, the 36 × 36 close button in the corner (INPUT-110).
    private var handle: some View {
        HStack(spacing: 2) {
            handleButton("Add", icon: "plus", label: "Add shortcut") { model.dialog = .shortcutForm(id: nil) }
            if keyboard.arranging {
                handleButton("Done", emphasis: true) { withAnimation(Motion.settle) { keyboard.arranging = false } }
            } else {
                handleButton("Arrange") { withAnimation(Motion.settle) { keyboard.arranging = true } }
            }
            Spacer(minLength: 0)
            Button { keyboard.panelOpen = false } label: { Image(systemName: "xmark").font(.system(size: 15)).foregroundStyle(Theme.ink).frame(width: 36, height: 36).contentShape(Rectangle()) }
                .buttonStyle(TapPress()).accessibilityLabel("Close")
        }
        .frame(height: Self.handleHeight)
    }

    private func handleButton(_ title: String, icon: String? = nil, label: String? = nil, emphasis: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).font(.system(size: 12, weight: .semibold)) }
                Text(title).font(.system(size: 12, weight: emphasis ? .semibold : .regular))
            }
            .foregroundStyle(emphasis ? Theme.blue : Theme.ink).padding(.horizontal, 8).frame(height: 36).contentShape(Rectangle())
        }
        .buttonStyle(TapPress())
        .accessibilityLabel(label ?? title)
    }

    /// Every key there is, in strip-key width: the built-in keys, then the custom shortcuts (INPUT-109).
    private var library: some View {
        // Keys stretch so whole columns fill the library's width, as on the strip (STYLE-108).
        let keyWidth = DockMetrics.keyWidth(dockWidth: width + 2 * (gutter + DockMetrics.padding), gutter: gutter)
        let columns = Array(repeating: GridItem(.fixed(keyWidth), spacing: DockMetrics.gap),
                            count: max(1, Int(((width + DockMetrics.gap) / (keyWidth + DockMetrics.gap)).rounded())))
        let keys = ShortcutKeys.library(settings.record)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach([false, true], id: \.self) { custom in
                let section = keys.filter { $0.custom == custom }
                if !section.isEmpty {
                    if custom { heading("Custom") }
                    LazyVGrid(columns: columns, alignment: .leading, spacing: DockMetrics.gap) {
                        ForEach(section) { key in KeyCap(model: model, keyboard: keyboard, key: key, width: keyWidth, height: DockMetrics.keyHeight, place: .library) }
                    }
                }
            }
        }
    }

    /// `.sectionhead`: 10 pt uppercase muted, letter spaced 0.7, 10 above and 5 below.
    private func heading(_ title: String) -> some View {
        Text(title.uppercased()).font(.system(size: 10)).tracking(0.7).foregroundStyle(Theme.muted).padding(.top, 10).padding(.bottom, 5)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The add and edit form for a shortcut, which sends a key or chord or pastes text, and the delete question (INPUT-66, INPUT-70).
struct ShortcutFormDialog: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings
    let id: String?
    @State private var name = ""
    @State private var sendsText = false
    @State private var key = ""
    @State private var text = ""
    @State private var pressEnter = false
    @State private var error: String?
    @State private var loaded = false
    @State private var confirmDelete = false

    var body: some View {
        if confirmDelete {
            DialogFrame(title: "Delete \(name)?", close: { confirmDelete = false }) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Remove this saved shortcut from this device?").font(.system(size: 12)).foregroundStyle(Theme.muted).lineSpacing(5)
                    HStack(spacing: 7) {
                        Spacer()
                        DialogButton(title: "Keep") { confirmDelete = false }
                        DialogButton(title: "Delete", kind: .danger) {
                            settings.update { $0.deleteShortcut(id: id ?? "") }
                            model.dialog = nil; model.keyboard.panelOpen = true
                        }
                    }
                    .padding(.top, 20)
                }
            }
        } else {
            DialogFrame(title: id == nil ? "Add shortcut" : "Edit shortcut", close: { model.dialog = nil; model.keyboard.panelOpen = true }) {
                VStack(alignment: .leading, spacing: 0) {
                    field("Name", text: $name, limit: 32, height: 44)
                    Picker("Sends", selection: $sendsText) { Text("Key").tag(false); Text("Text").tag(true) }
                        .pickerStyle(.segmented).padding(.top, 12)
                    if sendsText {
                        TextEditor(text: $text).font(.system(size: 16)).scrollContentBackground(.hidden).foregroundStyle(Theme.ink)
                            .padding(8).frame(height: 100).background(Theme.paper, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.line, lineWidth: 1)).padding(.top, 8)
                            .accessibilityLabel("Text")
                        CheckboxRow(title: "Press Enter after the text", isOn: pressEnter) { pressEnter = $0 }
                    } else {
                        Text("Key or chord, e.g. Ctrl-C or Enter").font(.system(size: 12)).foregroundStyle(Theme.muted).padding(.top, 12)
                        field("Key", text: $key, limit: 40, height: 44)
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
        guard let id, let found = settings.record.customShortcuts.first(where: { $0.id == id }) else { return }
        name = found.name
        switch found.content {
        case .key(let value): key = value
        case .text(let value, let enter): sendsText = true; text = value; pressEnter = enter
        }
    }

    /// Saving returns to the panel; a refusal is shown under the field (INPUT-66).
    private func save() {
        do {
            var record = settings.record
            try record.saveShortcut(id: id, name: name, content: sendsText ? .text(text, pressEnter: pressEnter) : .key(key))
            settings.update { $0 = record }
            model.dialog = nil; model.keyboard.panelOpen = true
        } catch { self.error = error.localizedDescription }
    }
}
