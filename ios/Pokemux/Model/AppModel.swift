import SwiftUI
import os

@MainActor
final class AppModel: ObservableObject {
    enum Phase: Equatable { case starting, signedOut, failed(String), connected }

    @Published private(set) var phase = Phase.starting
    @Published private(set) var tree: Tree?
    /// The window the sidebar lists; selecting a workspace elsewhere leaves it alone (navigation.md NAV-70).
    @Published var windowId: String?
    /// Switching workspace or tab releases every modifier (INPUT-35).
    @Published var workspaceId: String? { didSet { if workspaceId != oldValue { keyboard.modifiers = ModifierState(); closeDesktop() } } }
    @Published var surfaceId: String? { didSet { if surfaceId != oldValue { keyboard.modifiers = ModifierState(); closeDesktop(); scratchpad.show(tab: surfaceId ?? ""); recordVisit(); readShownTab() }; if let workspaceId, let surfaceId { lastTab[workspaceId] = surfaceId } } }
    /// The tab last shown in each workspace (NAV-29a).
    private var lastTab = [String: String]()
    @Published var sidebarOpen = false { didSet { stowKeyboardForDrawers() } }
    @Published var menuOpen = false { didSet { stowKeyboardForDrawers() } }
    /// The one toast: a new message replaces it and it hides 2500 ms after the latest (NAV-133).
    @Published private(set) var notice: String?
    @Published private(set) var toastHistory: [ToastEntry] = []
    static let toastHistoryLimit = 50
    @Published var dialog: AppDialog?
    @Published var composition: Composition?
    @Published private var readerTabs = Set<String>()
    var showingReader: Bool { surfaceId.map(readerTabs.contains) == true }

    func toggleReader() {
        guard let session = activeSession, session.surface == surfaceId else { return }
        keyboard.enterReadMode(scratchpad: scratchpad)
        session.reading.toggle()
        if session.reading { readerTabs.insert(session.surface) }
        else { readerTabs.remove(session.surface) }
    }

    func prepareReaders(width: CGFloat) async {
        for target in jumpDestinations {
            guard !Task.isCancelled else { return }
            guard let tab = sessions[target.surface], tab.reading, tab !== activeSession else { continue }
            await tab.reader.load(tab)
            if let page = tab.reader.page, !Task.isCancelled {
                ReaderDocument.prepare(page.messages, width: width)
            }
        }
    }
    /// Collapsed groups, kept in memory only (NAV-25).
    @Published var collapsedGroups = Set<String>()
    @Published var search = ""
    /// Counts every painted terminal frame while a search is open, so screen-text matches stay current (NAV-17).
    @Published private(set) var screenRevision = 0
    @Published private(set) var recovering = false
    /// A block selection is open: the floating controls are hidden (TERM-110).
    @Published private(set) var blockSelecting = false
    /// The update the Mac offers, until the user taps Later for this kind and revision (NAV-107, NAV-108).
    @Published private(set) var updateOffer: UpdateResult?
    /// Set while the Mac installs and restarts for an update; it replaces the notice's title and the dialog's button.
    @Published private(set) var updateProgress: String?
    @Published private(set) var updateFailure: String?
    @Published private(set) var swipe = SwipeZones.State.idle { didSet { stowKeyboardForDrawers(); haptics.play(swipeHaptics.events(for: swipe)) } }
    private var swipeHaptics = SwipeHaptics()
    private var jumpStorage: SavedData<JumpHistory>
    private var history: JumpHistory
    private var previousEligible = Set<String>()
    private var passingThrough = false
    private var pendingVisit: Task<Void, Never>?
    private(set) var pullTargets: [JumpSlot: JumpDestination]?
    private let haptics = HapticPlayer()
    /// The newest iOS test run on the Mac, refreshed every `testStatusPoll` while signed in (NAV-9a).
    @Published private(set) var testStatus: TestStatus?
    let client: PokemuxClient
    let login: AppLogin
    let keyboard = KeyboardState()
    /// The fingers on the screen (gestures.md GEST-69).
    let contacts = ContactMonitor()
    let scratchpad: Scratchpad
    let settings: Settings
    let floating: FloatingState
    /// The tab on screen; the dock and the Scratchpad send to it.
    @Published private(set) var activeSession: TerminalSession?
    /// The Mac's desktop, while the Remote Desktop screen is open (navigation.md NAV-129 to NAV-132).
    @Published private(set) var desktop: DesktopSession?
    /// Where typed text, keys, paste and Scratchpad sends go: the desktop while it is open, else the tab on screen.
    var inputTarget: (any InputTarget)? { desktop ?? activeSession }
    /// The target on screen has a live stream and accepts input.
    @Published private(set) var connected = false
    let sizing = PhoneSizing()
    /// Each terminal tab keeps its grid for the life of the app (terminal.md TERM-29).
    private var sessions = [String: TerminalSession]()
    #if DEBUG
    private var pendingStart = PokemuxConfig.debugStart
    #endif

