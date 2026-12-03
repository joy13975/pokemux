import SwiftUI

struct RootView: View {
    @StateObject private var model = AppModel()
    private let sidebarWidth: CGFloat = 300

    private var pulledDistance: CGFloat {
        if case .drawer(let distance, _) = model.swipe { return distance }
        return 0
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Theme.chrome.ignoresSafeArea()
            content
            if model.sidebarOpen || pulledDistance > 0 {
                let progress = model.sidebarOpen ? 1 : min(1, pulledDistance / sidebarWidth)
                Color.black.opacity(0.45 * progress).ignoresSafeArea().onTapGesture { withAnimation(.easeOut(duration: 0.2)) { model.sidebarOpen = false } }
                Sidebar(model: model) { withAnimation(.easeOut(duration: 0.2)) { model.sidebarOpen = false } }
                    .frame(width: sidebarWidth)
                    .offset(x: model.sidebarOpen ? 0 : pulledDistance - sidebarWidth)
                    .transition(.move(edge: .leading))
            }
            if case .tab(let direction, let progress, let armed) = model.swipe, let tab = model.adjacentTab(direction) {
                SwipeChip(title: tab.title.isEmpty ? "Terminal" : tab.title, progress: progress, armed: armed, leading: direction < 0)
                    .frame(maxWidth: .infinity, alignment: direction < 0 ? .leading : .trailing)
            }
        }
        .preferredColorScheme(.dark)
        .task { await model.start() }
        .onChange(of: model.login.signedInGeneration) { _, _ in Task { await model.start() } }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .starting:
            ProgressView().tint(Theme.ink)
        case .signedOut:
            message("Sign in to your Mac's Pokemux", detail: model.login.failure, action: ("Sign in", model.login.start))
        case .failed(let reason):
            message("Can't reach Pokemux", detail: reason, action: ("Retry", { Task { await model.start() } }))
        case .connected:
            VStack(spacing: 0) {
                TopBar(model: model) { withAnimation(.easeOut(duration: 0.2)) { model.sidebarOpen = true } }
                if let workspace = model.workspaceId, let surface = model.surfaceId {
                    TerminalPane(model: model, workspace: workspace, surface: surface).id(surface)
                } else {
                    Spacer(minLength: 0)
                    Text("No terminal in this workspace").foregroundStyle(Theme.muted)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func message(_ title: String, detail: String?, action: (String, () -> Void)) -> some View {
        VStack(spacing: 14) {
            Text(title).font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
            if let detail { Text(detail).font(.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center) }
            Button(action.0, action: action.1).buttonStyle(.borderedProminent)
        }
        .padding(24)
    }
}

struct TerminalPane: View {
    @StateObject private var session: TerminalSession
    @ObservedObject private var keyboard: KeyboardState
    private weak var model: AppModel?

    init(model: AppModel, workspace: String, surface: String) {
        keyboard = model.keyboard
        self.model = model
        _session = StateObject(wrappedValue: TerminalSession(
            client: model.client, workspace: workspace, surface: surface,
            onTree: { [weak model] in model?.apply(tree: $0) }, onSignedOut: { [weak model] in model?.signOut() }))
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                TerminalScreen(session: session, keyboard: keyboard) { [weak model] event, shortSide in model?.handleSwipe(event, shortSide: shortSide) }
                if let status = session.status {
                    Text(status).font(.footnote).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Theme.raised, in: Capsule()).padding(.bottom, 8)
                }
            }
            if keyboard.wanted { ShortcutStrip(keyboard: keyboard, session: session) }
        }
        .background {
            Color(red: Double(session.grid.background.red) / 255, green: Double(session.grid.background.green) / 255, blue: Double(session.grid.background.blue) / 255)
                .ignoresSafeArea()
        }
        .onAppear { session.start() }
        .onDisappear { session.stop() }
    }
}

/// Names the tab a swipe is heading to; it fills with the accent color once releasing will switch to it.
struct SwipeChip: View {
    let title: String
    let progress: CGFloat
    let armed: Bool
    let leading: Bool

    var body: some View {
        Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            .foregroundStyle(armed ? Color.black : Theme.ink)
            .padding(.horizontal, 14).frame(height: 56)
            .background(armed ? Theme.accent : Theme.raised, in: Capsule())
            .opacity(0.36 + 0.64 * progress)
            .padding(leading ? .leading : .trailing, 8)
            .allowsHitTesting(false)
            .accessibilityIdentifier("swipe-chip")
    }
}
