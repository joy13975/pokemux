import SwiftUI

/// `.primary`, `.secondarybutton`, `.dangerbutton` and `.menuaction` (styling.md STYLE-74 to STYLE-85).
struct DialogButton: View {
    enum Kind { case primary, secondary, danger }
    let title: String
    var kind = Kind.secondary
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: kind == .secondary ? .regular : .semibold))
                .foregroundStyle(kind == .secondary ? Theme.ink : Color.white)
                .padding(.horizontal, kind == .secondary ? 13 : 16).frame(minHeight: 44)
                .background(kind == .primary ? Theme.action : kind == .danger ? Color(hex: 0x963341) : Theme.paper, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(kind == .secondary ? Theme.line : .clear, lineWidth: 1))
        }
        .disabled(!enabled).opacity(enabled ? 1 : 0.45)
    }
}

struct MenuAction: View {
    let title: String
    var hint: String?
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Text(title).font(.system(size: 12)).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                if let hint { Text(hint).font(.mono(10)).foregroundStyle(Theme.muted) }
            }
            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Theme.paper, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.line, lineWidth: 1))
        }
        .disabled(!enabled).opacity(enabled ? 1 : 0.45)
    }
}

/// `.dialog`: paper, hairline border, radius 14, at most 480 wide and 85% tall, with a header and a close button.
struct DialogFrame<Content: View>: View {
    let title: String
    let close: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                HStack {
                    Text(title).font(.system(size: 17, weight: .bold)).tracking(-0.3).foregroundStyle(Theme.ink).lineLimit(2)
                    Spacer()
                    Button(action: close) { Image(systemName: "xmark") }.buttonStyle(IconButtonStyle()).accessibilityLabel("Close")
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
                .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
                ScrollView { content.padding(18).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: proxy.size.height * 0.85 - 78)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: min(480, proxy.size.width - 24))
            .background(Theme.paper, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line, lineWidth: 1))
            .shadow(color: Color(hex: 0x17212c).opacity(0.19), radius: 45, y: 20)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

/// The centered dialogs over a `#17212c` 40% backdrop; a press outside closes them.
struct DialogLayer: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if let dialog = model.dialog {
            ZStack {
                Color(hex: 0x17212c).opacity(0.4).ignoresSafeArea().onTapGesture { model.dialog = nil }
                DialogContent(model: model, dialog: dialog)
            }
            .transition(.opacity)
        }
    }
}

private struct DialogContent: View {
    @ObservedObject var model: AppModel
    let dialog: AppDialog

    private var close: () -> Void { { model.dialog = nil } }