    /// `defaults` holds the drafts and customizations; tests pass their own, because the simulator keeps the app's across a reinstall.
    init(defaults: UserDefaults) {
        let origin = PokemuxConfig.origin
        #if DEBUG
        PokemuxConfig.installDebugSession()
        #endif
        client = PokemuxClient(origin: origin)
        login = AppLogin(origin: origin)
        jumpStorage = SavedData(key: "jumpHistory", name: "tab visits", defaults: defaults)
        let visits = jumpStorage.load()
        history = visits.value ?? JumpHistory()
        scratchpad = Scratchpad(defaults: defaults)
        let settings = Settings(defaults: defaults)
        self.settings = settings
        floating = FloatingState(settings: settings)
        scratchpad.onOpenChange = { [weak self] open in self?.activeSession?.followsCursor = open }
        jumpStorage.onProblem = { [weak self] in self?.toast($0) }
        for problem in [visits.problem, scratchpad.startupProblem, settings.startupProblem].compactMap({ $0 }) { toast(problem) }
        scratchpad.onProblem = { [weak self] in self?.toast($0) }
        settings.onProblem = { [weak self] in self?.toast($0) }
        // A second finger abandons the swipe or pull in progress: any drawer preview returns, nothing opens and no tab switches (GEST-69).
        contacts.onMultiTouch = { [weak self] in self?.endEdgePull() }
        client.onUnauthorized = { [weak self] in Task { @MainActor in self?.signOut() } }
        login.onSignedIn = { [weak self] in await self?.start() }
    }

    private var noticeTask: Task<Void, Never>?

    func toast(_ text: String) {
        notice = text
        toastHistory = Array(([ToastEntry(text: text, date: Date())] + toastHistory).prefix(Self.toastHistoryLimit))
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(2500))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    static let testStatusPoll = Duration.seconds(15)
    private var testStatusTask: Task<Void, Never>?

    private func pollTestStatus() {
        testStatusTask?.cancel()
        testStatusTask = Task { [weak self] in
            repeat {
                guard let self else { return }
                do { testStatus = try await client.get("api/test-status", as: TestStatus?.self) }
                catch is URLError { /* the Mac's server restarts and the phone leaves Wi-Fi between polls; the dot keeps its value */ }
                catch { testStatus = nil; Logger(subsystem: "dev.joy13975.pokemux", category: "test-status").error("test status unavailable: \(error.localizedDescription)") }
                try? await Task.sleep(for: Self.testStatusPoll)
            } while !Task.isCancelled
        }
    }

