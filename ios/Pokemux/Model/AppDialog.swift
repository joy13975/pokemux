import Foundation

/// A name prompt: one dialog shape for every create and rename flow (navigation.md NAV-40 to NAV-44).
struct NamePrompt: Identifiable {
    let id = UUID()
    var title: String
    var text: String
    var submit: String
    var limit = 100
    /// Runs with the trimmed name; a throw keeps the prompt open.
    var run: (String) async throws -> Void
}

/// The centered dialogs. Opening one closes the drawers.
enum AppDialog: Identifiable {
    case create(window: String, group: String?)
    case workspaceMenu(String)
    case name(NamePrompt)
    case closeWorkspace(id: String, name: String, window: String)
    case tabActions(workspace: String, surface: String)
    case shortcutForm(id: String?)
    case snippetForm(id: String?)
    case interrupt(session: TerminalSession, tab: String, workspace: String)
    case inbox, host, updates, review, settings, about, toasts

    var id: String {
        switch self {
        case .create: "create"
        case .workspaceMenu(let id): "menu-\(id)"
        case .name(let prompt): "name-\(prompt.id)"
        case .closeWorkspace(let id, _, _): "close-\(id)"
        case .tabActions(_, let surface): "tab-\(surface)"
        case .shortcutForm(let id): "shortcut-\(id ?? "new")"
        case .snippetForm(let id): "snippet-\(id ?? "new")"
        case .interrupt: "interrupt"
        case .inbox: "inbox"
        case .host: "host"
        case .updates: "updates"
        case .review: "review"
        case .settings: "settings"
        case .about: "about"
        case .toasts: "toasts"
        }
    }
}
