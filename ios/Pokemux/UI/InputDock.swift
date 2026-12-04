import SwiftUI

/// Sizes of the input dock (`--dock-*`, `--shortcut-*` and `--rail-*` in index.html).
enum DockMetrics {
    static let keyHeight: CGFloat = 36, landscapeTypingKeyHeight: CGFloat = 32, gap: CGFloat = 2, minKeyWidth: CGFloat = 52
    static let actionWidth: CGFloat = 69, gripHeight: CGFloat = 26, padding: CGFloat = 4, railGutter: CGFloat = 54
    /// A drag this long commits a strip or Scratchpad step; a contact that moves less is a tap.
    static let commitDistance: CGFloat = 40, slop: CGFloat = 8

    /// Keys stretch so whole columns fill the dock's inner width (styling.md STYLE-108).
    static func keyWidth(dockWidth: CGFloat, gutter: CGFloat) -> CGFloat {
        let width = dockWidth - 2 * (gutter + padding)
        let columns = (width / (minKeyWidth + gap)).rounded(.up)
        return (width - (columns - 1) * gap) / columns
    }
}

/// The dock under a terminal: the shortcut strip with its grip, then the Scratchpad with its grip and the keyboard toggle beside both
/// grips (input.md "Dock layout", scratchpad.md "Layout").
struct InputDock: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings
    @ObservedObject var keyboard: KeyboardState
    @ObservedObject var scratchpad: Scratchpad
    /// The height of the terminal and the dock together, which bounds the Scratchpad.
    let space: CGFloat
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var stripPull: CGFloat?
    @State private var dockHeight: CGFloat = 0

    private var landscape: Bool { verticalSizeClass == .compact }
    /// Settings "Shortcut rows" (1, 2 or 3, default 2); landscape always uses 1 (INPUT-41).
    private var rows: Int { landscape ? 1 : model.settings.record.shortcutRows }
    private var keyHeight: CGFloat { landscape && keyboard.visible ? DockMetrics.landscapeTypingKeyHeight : DockMetrics.keyHeight }
    private var stripHeight: CGFloat { CGFloat(rows) * keyHeight + CGFloat(rows - 1) * DockMetrics.gap }
    private var gutter: CGFloat { landscape && keyboard.visible ? DockMetrics.railGutter : 0 }

    var body: some View {
        VStack(spacing: 0) {
            shortcutDock
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { dockHeight = $0 }
            ScratchpadLayer(model: model, settings: model.settings, keyboard: keyboard, scratchpad: scratchpad, space: space, dockAbove: dockHeight)
        }
        .padding(.horizontal, gutter)
        .background(Theme.chrome.ignoresSafeArea(edges: .bottom))
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.floating.dockHeight = $0 }
    }

    /// The strip, then its grip (`.inputdock`): it shrinks to the grip row while stowed, and follows the finger while pulled.
    private var shortcutDock: some View {
        let shownHeight = stripPull ?? (keyboard.stripShown ? stripHeight : 0)
        return VStack(spacing: 0) {
            ShortcutStrip(model: model, keyboard: keyboard, rows: rows, keyHeight: keyHeight, gutter: gutter)
                .frame(height: stripHeight, alignment: .top)
                .frame(height: shownHeight, alignment: .top)
                .clipped()
            grip(icon: .shortcuts, open: keyboard.stripShown, label: "Shortcuts")
                .onTapGesture { keyboard.stripShown.toggle() }
        }
        .padding([.top, .horizontal], DockMetrics.padding).padding(.bottom, DockMetrics.padding)
        .background(Theme.chrome)
        .overlay(alignment: .top) { Theme.line.frame(height: 1) }
        .simultaneousGesture(stripDrag)
        .accessibilityElement(children: .contain)
    }

    /// Down from the strip stows it and up from the grip shows it, committing at 40 (INPUT-53); a shorter drag springs back.
    private var stripDrag: some Gesture {
        DragGesture(minimumDistance: DockMetrics.slop)
            .onChanged { value in
                let dy = value.translation.height
                guard abs(dy) >= abs(value.translation.width) || stripPull != nil else { return }
                let start = keyboard.stripShown ? stripHeight : 0
                stripPull = min(max(0, start - dy), stripHeight)
            }
            .onEnded { value in
                defer { withAnimation(.easeOut(duration: 0.17)) { stripPull = nil } }
                guard stripPull != nil else { return }
                let dy = value.translation.height
                if keyboard.stripShown ? dy >= DockMetrics.commitDistance : -dy >= DockMetrics.commitDistance { keyboard.stripShown.toggle() }
            }
    }
}

