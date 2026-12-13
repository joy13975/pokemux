import AppIntents
import SwiftUI

struct CaptureIdea: AppIntent {
    static var title: LocalizedStringResource = "Capture idea"
    static var openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        CaptureRequest.shared.pending = true
        return .result()
    }
}

struct PokemuxShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CaptureIdea(), phrases: ["Capture an idea in \(.applicationName)"],
                    shortTitle: "Capture idea", systemImageName: "square.and.pencil")
    }
}

@MainActor final class CaptureRequest: ObservableObject {
    static let shared = CaptureRequest()
    @Published var pending = false
}

enum Composition: Identifiable {
    case idea, quote(String)
    var id: String { switch self { case .idea: "idea"; case .quote: "quote" } }
}

struct CaptureSheet: View {
    @ObservedObject var model: AppModel
    let composition: Composition
    @Binding var focusDraft: String?
    @AppStorage("pokemux-captured-idea") private var idea = ""
    @FocusState private var editing: Bool
    @State private var choosing = false
    @State private var search = ""
    @State private var creating = false
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    private var text: String {
        switch composition { case .idea: idea; case .quote(let passage): passage }
    }
    private var quoting: Bool { if case .quote = composition { return true }; return false }

    var body: some View {
        NavigationStack {
            Group {
                if choosing || quoting { destinations }
                else {
                    TextEditor(text: $idea).focused($editing).font(.body)
                        .accessibilityLabel("Idea").scrollContentBackground(.hidden)
                        .padding(14).background(Theme.paper)
                }
            }
            .navigationTitle(choosing ? "Choose a tab" : quoting ? "Quote in Scratchpad" : "Capture idea")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(choosing ? "Back" : quoting ? "Cancel" : "Keep") {
                        if choosing { choosing = false; editing = true } else { dismiss() }
                    }
                }
                if !choosing && !quoting {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Choose tab") { editing = false; choosing = true }
                            .disabled(idea.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.phase != .connected)
                    }
                }
            }
            .disabled(creating)
        }
        .interactiveDismissDisabled(creating)
        .onAppear { editing = !quoting }
        .tint(Theme.blue)
    }

    private var destinations: some View {
        List {
            Text(text).lineLimit(3).foregroundStyle(Theme.muted).font(.subheadline)
            if let failure { Text(failure).foregroundStyle(Theme.amber) }
            if let tab = model.currentTab, tab.type == "terminal", let workspace = model.workspaceId {
                Button { place(workspace, tab.id) } label: { Label("This tab · " + tab.title, systemImage: "text.cursor") }
            }
            ForEach(model.windows.flatMap(\.workspaces)) { workspace in
                let tabs = workspace.panes.flatMap(\.surfaces).filter {
                    $0.type == "terminal" && $0.id != model.surfaceId &&
                    (search.isEmpty || workspace.title.localizedCaseInsensitiveContains(search) || $0.title.localizedCaseInsensitiveContains(search))
                }
                if !tabs.isEmpty || search.isEmpty {
                    Section(workspace.title) {
                        ForEach(tabs) { tab in
                            Button { place(workspace.id, tab.id) } label: {
                                Label(tab.title, systemImage: "terminal").foregroundStyle(Theme.ink)
                            }
                        }
                        if search.isEmpty {
                            Button {
                                creating = true
                                Task {
                                    defer { creating = false }
                                    do { place(workspace.id, try await model.createTerminal(in: workspace.id, name: "Terminal")) }
                                    catch { failure = error.localizedDescription }
                                }
                            } label: { Label("New terminal tab", systemImage: "plus") }
                        }
                    }
                }
            }
        }
        .searchable(text: $search, prompt: "Workspaces and tabs")
        .scrollContentBackground(.hidden).background(Theme.paper)
    }

    private func place(_ workspace: String, _ tab: String) {
        guard !model.scratchpad.sending,
              model.windows.flatMap(\.workspaces).first(where: { $0.id == workspace })?.panes.flatMap(\.surfaces)
                .contains(where: { $0.id == tab && $0.type == "terminal" }) == true else {
            failure = "Destination unavailable. Choose another tab or wait for Send to finish."
            return
        }
        if model.surfaceId != tab { model.select(workspace: workspace, tab: tab) }
        model.scratchpad.editing = false
        model.scratchpad.appendDraft(text, quoting: quoting)
        focusDraft = tab
        if !quoting { idea = "" }
        dismiss()
    }
}
