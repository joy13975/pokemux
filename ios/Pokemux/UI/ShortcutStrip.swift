import SwiftUI

/// Keys a phone keyboard lacks, in one row right above the keyboard. Ctrl arms the next typed key; a second tap locks it.
struct ShortcutStrip: View {
    @ObservedObject var keyboard: KeyboardState
    let session: TerminalSession

    var body: some View {
        HStack(spacing: 2) {
            key("Esc") { session.send(.key("Escape")) }
            ctrl
            key("Tab") { session.send(.key("Tab")) }
            Spacer(minLength: 0)
            arrow("arrow.left", "Left"); arrow("arrow.down", "Down"); arrow("arrow.up", "Up"); arrow("arrow.right", "Right")
            Spacer(minLength: 0)
            Button { keyboard.wanted = false } label: { Image(systemName: "keyboard.chevron.compact.down").frame(width: 44, height: 36) }
                .accessibilityIdentifier("hide-keyboard")
        }
        .font(.system(size: 14, weight: .medium))
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 6)
        .frame(height: 36)
        .background(Theme.chrome)
    }

    private func key(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(minWidth: 44, minHeight: 36) }
    }

    private func arrow(_ symbol: String, _ name: String) -> some View {
        Button { session.send(.key(name)) } label: { Image(systemName: symbol).frame(width: 40, height: 36) }
            .accessibilityLabel(name)
    }

    private var ctrl: some View {
        let state = keyboard.modifiers.ctrl
        return Button { keyboard.modifiers.tapCtrl() } label: {
            Text("Ctrl").frame(minWidth: 44, minHeight: 36)
                .background(state == .off ? .clear : Theme.accent.opacity(state == .locked ? 0.55 : 0.3), in: RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityIdentifier("ctrl")
    }
}