/// `.dock-grip`: a row as wide as the dock minus the action column, with its drawer's icon in the middle.
func grip(icon: WebIcon.Name, open: Bool, label: String) -> some View {
    HStack(spacing: 0) {
        WebIcon(name: icon, size: 16)
            .foregroundStyle(open ? Theme.blue : Theme.muted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            .accessibilityAddTraits(.isButton)
        Color.clear.frame(width: DockMetrics.actionWidth)
    }
    .frame(height: DockMetrics.gripHeight)
}

/// `.keybar`: the default key groups in a grid that fills columns first and scrolls sideways, and a fixed Enter column (INPUT-39 to INPUT-43).
struct ShortcutStrip: View {
    @ObservedObject var model: AppModel
    @ObservedObject var keyboard: KeyboardState
    let rows: Int
    let keyHeight: CGFloat
    let gutter: CGFloat
    @State private var moreKeys = false

    /// `defaultKeyGroups` in index.html.
    static let keys = ["Esc", "Tab", "Ctrl", "Alt", "Shift", "Del", "Ctrl-C", "Ctrl-A", "Ctrl-E", "Ctrl-W", "Ctrl-U", "Ctrl-K", "Cmd", "`"]

    var body: some View {
        GeometryReader { proxy in
            let keyWidth = DockMetrics.keyWidth(dockWidth: proxy.size.width + 2 * (gutter + DockMetrics.padding), gutter: gutter)
            HStack(spacing: DockMetrics.gap) {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHGrid(rows: Array(repeating: GridItem(.fixed(keyHeight), spacing: DockMetrics.gap), count: rows), spacing: DockMetrics.gap) {
                        ForEach(Self.keys, id: \.self) { key in
                            Button { press(key) } label: { label(key).frame(width: keyWidth, height: keyHeight).modifier(keyChrome(key)) }
                                .buttonStyle(.plain).disabled(!model.connected).opacity(model.connected ? 1 : 0.45)
                                .accessibilityLabel(key)
                                .accessibilityIdentifier("key-\(key)")
                        }
                    }
                    .onGeometryChange(for: Bool.self) { geometry in
                        geometry.frame(in: .named("strip")).maxX > proxy.size.width - DockMetrics.actionWidth - DockMetrics.gap + 3
                    } action: { moreKeys = $0 }
                }
                .overlay(alignment: .trailing) { if moreKeys { moreKeysCue } }
                Button { press("Enter") } label: {
                    Text("Enter").font(.system(size: 12, design: .monospaced))
                        .frame(width: DockMetrics.actionWidth, height: proxy.size.height).modifier(keyChrome("Enter"))
                }
                .buttonStyle(.plain).disabled(!model.connected).opacity(model.connected ? 1 : 0.45)
            }
            .coordinateSpace(name: "strip")
        }
        .foregroundStyle(Theme.ink)
    }

    /// The web client's `sendKey`: a modifier key cycles its modifier; any other key goes out with the armed modifiers in front.
    private func press(_ key: String) {
        if let modifier = Modifier(rawValue: key) { keyboard.modifiers.tap(modifier); return }
        model.activeSession?.send(.key(InputRouting.key(key, modifiers: keyboard.modifiers.consume())))
    }

    /// Mac key symbols for Tab, the modifiers and Del, names for the rest, and a chord as its modifier symbols then its base key.
    @ViewBuilder private func label(_ key: String) -> some View {
        let parts = key.split(separator: "-").map(String.init)
        if parts.count > 1, parts.dropLast().allSatisfy({ Modifier(rawValue: $0) != nil }) {
            HStack(spacing: 2) {
                ForEach(parts.dropLast(), id: \.self) { keyIcon($0) }
                Text(parts.last!.count == 1 ? parts.last!.uppercased() : parts.last!).font(.system(size: 12, design: .monospaced))
            }
        } else if WebIcon.keyPaths[key] != nil || Modifier(rawValue: key) != nil {
            keyIcon(key)
        } else {
            Text(key).font(.system(size: 12, design: .monospaced)).lineLimit(1)
        }
    }

    private func keyIcon(_ key: String) -> some View { WebIcon(name: .key(key), size: 18, lineWidth: key == "Shift" ? 2 : 1.8) }

    private func keyChrome(_ key: String) -> KeyChrome {
        let mode = Modifier(rawValue: key).flatMap { keyboard.modifiers.mode($0) }
        return KeyChrome(mode: mode, danger: key == "Ctrl-C")
    }

    /// `.keybar.more-keys`: a 12 wide fade into the chrome and a small chevron just left of the Enter column.
    private var moreKeysCue: some View {
        ZStack(alignment: .trailing) {
            LinearGradient(colors: [Theme.chrome.opacity(0), Theme.chrome], startPoint: .leading, endPoint: .trailing).frame(width: 12)
            Path { path in path.move(to: CGPoint(x: 0, y: 0)); path.addLine(to: CGPoint(x: 4, y: 0)); path.addLine(to: CGPoint(x: 4, y: 4)) }
                .stroke(Theme.muted, lineWidth: 1).frame(width: 4, height: 4).rotationEffect(.degrees(45)).padding(.trailing, 3)
        }
        .allowsHitTesting(false)
    }
}

/// `.key`, `.key.active`, `.key.locked` and `.key.danger` (STYLE-110 to STYLE-113).
struct KeyChrome: ViewModifier {
    var mode: ModifierState.Mode?
    var danger = false

    func body(content: Content) -> some View {
        content
            .foregroundStyle(mode == .once ? Theme.blue : danger ? Theme.red : Theme.ink)
            .background(mode == .once ? Theme.wash : mode == .locked ? Theme.action : Theme.paper, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(mode == nil ? Theme.line : Theme.blue, lineWidth: 1))
            .overlay(alignment: .bottomTrailing) { if mode == .locked { WebIcon(name: .lock, size: 10).padding(3) } }
            .contentShape(Rectangle())
            .accessibilityValue(mode == .once ? "Next key only; tap again to lock" : mode == .locked ? "Locked; tap to release" : "")
    }
}
