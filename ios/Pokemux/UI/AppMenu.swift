import SwiftUI

/// The web client's right-hand "Pokemux" drawer (`appMenu`): `.dialog` with `.menusection` groups of `.menuaction` buttons.
struct AppMenu: View {
    @ObservedObject var model: AppModel
    var close: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                section("Terminal", last: false) {
                    if model.currentTab?.type == "terminal" {
                        action(model.showingReader ? "Show terminal" : "Read conversation") { close(); model.toggleReader() }
                    }
                    action("Capture idea") { close(); model.composition = .idea }
                    action("New terminal tab") { model.startNewTab() }
                    action(model.recovering ? "Recovering…" : "Recover last closed tab", enabled: model.connected && !model.recovering) { Task { await model.recoverClosedTab() } }
                    action("Keyboard shortcuts") { close(); model.keyboard.panelOpen = true }
                    if let session = model.activeSession { FitToggle(session: session, close: close) }
                }
                section("App", last: true) {
                    action("Settings") { close(); model.dialog = .settings }
                    action("Updates") { close(); model.dialog = .updates }
                    action("Review changes") { close(); model.dialog = .review }
                    action("Toast history") { close(); model.dialog = .toasts }
                }
            }
            .padding(18)
        }
        .overlay(alignment: .topTrailing) {
            Button(action: close) { Image(systemName: "xmark") }
                .buttonStyle(IconButtonStyle())
                .accessibilityLabel("Close")
        }
        .background(Theme.paper.ignoresSafeArea())
        .overlay(alignment: .leading) { Theme.line.frame(width: 1).ignoresSafeArea() }
        .accessibilityIdentifier("app-menu")
    }

    /// `.menusection`: 6 pt above, 12 pt below, hairline between sections; `h3` is 11 pt muted.
    private func section<Content: View>(_ title: String, last: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 11)).foregroundStyle(Theme.muted).padding(.bottom, 8)
            VStack(spacing: 5, content: content)
        }
        .padding(.top, 6).padding(.bottom, last ? 0 : 12)
        .overlay(alignment: .bottom) { if !last { Theme.line.frame(height: 1) } }
    }

    /// `menuPhoneFit`: releases the phone size while it is fitted, and fits the terminal to the phone otherwise (TERM-138).
    private struct FitToggle: View {
        @ObservedObject var session: TerminalSession
        var close: () -> Void

        var body: some View {
            Button {
                close()
                if session.fitActive { session.releaseSizing() } else { session.fitToPhone() }
            } label: {
                Text(session.fitActive ? "Release phone sizing" : "Fit terminal to phone").font(.system(size: 12)).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(Theme.paper, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.line, lineWidth: 1))
            }
        }
    }

    /// `.menuaction`: 44 pt tall, paper background, hairline border, 7 pt corners, 12 pt text.
    private func action(_ title: String, enabled: Bool = true, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(title).font(.system(size: 12)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(Theme.paper, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.line, lineWidth: 1))
        }
        .disabled(!enabled).opacity(enabled ? 1 : 0.45)
    }
}