    func start() async {
        phase = .starting
        do {
            guard try await client.authenticated() else { signOut(); return }
            guard try await client.connected() else { signOut(); return }
            apply(tree: try await client.get("api/tree"))
            locked = false
            phase = .connected
            pollTestStatus()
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
        // The restart this app asked for drops every stream, and their "could not connect" toasts would read as a failed update.
        created.onToast = { [weak self] in if self?.updateProgress == nil { self?.toast($0) } }
        created.onUpdateStatus = { [weak self] in self?.applyUpdate($0) }
        created.holdsInterrupt = { [weak self, weak created] session in
            guard let self, let created, settings.record.confirmInterrupt else { return false }
            // Naming the tab and workspace at the moment of the request, so the confirmation lands on the same terminal (INPUT-33).
            let workspace = tree?.windows.flatMap(\.workspaces).first { $0.id == created.workspace }
            let tab = workspace?.panes.flatMap(\.surfaces).first { $0.id == created.surface }
            dialog = .interrupt(session: session, tab: tab?.title ?? "Terminal", workspace: workspace?.title ?? "Workspace")
            return true
        }
        created.onPaint = { [weak self] in if self?.search.isEmpty == false { self?.screenRevision += 1 } }
        sessions[surface] = created
        return created
    }

    func applyUpdate(_ status: UpdateStatus?) {
        guard updateProgress == nil else { return }
        let result = UpdateResult(status)
        updateOffer = result.kind != nil && result.dismissKey != settings.record.dismissedUpdate ? result : nil
    }

    func dismissUpdate() {
        guard let key = updateOffer?.dismissKey else { return }
        settings.update { $0.dismissedUpdate = key }
        updateOffer = nil
    }

    /// The Updates dialog asks the Mac for the status on demand; the result also refreshes the notice (NAV-110).
    func checkForUpdates() async -> UpdateResult {
        do {
            let status: UpdateStatus? = try await client.get("api/update-status")
            applyUpdate(status)
            return UpdateResult(status)
        } catch {
            updateOffer = nil
            return UpdateResult(title: "Couldn’t check for updates", body: error.localizedDescription)
        }
    }

    private struct Restarting: Decodable { var restarting: Bool }

    static let restartPoll: (every: Duration, limit: Duration) = (.milliseconds(1500), .seconds(120))

    /// Has the Mac pull, install and restart, then waits until the server answers with a different running build (NAV-111).
    func installUpdate(replacing running: String) async {
        guard updateProgress == nil else { return }
        updateFailure = nil; updateProgress = "Updating the Mac server…"
        defer { updateProgress = nil }
        do {
            _ = try await client.post("api/update", as: Restarting.self)
            updateProgress = "Restarting the Mac server…"
            let clock = ContinuousClock(), deadline = clock.now + Self.restartPoll.limit
            while clock.now < deadline {
                try await Task.sleep(for: Self.restartPoll.every)
                // The server is down while it restarts, so a failed request here is expected; the deadline reports a restart that never came.
                guard let status = try? await client.get("api/update-status", as: UpdateStatus.self), status.running != running else { continue }
                updateProgress = nil
                applyUpdate(status)
                toast("Mac server restarted. Now running \(status.running.prefix(8)).")
                return
            }
            throw PokemuxError.server(status: 504, message: "Pokemux did not come back. Check its log on the Mac.")
        } catch {
            updateFailure = error.localizedDescription
        }
    }

    /// The lowercase screen text received for a tab this session, for search (navigation.md NAV-16).
    func screenText(for surface: String) -> String? { sessions[surface]?.screenText }

    /// The tab on screen: input, the dock and the floating controls act on it, and its connection drives theirs.
    func show(_ session: TerminalSession) {
        activeSession = session
        // Switching to another terminal turns cursor following on only while the Scratchpad is open (TERM-82).
        session.followsCursor = scratchpad.isOpen
        connected = session.connected
        session.onConnection = { [weak self, weak session] up in
            guard let self, activeSession === session else { return }
            connected = up
            if !up { keyboard.modifiers = ModifierState() }
        }
    }

    func hide(_ session: TerminalSession) {
        session.onConnection = nil
        if activeSession === session { activeSession = nil; if desktop == nil { connected = false } }
    }

    /// Opening Remote Desktop closes block selection, releases phone sizing, closes the terminal stream, clears pending modifiers and
    /// folds the cursor wings; the keyboard starts hidden (NAV-129, TERM-137).
    func openDesktop() {
        guard desktop == nil else { return }
        activeSession?.view?.closeSelection()
        activeSession?.releaseSizing()
        closeDrawers()
        dialog = nil
        floating.closeWings()
        keyboard.modifiers = ModifierState()
        keyboard.wanted = false
        let session = DesktopSession(client: client) { [settings] in (settings.record.desktopPanSensitivity, settings.record.desktopPinchSensitivity) }
        session.onKeyDelivered = { [weak self] in self?.floating.delivered(key: $0) }
        session.onReadyChange = { [weak self] ready in
            self?.connected = ready
            if !ready { self?.keyboard.modifiers = ModifierState() }
        }
        desktop = session
        connected = false
        session.open()
    }

    /// Leaving Remote Desktop shows the terminal again; typing stays on if it was (NAV-131).
    func closeDesktop() {
        guard let session = desktop else { return }
        session.close()
        desktop = nil
        keyboard.modifiers = ModifierState()
        connected = activeSession?.connected ?? false
    }

    /// Back to the sign-in screen, with the drawers (Lock sits in one) and anything open over the terminals closed. Sign-in starts by itself
    /// only when the session was lost, not when the user chose Lock.
    func signOut() {
        testStatusTask?.cancel(); testStatusTask = nil; testStatus = nil
        sessions.values.forEach { $0.deactivate() }
        readerTabs.removeAll()
        composition = nil
        sessions.removeAll()
        dialog = nil
        closeDrawers()
        pendingVisit?.cancel()
        endEdgePull()
        phase = .signedOut
        if !locked { login.start() }
    }

    /// The user chose Lock and has not signed in since: streams that learn the session ended must not open the sign-in sheet.
    private var locked = false

    /// Lock: release phone sizing while the session is still valid, then end it (NAV-121).
    func logout() async {
        locked = true
        for session in sessions.values { await session.releaseFit() }
        try? await client.post("api/logout", as: PokemuxClient.Empty.self)
        HTTPCookieStorage.shared.cookies(for: client.origin)?.forEach(HTTPCookieStorage.shared.deleteCookie)
        tree = nil
        signOut()
    }

    // MARK: Tree and selection

    /// Applies a tree the same way whether it came from a request or the stream (NAV-86). The current workspace and tab stay selected;
    /// when one is gone the first of the selected window follows, then the first of any window (NAV-68, NAV-69).
    func apply(tree: Tree) {
        self.tree = tree
        #if DEBUG
        if let start = pendingStart { pendingStart = nil; workspaceId = start.workspace; surfaceId = start.surface }
        #endif
        let workspaces = tree.windows.flatMap(\.workspaces)
        if windowId.flatMap({ id in tree.windows.first { $0.id == id } }) == nil {
            windowId = (workspaceId.flatMap(window(owning:)) ?? tree.windows.first)?.id
        }
        if workspaceId.flatMap({ id in workspaces.first { $0.id == id } }) == nil {
            workspaceId = window?.workspaces.first?.id ?? workspaces.first?.id
        }
        let alive = Set(workspaces.flatMap(\.panes).flatMap(\.surfaces).map(\.id))
        readerTabs.formIntersection(alive)
        for (surface, session) in sessions where !alive.contains(surface) { session.deactivate(); sessions[surface] = nil }
        let tabs = self.tabs
        if surfaceId.flatMap({ id in tabs.first { $0.id == id } }) == nil { surfaceId = workspace.flatMap(openingTab)?.id }
        readShownTab()
    }

    /// Tabs whose `read-tab` is under way, so a tree arriving meanwhile does not ask again.
    private var reading = Set<String>()

    /// The tab on screen while the app is in front has been read: cmux marks its notices and its workspace's read, so the dots and the inbox
    /// clear on every device (NAV-81).
    func readShownTab() {
        guard desktop == nil, UIApplication.shared.applicationState == .active, let workspaceId, let owner = window(owning: workspaceId),
              let tab = currentTab?.id, !reading.contains(tab),
              SidebarLayout.readingClears(tab, in: workspaceId, notifications: tree?.notifications ?? []) else { return }
        reading.insert(tab)
        Task {
            defer { reading.remove(tab) }
            do { try await manage(["action": "read-tab", "window_id": owner.id, "workspace_id": workspaceId, "surface_id": tab]) } catch { toast(error.localizedDescription) }
        }
    }

    var windows: [TreeWindow] { tree?.windows ?? [] }
    var window: TreeWindow? { windows.first { $0.id == windowId } ?? windows.first }
    private func window(owning workspace: String) -> TreeWindow? { windows.first { $0.workspaces.contains { $0.id == workspace } } }
    var workspace: TreeWorkspace? { windows.flatMap(\.workspaces).first { $0.id == workspaceId } }
    /// Every tab of the workspace, terminal or not: panes in cmux order, tabs in cmux order, empty panes skipped (NAV-61).
    var tabs: [TreeSurface] { workspace?.panes.filter { !$0.surfaces.isEmpty }.flatMap(\.surfaces) ?? [] }
    var currentTab: TreeSurface? { tabs.first { $0.id == surfaceId } }

    func groupId(ofWorkspace id: String?) -> String? {
        guard let id else { return nil }
        return windows.flatMap(\.groups).first { $0.contains(id) }?.id
    }

    /// The tab one step from the current one, or nil at either end.
    func adjacentTab(_ direction: Int) -> TreeSurface? {
        guard let index = tabs.firstIndex(where: { $0.id == surfaceId }), tabs.indices.contains(index + direction) else { return nil }
        return tabs[index + direction]
    }

    /// A selection opening closes what it covers: the dialogs, the sidebar, the wings and the pills (TERM-107, FLOAT-95, FLOAT-96).
    func selectionChanged(_ open: Bool) {
        blockSelecting = open
        if open { dialog = nil; sidebarOpen = false; floating.closeWings(); floating.collapse() }
    }

    func openDrawer(_ edge: SwipeZones.Edge) {
        activeSession?.view?.closeSelection()
        dialog = nil
        sidebarOpen = edge == .left
        menuOpen = edge == .right
        if edge == .right || edge == .left { floating.closeWings() }
    }

    /// The sidebar is open or being pulled out (the update notice is hidden then, STYLE-158).
    var sidebarVisible: Bool {
        if case .drawer(.left, _, _, _) = swipe { return true }
        return sidebarOpen
    }

    /// What the keyboard was showing for when a drawer took it away: the terminal's typing, and the Scratchpad editor.
    private var stowedKeyboard: (terminal: Bool, scratchpad: Bool)?

    /// A drawer cannot sit above the system keyboard, so the keyboard steps aside while a drawer is out or being pulled, and comes back when
    /// it is gone. Modifiers stay as they are (this is not the toggle's hide). Updated whenever a drawer or a pull changes.
    private func stowKeyboardForDrawers() {
        var pulling = pulledEdge != nil
        if case .drawer = swipe { pulling = true }
        let covering = sidebarOpen || menuOpen || pulling
        if covering, stowedKeyboard == nil, keyboard.active || scratchpad.editing {
            stowedKeyboard = (keyboard.wanted, scratchpad.editing)
            keyboard.wanted = false
            scratchpad.editing = false
        } else if !covering, let stowed = stowedKeyboard {
            stowedKeyboard = nil
            keyboard.wanted = stowed.terminal
            scratchpad.editing = stowed.scratchpad
        }
    }

    /// An edge pull in progress: which drawer, and whether releasing now opens it.
    private(set) var pulledEdge: SwipeZones.Edge?
    private(set) var edgePullOpens = false

    func pullEdge(_ edge: SwipeZones.Edge, distance: CGFloat, opens: Bool) {
        guard !contacts.multiTouch else { return }
        pulledEdge = edge; edgePullOpens = opens
        swipe = .drawer(edge, distance: distance, opens: opens, fade: 1)
    }

    func endEdgePull() {
        pulledEdge = nil; edgePullOpens = false; pullTargets = nil
        swipe = .idle
    }

    func closeDrawers() { sidebarOpen = false; menuOpen = false }

    private var availableJumps: [String: JumpDestination] {
        let excluded = [surfaceId, adjacentTab(-1)?.id, adjacentTab(1)?.id]
        var result = [String: JumpDestination]()
        for workspace in windows.flatMap(\.workspaces) {
            for tab in workspace.panes.flatMap(\.surfaces) where !excluded.contains(tab.id) {
                result[tab.id] = JumpDestination(workspace: workspace.id, surface: tab.id,
                    workspaceTitle: workspace.title, title: tabLabel(tab.title))
            }
        }
        return result
    }

    private var jumpChoices: [JumpSlot: JumpDestination] {
        guard let surfaceId else { return [:] }
        let available = availableJumps
        return history.choices(from: surfaceId, eligible: Set(available.keys)).compactMapValues { available[$0] }
    }

    var jumpDestinations: [JumpDestination] {
        let choices = jumpChoices
        return JumpSlot.allCases.compactMap { choices[$0] }
    }

    private func recordVisit() {
        pendingVisit?.cancel()
        pullTargets = nil
        guard let surfaceId else { return }
        if passingThrough {
            pendingVisit = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { return }
                self?.recordVisit()
            }
            return
        }
        history.visit(surfaceId, eligible: previousEligible)
        previousEligible = Set(availableJumps.keys)
        jumpStorage.save(history)
    }