    var body: some View {
        switch dialog {
        case .create(let window, let group):
            DialogFrame(title: "Create", close: close) {
                VStack(spacing: 5) {
                    MenuAction(title: "New workspace") { model.startNewWorkspace(window: window, group: group) }
                    MenuAction(title: "New workspace group") { model.startNewGroup(window: window) }
                }
            }
        case .workspaceMenu(let id):
            if let workspace = model.windows.flatMap(\.workspaces).first(where: { $0.id == id }), let window = model.window {
                let group = model.windows.flatMap(\.groups).first { $0.contains(id) }
                DialogFrame(title: workspace.title.isEmpty ? "Workspace" : workspace.title, close: close) {
                    VStack(spacing: 5) {
                        MenuAction(title: "New workspace") { model.startNewWorkspace(window: window.id, group: group?.id) }
                        MenuAction(title: workspace.pinned ? "Unpin workspace" : "Pin workspace") { model.dialog = nil; Task { await model.setPinned(workspace: workspace, !workspace.pinned) } }
                        MenuAction(title: "Rename workspace") { model.startRename(workspace: workspace, window: window.id) }
                        if let group { MenuAction(title: "Rename group") { model.startRename(group: group, window: window.id) } }
                        MenuAction(title: "Close workspace") { model.dialog = .closeWorkspace(id: id, name: workspace.title, window: window.id) }
                    }
                }
            }
        case .name(let prompt):
            NamePromptDialog(model: model, prompt: prompt)
        case .closeWorkspace(let id, let name, let window):
            CloseWorkspaceDialog(model: model, id: id, name: name, window: window)
        case .tabActions(let workspace, let surface):
            TabActionsDialog(model: model, workspace: workspace, surface: surface)
        case .shortcutForm(let id):
            ShortcutFormDialog(model: model, settings: model.settings, id: id, snippet: false)
        case .snippetForm(let id):
            ShortcutFormDialog(model: model, settings: model.settings, id: id, snippet: true)
        case .interrupt(let session, let tab, let workspace):
            DialogFrame(title: "Interrupt this terminal?", close: close) {
                VStack(alignment: .leading, spacing: 0) {
                    (Text("Send Ctrl-C to ") + Text(tab).bold().foregroundColor(Theme.ink) + Text(" in ") + Text(workspace).bold().foregroundColor(Theme.ink) + Text("."))
                        .font(.system(size: 12)).foregroundStyle(Theme.muted).lineSpacing(5)
                    HStack(spacing: 7) {
                        Spacer()
                        DialogButton(title: "Cancel", action: close)
                        DialogButton(title: "Send Ctrl-C", kind: .danger) { model.dialog = nil; session.sendConfirmedInterrupt() }
                    }
                    .padding(.top, 20)
                }
            }
        case .inbox:
            InboxDialog(model: model)
        case .host:
            DialogFrame(title: "cmux connection", close: close) {
                VStack(alignment: .leading, spacing: 20) {
                    Text(model.connected ? "Live terminal stream connected." : "Connection lost. Input is disabled.")
                        .font(.system(size: 12)).foregroundStyle(Theme.muted).lineSpacing(5)
                    HStack { Spacer(); DialogButton(title: "Reconnect", kind: .primary) { model.dialog = nil; Task { await model.start() } } }
                }
            }
        case .updates:
            UpdatesDialog(model: model)
        case .review:
            ReviewDialog(model: model)
        case .settings:
            SettingsDialog(model: model, settings: model.settings)
        case .about:
            AboutDialog(model: model)
        case .toasts:
            ToastHistoryDialog(model: model)
        }
    }
}

/// A one-line text field that selects its whole value when it opens and submits on Return (NAV-41, NAV-42).
struct SelectAllField: UIViewRepresentable {
    @Binding var text: String
    var limit: Int
    var invalid: Bool
    var onSubmit: () -> Void

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: SelectAllField
        init(_ parent: SelectAllField) { self.parent = parent }

        func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            let next = ((field.text ?? "") as NSString).replacingCharacters(in: range, with: string)
            return next.count <= parent.limit
        }

        func textFieldDidChangeSelection(_ field: UITextField) { if parent.text != (field.text ?? "") { parent.text = field.text ?? "" } }
        func textFieldShouldReturn(_ field: UITextField) -> Bool { parent.onSubmit(); return false }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.delegate = context.coordinator
        field.text = text
        field.font = .systemFont(ofSize: 16)
        field.textColor = UIColor(Theme.ink)
        field.tintColor = UIColor(Theme.blue)
        field.keyboardAppearance = .dark
        field.returnKeyType = .done
        field.autocorrectionType = .no
        field.accessibilityLabel = "Name"
        field.accessibilityIdentifier = "name-field"
        DispatchQueue.main.async { field.becomeFirstResponder(); field.selectAll(nil) }
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        if field.text != text { field.text = text }
    }
}

private struct NamePromptDialog: View {
    @ObservedObject var model: AppModel
    let prompt: NamePrompt
    @State private var text: String
    @State private var pending = false
    @State private var invalid = false

    init(model: AppModel, prompt: NamePrompt) {
        self.model = model; self.prompt = prompt
        _text = State(initialValue: prompt.text)
    }

