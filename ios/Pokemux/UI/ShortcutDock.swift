import SwiftUI

/// `.inputdock`: the web client's default shortcut keys in two rows that scroll sideways, an Enter key at the right, and the keyboard key under it.
struct ShortcutDock: View {
    @ObservedObject var keyboard: KeyboardState
    let session: TerminalSession

    private enum Item: Hashable {
        case named(label: String, key: String)
        case icon(symbol: String, key: String, label: String)
        case modifier(Modifier)
        case chord(String)
        case text(String)
        case paste
    }

    /// Column-major, two to a column, like `defaultKeyGroups` (Ctrl-C is the danger key); the arrow keys and Paste follow them.
    private let items: [Item] = [
        .named(label: "Esc", key: "Escape"), .icon(symbol: "arrow.right.to.line", key: "Tab", label: "Tab"),
        .modifier(.ctrl), .modifier(.alt), .modifier(.shift), .icon(symbol: "delete.left", key: "Backspace", label: "Del"),
        .chord("C"), .chord("A"), .chord("E"), .chord("W"), .chord("U"), .chord("K"),
        .modifier(.cmd), .text("`"),
        .icon(symbol: "arrow.up", key: "Up", label: "Up"), .icon(symbol: "arrow.down", key: "Down", label: "Down"),
        .icon(symbol: "arrow.left", key: "Left", label: "Left"), .icon(symbol: "arrow.right", key: "Right", label: "Right"),
        .paste, .named(label: "Home", key: "Home"),
    ]

    private let keyWidth: CGFloat = 52, keyHeight: CGFloat = 36, gap: CGFloat = 2, actionWidth: CGFloat = 69

    var body: some View {
        VStack(spacing: gap) {
            HStack(spacing: gap) {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHGrid(rows: [GridItem(.fixed(keyHeight), spacing: gap), GridItem(.fixed(keyHeight), spacing: gap)], spacing: gap) {
                        ForEach(items, id: \.self) { keyView($0) }
                    }
                }
                .frame(height: keyHeight * 2 + gap)
                Button { session.send(.key(InputRouting.key("Enter", modifiers: keyboard.modifiers.consume()))) } label: {
                    Text("Enter").font(.system(size: 12, design: .monospaced)).frame(width: actionWidth, height: keyHeight * 2 + gap).modifier(KeyChrome())
                }
            }
            HStack {
                Spacer()
                Button { keyboard.wanted = false } label: {
                    Image(systemName: "keyboard").font(.system(size: 18)).frame(width: actionWidth, height: keyHeight).modifier(KeyChrome())
                }
                .accessibilityIdentifier("hide-keyboard")
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 4).padding(.vertical, 4)
        .background(Theme.chrome)
        .overlay(alignment: .top) { Theme.line.frame(height: 1) }
    }

    @ViewBuilder private func keyView(_ item: Item) -> some View {
        switch item {
        case .named(let label, let key):
            Button { session.send(.key(InputRouting.key(key, modifiers: keyboard.modifiers.consume()))) } label: { keyLabel { Text(label) } }
        case .icon(let symbol, let key, let label):
            Button { session.send(.key(InputRouting.key(key, modifiers: keyboard.modifiers.consume()))) } label: { keyLabel { Image(systemName: symbol) } }
                .accessibilityLabel(label)
        case .modifier(let modifier):
            modifierKey(modifier)
        case .chord(let letter):
            Button { session.send(.key("Ctrl-" + letter.lowercased())) } label: {
                keyLabel { HStack(spacing: 1) { Image(systemName: "chevron.up").font(.system(size: 9, weight: .bold)); Text(letter) } }
                    .foregroundStyle(letter == "C" ? Theme.red : Theme.ink)
            }
            .accessibilityLabel("Ctrl-\(letter)")
        case .text(let text):
            Button { InputRouting.route(text, modifiers: keyboard.modifiers.consume()).forEach(session.send) } label: { keyLabel { Text(text) } }
        case .paste:
            Button { session.pasteFromClipboard() } label: { keyLabel { Image(systemName: "doc.on.clipboard") } }.accessibilityLabel("Paste")
        }
    }

    private func modifierKey(_ modifier: Modifier) -> some View {
        let mode = keyboard.modifiers.mode(modifier)
        let symbol = ["Ctrl": "chevron.up", "Alt": "option", "Shift": "shift", "Cmd": "command"][modifier.rawValue]!
        return Button { keyboard.modifiers.tap(modifier) } label: {
            keyLabel { Image(systemName: symbol) }
                .foregroundStyle(mode == .locked ? Theme.ink : mode == .once ? Theme.blue : Theme.ink)
                .background(mode == .locked ? Theme.action : mode == .once ? Theme.wash : Theme.paper, in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(mode == .once ? Theme.blue : Theme.line, lineWidth: 1))
                .overlay(alignment: .bottomTrailing) { if mode == .locked { Image(systemName: "lock.fill").font(.system(size: 8)).padding(3) } }
        }
        .accessibilityLabel(modifier.rawValue).accessibilityIdentifier(modifier.rawValue.lowercased())
    }

    private func keyLabel<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content().font(.system(size: 12, design: .monospaced)).frame(width: keyWidth, height: keyHeight).modifier(KeyChrome())
    }
}

/// `.key`: paper background, hairline border, 4 pt corners.
private struct KeyChrome: ViewModifier {
    func body(content: Content) -> some View {
        content.background(Theme.paper, in: RoundedRectangle(cornerRadius: 4)).overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.line, lineWidth: 1))
    }
}