    func handleSwipe(_ event: Swipe, shortSide: CGFloat) {
        func state(_ dx: CGFloat, _ dy: CGFloat) -> SwipeZones.State {
            SwipeZones.state(dx: dx, shortSide: shortSide, hasPrevious: adjacentTab(-1) != nil, hasNext: adjacentTab(1) != nil,
                dy: dy, choices: pullTargets ?? [:])
        }
        if contacts.multiTouch { endEdgePull(); return }
        switch event {
        case .moved(let dx, let dy):
            if pullTargets == nil { pullTargets = jumpChoices }
            swipe = state(dx, dy)
        case .ended(let dx, let dy):
            guard pullTargets != nil else { return }
            let result = state(dx, dy)
            withAnimation(Motion.settle) {
                endEdgePull()
                switch result {
                case .jump(let target, _, _, true):
                    guard availableJumps[target.surface]?.workspace == target.workspace else {
                        toast("Jump destination no longer available")
                        return
                    }
                    select(workspace: target.workspace, tab: target.surface)
                case .tab(let direction, _, true, _):
                    passingThrough = true
                    surfaceId = adjacentTab(direction)?.id
                    passingThrough = false
                case .drawer(let edge, _, true, _): openDrawer(edge)
                default: break
                }
            }
        case .cancelled:
            endEdgePull()
        }
    }