    var body: some View {
        DialogFrame(title: prompt.title, close: { model.dialog = nil }) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Name").font(.system(size: 12)).foregroundStyle(Theme.muted)
                SelectAllField(text: $text, limit: prompt.limit, invalid: invalid, onSubmit: submit)
                    .padding(.horizontal, 11).frame(height: 44)
                    .background(Theme.paper, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(invalid ? Theme.red : Theme.line, lineWidth: 1))
                    .padding(.top, 8)
                HStack(spacing: 7) {
                    Spacer()
                    DialogButton(title: "Cancel") { model.dialog = nil }
                    DialogButton(title: prompt.submit, kind: .primary, enabled: !pending, action: submit)
                }
                .padding(.top, 20)
            }
        }
    }

    /// The name is trimmed; an empty one is invalid and sends nothing. The prompt stays open while pending and after a failure (NAV-43, NAV-44).
    private func submit() {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pending else { return }
        guard !name.isEmpty else { invalid = true; return }
        invalid = false; pending = true
        Task {
            defer { pending = false }
            do { try await prompt.run(name); if case .name(let open) = model.dialog, open.id == prompt.id { model.dialog = nil } }
            catch { model.toast(error.localizedDescription) }
        }
    }
}

private struct CloseWorkspaceDialog: View {
    @ObservedObject var model: AppModel
    let id: String, name: String, window: String
    @State private var pending = false

    var body: some View {
        DialogFrame(title: "Close workspace?", close: { model.dialog = nil }) {
            VStack(alignment: .leading, spacing: 0) {
                (Text("Close ") + Text(name).bold().foregroundColor(Theme.ink) + Text(" and its tabs?"))
                    .font(.system(size: 12)).foregroundStyle(Theme.muted).lineSpacing(5)
                HStack(spacing: 7) {
                    Spacer()
                    DialogButton(title: "Cancel") { model.dialog = nil }
                    DialogButton(title: "Close workspace", kind: .danger, enabled: !pending) {
                        pending = true
                        Task {
                            defer { pending = false }
                            do { try await model.close(workspace: id, window: window); model.dialog = nil }
                            catch { model.toast(error.localizedDescription) }
                        }
                    }
                }
                .padding(.top, 20)
            }
        }
    }
}

private struct TabActionsDialog: View {
    @ObservedObject var model: AppModel
    let workspace: String, surface: String
    @State private var pending = false

    var body: some View {
        let pane = model.windows.flatMap(\.workspaces).first { $0.id == workspace }?.panes.first { $0.surfaces.contains { $0.id == surface } }
        let index = pane?.surfaces.firstIndex { $0.id == surface }
        if let pane, let index {
            let tab = pane.surfaces[index]
            DialogFrame(title: tab.title.isEmpty ? "Terminal" : tab.title, close: { model.dialog = nil }) {
                VStack(spacing: 5) {
                    MenuAction(title: "Rename") { model.startRename(tab: tab, workspace: workspace) }
                    MenuAction(title: "Move left", enabled: index > 0 && model.connected && !pending) { move(pane.surfaces[index - 1].id, after: false) }
                    MenuAction(title: "Move right", enabled: index < pane.surfaces.count - 1 && model.connected && !pending) { move(pane.surfaces[index + 1].id, after: true) }
                    MenuAction(title: "Close tab", enabled: model.connected && !pending) {
                        pending = true
                        Task {
                            defer { pending = false }
                            do { try await model.close(tab: surface, workspace: workspace); model.dialog = nil }
                            catch { model.toast(error.localizedDescription) }
                        }
                    }
                }
            }
        }
    }

    /// The dialog stays open and is rebuilt from cmux's new order (NAV-76).
    private func move(_ reference: String, after: Bool) {
        pending = true
        Task {
            defer { pending = false }
            do { try await model.reorder(tab: surface, workspace: workspace, reference: reference, after: after) }
            catch { model.toast(error.localizedDescription) }
        }
    }
}

private struct InboxDialog: View {
    @ObservedObject var model: AppModel

    var body: some View {
        DialogFrame(title: "Inbox", close: { model.dialog = nil }) {
            let rows = model.inboxRows
            if rows.isEmpty {
                Text("You’re caught up.").font(.system(size: 12)).foregroundStyle(Theme.muted)
            } else {
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        Button {
                            model.dialog = nil
                            model.select(workspace: row.workspace.id, tab: row.tab.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(row.workspace.title.isEmpty ? "Workspace" : row.workspace.title).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.ink)
                                Text("\(row.tab.title.isEmpty ? "Terminal" : row.tab.title) · \(row.title)").font(.system(size: 11)).foregroundStyle(Theme.muted)
                            }
                            .padding(.vertical, 13).frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
                        }
                        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
                    }
                }
            }
        }
    }
}

