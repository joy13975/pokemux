import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    enum Phase: Equatable { case starting, signedOut, failed(String), connected }

    @Published private(set) var phase = Phase.starting
    @Published private(set) var tree: Tree?
    /// Switching workspace or tab releases every modifier (INPUT-35).
    @Published var workspaceId: String? { didSet { if workspaceId != oldValue { keyboard.modifiers = ModifierState() } } }
    @Published var surfaceId: String? { didSet { if surfaceId != oldValue { keyboard.modifiers = ModifierState() } } }
    @Published var sidebarOpen = false
    @Published var menuOpen = false
    /// A failed action, shown as a toast; it clears itself.
    @Published var notice: String?
    @Published private(set) var swipe = SwipeZones.State.idle
    let client: PokemuxClient
    let login: AppLogin
    let keyboard = KeyboardState()
    let scratchpad = Scratchpad()
    let floating = FloatingState()
    /// The tab on screen; the dock and the Scratchpad send to it.
    @Published private(set) var activeSession: TerminalSession?
    /// The tab on screen has a live stream and accepts input.
    @Published private(set) var connected = false
    let sizing = PhoneSizing()
    /// Each terminal tab keeps its grid for the life of the app (terminal.md TERM-29).
    private var sessions = [String: TerminalSession]()
    #if DEBUG
    private var pendingStart = PokemuxConfig.debugStart
    #endif

    init() {
        let origin = PokemuxConfig.origin
        #if DEBUG
        PokemuxConfig.installDebugSession()
        #endif
        client = PokemuxClient(origin: origin)
        login = AppLogin(origin: origin)
    }

    func start() async {
        phase = .starting
        do {
            guard try await client.authenticated() else { signOut(); return }
            try await client.post("api/connect", as: PokemuxClient.Empty.self)
            apply(tree: try await client.get("api/tree"))
            phase = .connected
        } catch PokemuxError.unauthorized {
            signOut()
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func session(workspace: String, surface: String) -> TerminalSession {
        if let existing = sessions[surface] { return existing }
        let created = TerminalSession(client: client, sizing: sizing, workspace: workspace, surface: surface,
                                      onTree: { [weak self] in self?.apply(tree: $0) }, onSignedOut: { [weak self] in self?.signOut() })
        created.onKeyDelivered = { [weak self] in self?.floating.delivered(key: $0) }
        sessions[surface] = created
        return created
    }

    /// The tab on screen: input, the dock and the floating controls act on it, and its connection drives theirs.
    func show(_ session: TerminalSession) {
        activeSession = session
        connected = session.connected
        session.onConnection = { [weak self, weak session] up in
            guard let self, activeSession === session else { return }
            connected = up
            if !up { keyboard.modifiers = ModifierState() }
        }
    }

    func hide(_ session: TerminalSession) {
        session.onConnection = nil
        if activeSession === session { activeSession = nil; connected = false }
    }

    func signOut() {
        sessions.values.forEach { $0.deactivate() }
        sessions.removeAll()
        phase = .signedOut
        login.start()
    }

    func logout() async {
        try? await client.post("api/logout", as: PokemuxClient.Empty.self)
        HTTPCookieStorage.shared.cookies(for: client.origin)?.forEach(HTTPCookieStorage.shared.deleteCookie)
        tree = nil
        signOut()
    }

    func apply(tree: Tree) {
        self.tree = tree
        #if DEBUG
        if let start = pendingStart { pendingStart = nil; workspaceId = start.workspace; surfaceId = start.surface }
        #endif
        let workspaces = tree.windows.flatMap(\.workspaces)
        if workspaceId.flatMap({ id in workspaces.first { $0.id == id } }) == nil {
            workspaceId = tree.windows.first?.selectedWorkspaceId ?? workspaces.first?.id
        }
        let alive = Set(workspaces.flatMap(\.panes).flatMap(\.surfaces).map(\.id))
        for (surface, session) in sessions where !alive.contains(surface) { session.deactivate(); sessions[surface] = nil }
        let tabs = self.tabs
        if surfaceId.flatMap({ id in tabs.first { $0.id == id } }) == nil {
            let selected = workspace?.panes.compactMap(\.selectedSurfaceId).first
            surfaceId = tabs.first { $0.id == selected }?.id ?? tabs.first?.id
        }
    }

    var windows: [TreeWindow] { tree?.windows ?? [] }
    var window: TreeWindow? { windows.first { $0.workspaces.contains { $0.id == workspaceId } } ?? windows.first }
    var workspace: TreeWorkspace? { window?.workspaces.first { $0.id == workspaceId } }
    var tabs: [TreeSurface] { workspace?.panes.flatMap(\.surfaces).filter { $0.type == "terminal" } ?? [] }

    /// The tab one step from the current one, or nil at either end.
    func adjacentTab(_ direction: Int) -> TreeSurface? {
        guard let index = tabs.firstIndex(where: { $0.id == surfaceId }), tabs.indices.contains(index + direction) else { return nil }
        return tabs[index + direction]
    }

    func openDrawer(_ edge: SwipeZones.Edge) {
        sidebarOpen = edge == .left
        menuOpen = edge == .right
    }

    /// A horizontal swipe on the terminal: a short one switches tab on release, a longer one opens the sidebar (right) or the menu (left).
    func handleSwipe(_ event: Swipe, shortSide: CGFloat) {
        func state(_ dx: CGFloat) -> SwipeZones.State {
            SwipeZones.state(dx: dx, shortSide: shortSide, hasPrevious: adjacentTab(-1) != nil, hasNext: adjacentTab(1) != nil)
        }
        switch event {
        case .moved(let dx):
            swipe = state(dx)
        case .ended(let dx):
            swipe = .idle
            switch state(dx) {
            case .tab(let direction, _, true): surfaceId = adjacentTab(direction)?.id
            case .drawer(let edge, _, true): withAnimation(.easeOut(duration: 0.2)) { openDrawer(edge) }
            default: break
            }
        case .cancelled:
            swipe = .idle
        }
    }

    func hasUnread(workspace id: String, surface: String? = nil) -> Bool {
        tree?.notifications.contains { $0.workspaceId == id && !$0.isRead && (surface == nil || $0.surfaceId == surface) } ?? false
    }

    func select(window id: String) {
        guard let target = windows.first(where: { $0.id == id }) else { return }
        select(workspace: target.selectedWorkspaceId ?? target.workspaces.first?.id ?? "")
    }

    func newWorkspace(name: String) async {
        guard let window else { return }
        await manage(["action": "new-workspace", "window_id": window.id, "name": name.isEmpty ? "Workspace" : name])
    }

    func rename(workspace id: String, to name: String) async {
        guard let window, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        await manage(["action": "rename-workspace", "window_id": window.id, "workspace_id": id, "name": name])
    }

    func close(workspace id: String) async {
        guard let window else { return }
        await manage(["action": "close-workspace", "window_id": window.id, "workspace_id": id, "confirmed": true])
    }

    private func manage(_ fields: [String: Any]) async {
        do {
            try await client.post("api/manage", fields, as: PokemuxClient.Empty.self)
            apply(tree: try await client.get("api/tree"))
        } catch { notice = error.localizedDescription }
    }

    func select(workspace id: String) {
        workspaceId = id
        surfaceId = nil
        if let tree { apply(tree: tree) }
    }

    func newTab(name: String) async {
        guard let window, let workspace else { return }
        do {
            var fields: [String: Any] = ["action": "new-tab", "window_id": window.id, "workspace_id": workspace.id, "name": name]
            if let known = sizing.known { fields["fit"] = ["columns": known.columns, "rows": known.rows, "client_id": sizing.clientId, "generation": sizing.next()] }
            let created: NewTab = try await client.post("api/manage", fields)
            sizing.raise(to: created.viewportGeneration ?? 0)
            apply(tree: try await client.get("api/tree"))
            surfaceId = created.surfaceId
        } catch { notice = error.localizedDescription }
    }

    private struct NewTab: Decodable { var surfaceId: String; var viewportGeneration: Int? }
    private struct RecoveredTab: Decodable { var workspaceId: String, surfaceId: String }

    /// Reopens the tab closed last, switching to it.
    func recoverClosedTab() async {
        guard let window else { return }
        do {
            let restored: RecoveredTab = try await client.post("api/manage", ["action": "recover-tab", "window_id": window.id])
            apply(tree: try await client.get("api/tree"))
            workspaceId = restored.workspaceId
            surfaceId = restored.surfaceId
        } catch { notice = error.localizedDescription }
    }
}