    func needsAttention(_ workspace: TreeWorkspace) -> Bool {
        SidebarLayout.needsAttention(workspace, notifications: tree?.notifications ?? [])
    }

    /// The tab a workspace opens on: the one last shown there while it is still open, else cmux's selected tab in its first pane with tabs
    /// (NAV-29, NAV-29a).
    private func openingTab(of workspace: TreeWorkspace) -> TreeSurface? {
        let surfaces = workspace.panes.flatMap(\.surfaces), pane = workspace.panes.first { !$0.surfaces.isEmpty }
        return [lastTab[workspace.id], pane?.selectedSurfaceId].compactMap { $0 }.lazy.compactMap { id in surfaces.first { $0.id == id } }.first
            ?? pane?.surfaces.first
    }

    func hasUnread(tab: String, in workspace: String) -> Bool {
        SidebarLayout.tabHasUnread(tab, in: workspace, notifications: tree?.notifications ?? [])
    }

    /// Workspaces in every window that need attention (the Inbox badge, NAV-59).
    var attentionCount: Int { windows.flatMap(\.workspaces).filter(needsAttention).count }

    /// Choosing a window selects its first workspace, or none, and closes the sidebar (NAV-11).
    func select(window id: String) {
        guard let target = windows.first(where: { $0.id == id }) else { return }
        windowId = id
        workspaceId = target.workspaces.first?.id
        surfaceId = nil
        if let tree { apply(tree: tree) }
        closeDrawers()
    }