private struct UpdatesDialog: View {
    @ObservedObject var model: AppModel
    @State private var result: UpdateResult?

    var body: some View {
        DialogFrame(title: "Updates", close: { model.dialog = nil }) {
            if let failure = model.updateFailure {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Update failed").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.ink)
                    Text(failure).font(.mono(12)).foregroundStyle(Theme.ink).lineSpacing(5).textSelection(.enabled)
                }
            } else if let result {
                VStack(alignment: .leading, spacing: 8) {
                    Text(result.title).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.ink)
                    Text(result.body).font(.system(size: 12)).foregroundStyle(Theme.muted).lineSpacing(5)
                    ForEach(result.subjects, id: \.self) { subject in
                        Text("•  \(subject)").font(.system(size: 12)).foregroundStyle(Theme.muted).lineSpacing(3)
                    }
                    if let commands = result.commands {
                        Text(commands).font(.mono(12)).foregroundStyle(Theme.ink).textSelection(.enabled)
                        if let after = result.after { Text(after).font(.system(size: 12)).foregroundStyle(Theme.muted).lineSpacing(5) }
                    }
                    if let action = result.action {
                        Button { Task { await model.installUpdate(replacing: result.running ?? "") } } label: {
                            Text(model.updateProgress ?? (action == "Restart" ? "Restart the Mac server" : "Update and restart")).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Theme.action.opacity(model.updateProgress == nil ? 1 : 0.6), in: RoundedRectangle(cornerRadius: 9))
                        }
                        .disabled(model.updateProgress != nil).accessibilityIdentifier("update-apply-dialog").padding(.top, 6)
                    }
                }
            } else {
                Text("Checking for updates…").font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
        }
        .task { result = await model.checkForUpdates() }
    }
}

/// The sidebar logo's dialog: this build and the newest test run (navigation.md NAV-9b).
private struct AboutDialog: View {
    @ObservedObject var model: AppModel

    var body: some View {
        DialogFrame(title: "Pokemux", close: { model.dialog = nil }) {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Version").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.ink)
                    Text("\(BuildInfo.version) · build \(BuildInfo.commit ?? "not recorded")").font(.mono(12)).foregroundStyle(Theme.ink).textSelection(.enabled)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Tests").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.ink)
                    if let status = model.testStatus {
                        ForEach(Array(status.report(installed: BuildInfo.commit).enumerated()), id: \.offset) { _, line in
                            Text(line).font(.system(size: 12)).foregroundStyle(Theme.muted).lineSpacing(3).textSelection(.enabled)
                        }
                    } else {
                        Text("The Mac has recorded no test run yet.").font(.system(size: 12)).foregroundStyle(Theme.muted)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The 50 newest toasts with the time each was shown (navigation.md NAV-87a).
private struct ToastHistoryDialog: View {
    @ObservedObject var model: AppModel

    var body: some View {
        DialogFrame(title: "Toast history", close: { model.dialog = nil }) {
            if model.toastHistory.isEmpty {
                Text("No toasts yet.").font(.system(size: 12)).foregroundStyle(Theme.muted)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(model.toastHistory) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.time(now: Date())).font(.mono(11)).foregroundStyle(Theme.muted)
                            Text(entry.text).font(.system(size: 12)).foregroundStyle(Theme.ink).lineSpacing(3).textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}

private struct ReviewDialog: View {
    @ObservedObject var model: AppModel
    @State private var text: String?

    var body: some View {
        DialogFrame(title: "Review changes", close: { model.dialog = nil }) {
            Text(text ?? "Loading…").font(.system(size: 12)).foregroundStyle(text == nil ? Theme.muted : Theme.ink).lineSpacing(5)
                .textSelection(.enabled)
        }
        .task {
            do { text = try await model.client.text("REVIEW.md") } catch { text = error.localizedDescription }
        }
    }
}
