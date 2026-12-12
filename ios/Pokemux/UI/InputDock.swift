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

/// The dock under a terminal: the shortcut strip with its grip, then the Scratchpad with its grip and the action button beside both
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
    /// The panel's height while it is pulled out or in; nil when it is at rest.
    @State private var panelPull: CGFloat?
    /// The panel's own height, measured whenever it is on screen.
    @State private var panelHeight: CGFloat = 0
    /// The panel's height with none of its content cut off.
    @State private var panelNatural: CGFloat = 0
    /// Where the panel is on screen, and how much of the dock's height it takes, as last laid out.
    @State private var panelFrame = CGRect.zero
    @GestureState private var stripTouch = false
    @State private var stripDone = false
    @State private var dockHeight: CGFloat = 0

    private var landscape: Bool { verticalSizeClass == .compact }
    /// Settings "Shortcut rows" (1, 2 or 3, default 2); landscape always uses 1 (INPUT-41).
    private var rows: Int { landscape ? 1 : model.settings.record.shortcutRows }
    private var keyHeight: CGFloat { landscape && keyboard.visible ? DockMetrics.landscapeTypingKeyHeight : DockMetrics.keyHeight }
    private var stripHeight: CGFloat { CGFloat(rows) * keyHeight + CGFloat(rows - 1) * DockMetrics.gap }
    private var gutter: CGFloat { landscape && keyboard.visible ? DockMetrics.railGutter : 0 }
    /// The panel at rest is at most min(260, 40% of the visible height) (STYLE-116).
    private var panelRestLimit: CGFloat { min(260, space * 0.4) }
    /// Expanded, it may grow until the terminal keeps two lines under the top bar, as a maximized Scratchpad does (SCRATCH-25).
    private var panelExpandedLimit: CGFloat {
        let line = CGFloat(model.settings.record.typingSize) * TerminalCanvasView.leading
        return max(panelRestLimit, space - (model.floating.dockHeight - panelFrame.height) - 2 * (TerminalCanvasView.blockPadding + line))
    }
    private var panelRest: CGFloat { min(panelNatural, panelRestLimit) }
    private var panelMax: CGFloat { min(panelNatural, panelExpandedLimit) }
    private var panelState: StripPull.Panel { !keyboard.panelOpen ? .closed : keyboard.panelExpanded ? .expanded : .rest }
    /// Where the panel settles once a pull lets go.
    private var panelSettled: CGFloat { !keyboard.panelOpen ? 0 : keyboard.panelExpanded ? panelMax : panelRest }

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
            if keyboard.panelOpen || panelPull != nil {
                KeysPanel(model: model, keyboard: keyboard, settings: settings, gutter: gutter,
                          maxHeight: keyboard.panelExpanded || (panelPull ?? 0) > panelRest ? panelExpandedLimit : panelRestLimit,
                          naturalHeight: { panelNatural = $0 })
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = $0 }
                    // Pulled out of the strip's top edge: the panel keeps its own size and shows from the top as the frame grows.
                    .frame(height: panelPull.map { min($0, panelHeight) } ?? (panelHeight > 0 ? panelHeight : nil), alignment: .top)
                    .clipShape(PullClip(clips: panelPull != nil))
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { panelFrame = $0 }
                    .padding(.bottom, 4)
            }
            ShortcutStrip(model: model, keyboard: keyboard, settings: settings, rows: rows, keyHeight: keyHeight, gutter: gutter)
                .frame(height: stripHeight, alignment: .top)
                .frame(height: shownHeight, alignment: .top)
                .clipped()
            grip(icon: .shortcuts, open: keyboard.stripShown, label: "Shortcuts")
                .onTapGesture {
                    // Tapping the grip while the panel is open stows the strip and closes the panel (INPUT-52).
                    if keyboard.panelOpen { keyboard.panelOpen = false; keyboard.stripShown = false } else { keyboard.stripShown.toggle() }
                }
        }
        .padding([.top, .horizontal], DockMetrics.padding).padding(.bottom, DockMetrics.padding)
        .background(Theme.chrome)
        .overlay(alignment: .top) { Theme.line.frame(height: 1) }
        .simultaneousGesture(stripDrag.trackingTouch($stripTouch, completed: $stripDone))
        .onTouchCancelled(stripTouch, completed: $stripDone) { withAnimation(Motion.settle, completionCriteria: .removed) { stripPull = nil; scratchpad.finishPush(by: 0, keyboard: keyboard); if panelPull != nil { panelPull = panelSettled } } completion: { panelPull = nil } }
        .accessibilityElement(children: .contain)
    }

    /// Down from the strip stows it and up from the grip shows it, committing at 40 (INPUT-53); a shorter drag springs back. With the panel
    /// open only its handle resizes it; a drag in its content scrolls the content (INPUT-56).
    private var stripDrag: some Gesture {
        // Measured on screen: the strip's own coordinates move as it grows or shrinks under the finger.
        DragGesture(minimumDistance: DockMetrics.slop, coordinateSpace: .global)
            .onChanged { value in
                let dy = value.translation.height
                guard abs(dy) >= abs(value.translation.width) || stripPull != nil else { return }
                guard stripPull != nil || !keyboard.panelOpen || !panelFrame.contains(value.startLocation)
                        || value.startLocation.y < panelFrame.minY + KeysPanel.handleHeight else { return }
                let pull = StripPull.heights(shown: keyboard.stripShown, panel: panelState, dy: dy, stripHeight: stripHeight, panelRest: panelRest, panelMax: panelMax)
                stripPull = pull.strip; panelPull = pull.panel
                scratchpad.push(by: pull.push)
            }
            .onEnded { value in
                guard stripPull != nil else { return }
                let pushed = StripPull.heights(shown: keyboard.stripShown, panel: panelState, dy: value.translation.height, stripHeight: stripHeight, panelRest: panelRest, panelMax: panelMax).push
                // The panel settles where the pull leaves it: out to its full height when it opened, back into the strip when it did not.
                withAnimation(Motion.settle, completionCriteria: .removed) {
                    switch StripPull.landing(shown: keyboard.stripShown, panel: panelState, dy: value.translation.height, stripHeight: stripHeight, panelRest: panelRest, panelMax: panelMax) {
                    case .stay: break
                    case .showStrip: keyboard.stripShown = true
                    case .stowStrip: keyboard.stripShown = false
                    case .openPanel: keyboard.panelOpen = true
                    case .closePanel: keyboard.panelOpen = false
                    case .expandPanel: keyboard.panelExpanded = true
                    case .restPanel: keyboard.panelExpanded = false
                    }
                    stripPull = nil
                    scratchpad.finishPush(by: pushed, keyboard: keyboard)
                    if panelPull != nil { panelPull = panelSettled }
                } completion: { panelPull = nil }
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

/// `.keybar`: the key groups in a grid that fills columns first and scrolls sideways, and a fixed Enter column (INPUT-39 to INPUT-43).
struct ShortcutStrip: View {
    @ObservedObject var model: AppModel
    @ObservedObject var keyboard: KeyboardState
    @ObservedObject var settings: Settings
    let rows: Int
    let keyHeight: CGFloat
    let gutter: CGFloat
    @State private var moreKeys = false

    /// The saved group order, then the custom shortcuts as a last group.
    private var keys: [ShortcutKeys.Key] {
        ShortcutKeys.groups(saved: settings.record.groupOrder, custom: settings.record.customShortcuts).flatMap { $0 }
    }

    var body: some View {
        GeometryReader { proxy in
            let keyWidth = DockMetrics.keyWidth(dockWidth: proxy.size.width + 2 * (gutter + DockMetrics.padding), gutter: gutter)
            HStack(spacing: DockMetrics.gap) {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHGrid(rows: Array(repeating: GridItem(.fixed(keyHeight), spacing: DockMetrics.gap), count: rows), spacing: DockMetrics.gap) {
                        ForEach(keys) { key in KeyCap(model: model, keyboard: keyboard, key: key, width: keyWidth, height: keyHeight) }
                    }
                    .onGeometryChange(for: Bool.self) { geometry in
                        geometry.frame(in: .named("strip")).maxX > proxy.size.width - DockMetrics.actionWidth - DockMetrics.gap + 3
                    } action: { moreKeys = $0 }
                }
                .overlay(alignment: .trailing) { if moreKeys { moreKeysCue } }
                KeyCap(model: model, keyboard: keyboard, key: ShortcutKeys.Key("Enter"), width: DockMetrics.actionWidth, height: proxy.size.height)
            }
            .coordinateSpace(name: "strip")
        }
        .foregroundStyle(Theme.ink)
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

/// One key of the strip or the panel: Mac symbols for Tab, the modifiers and Del, names for the rest, a chord as its modifier symbols then
/// its base key, and a custom shortcut by its name, cut with an ellipsis (INPUT-43).
struct KeyCap: View {
    @ObservedObject var model: AppModel
    @ObservedObject var keyboard: KeyboardState
    let key: ShortcutKeys.Key
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let isCustom = key.id.hasPrefix("custom-")
        let mode = Modifier(rawValue: key.key).flatMap { keyboard.modifiers.mode($0) }
        Button { press() } label: {
            label.frame(width: width, height: height).modifier(KeyChrome(mode: mode, danger: key.key == "Ctrl-C"))
        }
        .buttonStyle(.plain).disabled(!model.connected).opacity(model.connected ? 1 : 0.45)
        .accessibilityLabel(key.label)
        .accessibilityIdentifier(isCustom ? "shortcut-\(key.label)" : "key-\(key.key)")
    }

    /// The web client's `sendKey`: a modifier key cycles its modifier; any other key goes out with the armed modifiers in front.
    private func press() {
        if let modifier = Modifier(rawValue: key.key) { keyboard.modifiers.tap(modifier); return }
        model.inputTarget?.send(.key(InputRouting.key(key.key, modifiers: keyboard.modifiers.consume())))
    }

    @ViewBuilder private var label: some View {
        if key.label != key.key {
            Text(key.label).font(.mono(12)).lineLimit(1).truncationMode(.tail)
        } else if case .chord(let modifiers, let base) = ShortcutKeys.parts(of: key.key) {
            HStack(spacing: 2) {
                ForEach(modifiers, id: \.self) { icon($0.rawValue) }
                Text(base).font(.mono(12))
            }
        } else if WebIcon.keyPaths[key.key] != nil || Modifier(rawValue: key.key) != nil {
            icon(key.key)
        } else {
            Text(key.key).font(.mono(12)).lineLimit(1)
        }
    }

    private func icon(_ name: String) -> some View { WebIcon(name: .key(name), size: 18, lineWidth: name == "Shift" ? 2 : 1.8) }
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