    /// Selecting a workspace makes it current with its current tab and closes the sidebar (NAV-29).
    func select(workspace id: String, tab: String? = nil) {
        workspaceId = id
        if let tab, tabs.contains(where: { $0.id == tab }) { surfaceId = tab }
        else {
            surfaceId = nil
            if let tree { apply(tree: tree) }
        }
        closeDrawers()
    }

    // MARK: Creating and renaming (navigation.md NAV-35 to NAV-44)

    private struct Created: Decodable { var workspaceId: String?; var createdWorkspaceId: String?; var surfaceId: String?; var viewportGeneration: Int? }
    private struct RecoveredTab: Decodable { var windowId: String?; var workspaceId: String; var surfaceId: String }

    private func reloadTree() async throws { apply(tree: try await client.get("api/tree")) }

    @discardableResult
    private func manage(_ fields: [String: Any]) async throws -> Created {
        let created: Created = try await client.post("api/manage", fields)
        try await reloadTree()
        return created
    }

    /// A valid drop sends `move-workspace` and reloads the tree; a failure shows a toast (NAV-55).
    func moveWorkspace(_ move: WorkspaceDrop.Move) async {
        guard connected, let window else { return }
        do {
            var body: [String: Any] = ["action": "move-workspace", "window_id": window.id, "workspace_id": move.workspace,
                                       "group_id": move.group as Any? ?? NSNull(), "before_workspace_id": move.before as Any? ?? NSNull(), "move_group": move.moveGroup]
            if let pinned = move.pinned { body["pinned"] = pinned }
            try await manage(body)
            if let window = self.window, !WorkspaceDrop.pinApplied(move, in: window) {
                toast("Moved, but the Mac's Pokemux did not change the pin. Restart it on the version that supports pinning.")
            }
        } catch { toast(error.localizedDescription) }
    }

