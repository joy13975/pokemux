import SwiftUI

struct RootView: View {
    @StateObject private var model = AppModel()
    @State private var sidebarOpen = false
    private let sidebarWidth: CGFloat = 300

    var body: some View {
        ZStack(alignment: .leading) {
            Theme.chrome.ignoresSafeArea()
            content
            if sidebarOpen {
                Color.black.opacity(0.45).ignoresSafeArea().onTapGesture { withAnimation(.easeOut(duration: 0.2)) { sidebarOpen = false } }
                    .transition(.opacity)
                Sidebar(model: model) { withAnimation(.easeOut(duration: 0.2)) { sidebarOpen = false } }
                    .frame(width: sidebarWidth)
                    .transition(.move(edge: .leading))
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
                TopBar(model: model) { withAnimation(.easeOut(duration: 0.2)) { sidebarOpen = true } }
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

    init(model: AppModel, workspace: String, surface: String) {
        keyboard = model.keyboard
        _session = StateObject(wrappedValue: TerminalSession(
            client: model.client, workspace: workspace, surface: surface,
            onTree: { [weak model] in model?.apply(tree: $0) }, onSignedOut: { [weak model] in model?.signOut() }))
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                TerminalScreen(session: session, keyboard: keyboard)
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