    func setPinned(workspace: TreeWorkspace, _ pinned: Bool) async {
        guard connected, let window else { return }
        do { try await manage(["action": "set-pinned", "window_id": window.id, "workspace_id": workspace.id, "pinned": pinned]) }
        catch { toast(error.localizedDescription) }
    }

    func showCreateChooser() {
        guard let window else { return }
        dialog = .create(window: window.id, group: groupId(ofWorkspace: workspaceId))
    }

    /// The window is captured when the prompt opens; the group is the one the flow started in.
    func startNewWorkspace(window: String, group: String?) {
        dialog = .name(NamePrompt(title: "New workspace", text: "New workspace", submit: "Create") { [weak self] name in
            guard let self else { return }
            let created = try await manage(["action": "new-workspace", "window_id": window, "group_id": group as Any? ?? NSNull(), "name": name])
            if let id = created.workspaceId ?? created.createdWorkspaceId { select(workspace: id) }
        })
    }

    func startNewGroup(window: String) {
        dialog = .name(NamePrompt(title: "New workspace group", text: "", submit: "Save name", limit: 120) { [weak self] name in
            try await self?.manage(["action": "new-group", "window_id": window, "name": name])
        })
    }

    func startRename(workspace: TreeWorkspace, window: String) {
        if windows.flatMap(\.groups).contains(where: { $0.anchor == workspace.id }) {
            dialog = nil; toast("Rename the group to rename its anchor"); return
        }
        dialog = .name(NamePrompt(title: "Rename workspace", text: workspace.title, submit: "Save name", limit: 120) { [weak self] name in
            try await self?.manage(["action": "rename-workspace", "window_id": window, "workspace_id": workspace.id, "name": name])
        })
    }

    func startRename(group: TreeGroup, window: String) {
        dialog = .name(NamePrompt(title: "Rename group", text: group.name, submit: "Save name", limit: 120) { [weak self] name in
            try await self?.manage(["action": "rename-group", "window_id": window, "group_id": group.id, "name": name])
        })
    }

    func close(workspace id: String, window: String) async throws {
        try await manage(["action": "close-workspace", "window_id": window, "workspace_id": id, "confirmed": true])
    }

    /// "New terminal tab": closes the drawer, captures the window and workspace now, then creates the tab (NAV-91, NAV-92).
    func startNewTab() {
        guard let workspace else { return }
        closeDrawers()
        dialog = .name(NamePrompt(title: "New terminal tab", text: "Terminal", submit: "Create") { [weak self] name in
            guard let self else { return }
            let surface = try await createTerminal(in: workspace.id, name: name)
            select(workspace: workspace.id, tab: surface)
        })
    }

    func createTerminal(in workspace: String, name: String) async throws -> String {
        guard let window = window(owning: workspace) else { throw PokemuxError.badResponse }
        var fields: [String: Any] = ["action": "new-tab", "window_id": window.id, "workspace_id": workspace, "name": name]
        if let known = sizing.known { fields["fit"] = ["columns": known.columns, "rows": known.rows, "client_id": sizing.clientId, "generation": sizing.next()] }
        let created = try await manage(fields)
        sizing.raise(to: created.viewportGeneration ?? 0)
        guard let id = created.surfaceId else { throw PokemuxError.badResponse }
        return id
    }

    /// Reopens the tab closed last in the selected workspace, switching to it (NAV-93 to NAV-95).
    func recoverClosedTab() async {
        guard let workspaceId, let window = window(owning: workspaceId), !recovering else { return }
        recovering = true
        defer { recovering = false }
        do {
            let restored: RecoveredTab = try await client.post("api/manage", ["action": "recover-tab", "window_id": window.id, "workspace_id": workspaceId])
            try await reloadTree()
            guard let tab = tree?.windows.flatMap(\.workspaces).first(where: { $0.id == restored.workspaceId })?.panes.flatMap(\.surfaces).first(where: { $0.id == restored.surfaceId }) else {
                toast("The recovered tab is no longer available."); return
            }
            closeDrawers()
            if let restoredWindow = restored.windowId, windows.contains(where: { $0.id == restoredWindow }) { windowId = restoredWindow }
            select(workspace: restored.workspaceId, tab: tab.id)
        } catch { toast(error.localizedDescription) }
    }

    // MARK: Tabs (navigation.md NAV-71 to NAV-78)

    func startRename(tab: TreeSurface, workspace: String) {
        dialog = .name(NamePrompt(title: "Rename tab", text: tab.title, submit: "Save name", limit: 120) { [weak self] name in
            guard let self else { return }
            try await client.action("rename", workspace: workspace, surface: tab.id, ["name": name], as: PokemuxClient.Empty.self)
            try await reloadTree()
        })
    }

    func close(tab: String, workspace: String) async throws {
        try await client.action("close", workspace: workspace, surface: tab, as: PokemuxClient.Empty.self)
        try await reloadTree()
    }

    /// A drag released on a tab sends `reorder` while connected; the moved tab then becomes the selected one and modifiers clear (NAV-74).
    func dropTab(_ tab: String, on drop: TabDrop.Drop) async {
        guard connected, let workspace = workspaceId else { return }
        do {
            try await reorder(tab: tab, workspace: workspace, reference: drop.reference, after: drop.after)
            keyboard.modifiers = ModifierState()
            surfaceId = tab
        } catch { toast(error.localizedDescription) }
    }

    /// Moves a tab before or after a sibling in its pane (NAV-76).
    func reorder(tab: String, workspace: String, reference: String, after: Bool) async throws {
        try await client.action("reorder", workspace: workspace, surface: tab, ["reference_surface_id": reference, "after": after], as: PokemuxClient.Empty.self)
        try await reloadTree()
    }

    // MARK: Inbox (navigation.md NAV-82 to NAV-84)

    struct InboxRow: Identifiable {
        var workspace: TreeWorkspace, tab: TreeSurface, title: String
        var id: String { workspace.id + tab.id + title }
    }

    /// One row per tab with an unread notice; a workspace-level notice attaches to the workspace's current tab.
    var inboxRows: [InboxRow] {
        guard let tree else { return [] }
        return tree.notifications.filter { !$0.isRead }.compactMap { note in
            guard let workspace = tree.windows.flatMap(\.workspaces).first(where: { $0.id == note.workspaceId }) else { return nil }
            let surfaces = workspace.panes.flatMap(\.surfaces)
            let tab = note.surfaceId.flatMap { id in surfaces.first { $0.id == id } }
                ?? (workspace.id == workspaceId ? currentTab : nil) ?? openingTab(of: workspace)
            return tab.map { InboxRow(workspace: workspace, tab: $0, title: note.title) }
        }
    }
}
