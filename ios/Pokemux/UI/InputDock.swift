import SwiftUI

/// Sizes of the input dock (`--dock-*`, `--shortcut-*` and `--rail-*` in index.html).
enum DockMetrics {
    static let keyHeight: CGFloat = 36, landscapeTypingKeyHeight: CGFloat = 32, gap: CGFloat = 2, minKeyWidth: CGFloat = 52
    static let actionWidth: CGFloat = 69, gripHeight: CGFloat = 26, padding: CGFloat = 4, railGutter: CGFloat = 54
    /// The row of the Shortcuts button, the stowed Scratchpad and the action button: the old keyboard toggle's height (SCRATCH-33).
    static let barHeight = 2 * gripHeight
    /// A drag this long commits a strip or Scratchpad step; a contact that moves less is a tap.
    static let commitDistance: CGFloat = 40, slop: CGFloat = 8

    /// Keys stretch so whole columns fill the dock's inner width (styling.md STYLE-108).
    static func keyWidth(dockWidth: CGFloat, gutter: CGFloat) -> CGFloat {
        let width = dockWidth - 2 * (gutter + padding)
        let columns = max(1, (width / (minKeyWidth + gap)).rounded(.up))
        return max(0, (width - (columns - 1) * gap) / columns)
    }
}

/// The dock under a terminal: the shortcut strip, then one row of the Shortcuts button, the Scratchpad and the action button (input.md
/// "Dock layout", scratchpad.md "Layout").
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
    @GestureState fileprivate var stripTouch = false
    @State fileprivate var stripDone = false
    @State private var dockHeight: CGFloat = 0
    @State private var dockWidth: CGFloat = 0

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
            ScratchpadLayer(model: model, settings: model.settings, keyboard: keyboard, scratchpad: scratchpad, space: space, dockAbove: dockHeight,
                            shortcuts: { shortcutsButton(iconZone: $0) })
        }
        .padding(.horizontal, gutter)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { dockWidth = $0 }
        .background(Theme.chrome.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Theme.line.frame(height: 1) }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.floating.dockHeight = $0 }
    }

    /// The strip and the keys panel above it (`.inputdock`): nothing while stowed, and following the finger while pulled.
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
            // A stowed strip is not there at all: clipped to nothing, its keys would still take touches over the row below.
            if shownHeight > 0 {
                ShortcutStrip(model: model, keyboard: keyboard, settings: settings, rows: rows, keyHeight: keyHeight, gutter: gutter)
                    .frame(height: stripHeight, alignment: .top)
                    .frame(height: shownHeight, alignment: .top)
                    .clipped()
            }
        }
        .padding(.horizontal, DockMetrics.padding)
        // The gap above the strip opens with it, so a stowed strip takes no height at all.
        .padding(.top, keyboard.panelOpen || panelPull != nil ? DockMetrics.padding : min(DockMetrics.padding, shownHeight))
        .background(Theme.chrome)
        .stripGestures(self)
        .accessibilityElement(children: .contain)
    }

    /// The strip's handle, as wide as one strip key so it stands under the first column: a tap shows or stows the strip, and a pull up shows
    /// it and then the keys panel, as a pull on the strip does (INPUT-52 to INPUT-55). Blue on wash while the strip is out.
    private func shortcutsButton(iconZone: CGFloat) -> some View {
        let open = keyboard.stripShown
        return Color.clear
            .overlay(alignment: .bottom) { WebIcon(name: .shortcuts, size: 21).foregroundStyle(open ? Theme.blue : Theme.ink).frame(maxWidth: .infinity, maxHeight: iconZone) }
            .frame(width: DockMetrics.keyWidth(dockWidth: dockWidth, gutter: gutter))
            .background(open ? Theme.wash : Theme.raised, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line, lineWidth: 1))
            .contentShape(Rectangle())
            .onTapGesture {
                // A tap while the panel is open stows the strip and closes the panel (INPUT-52).
                withAnimation(Motion.settle) {
                    if keyboard.panelOpen { keyboard.panelOpen = false; keyboard.stripShown = false } else { keyboard.stripShown.toggle() }
                }
            }
            .stripGestures(self)
            .accessibilityElement()
            .accessibilityLabel("Shortcuts")
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { keyboard.stripShown.toggle() }
    }

    fileprivate func cancelStripPull() {
        withAnimation(Motion.settle, completionCriteria: .removed) { stripPull = nil; scratchpad.finishPush(by: 0, keyboard: keyboard); if panelPull != nil { panelPull = panelSettled } } completion: { panelPull = nil }
    }

    /// Down from the strip stows it and up from the grip shows it, committing at 40 (INPUT-53); a shorter drag springs back. With the panel
    /// open only its handle resizes it; a drag in its content scrolls the content (INPUT-56).
    fileprivate var stripDrag: some Gesture {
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

private extension View {
    /// The strip's pull on both of its handles, the strip itself and the Shortcuts button.
    func stripGestures(_ dock: InputDock) -> some View {
        simultaneousGesture(dock.stripDrag.trackingTouch(dock.$stripTouch, completed: dock.$stripDone))
            .onTouchCancelled(dock.stripTouch, completed: dock.$stripDone) { dock.cancelStripPull() }
    }
}

/// `.keybar`: the arranged keys in a grid that fills columns first and scrolls sideways, and a fixed Enter column (INPUT-39 to INPUT-43,
/// INPUT-109).
struct ShortcutStrip: View {
    @ObservedObject var model: AppModel
    @ObservedObject var keyboard: KeyboardState
    @ObservedObject var settings: Settings
    let rows: Int
    let keyHeight: CGFloat
    let gutter: CGFloat
    @State private var moreKeys = false

    var body: some View {
        GeometryReader { proxy in
            let keyWidth = DockMetrics.keyWidth(dockWidth: proxy.size.width + 2 * (gutter + DockMetrics.padding), gutter: gutter)
            let keys = ShortcutKeys.strip(settings.record)
            HStack(spacing: DockMetrics.gap) {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHGrid(rows: Array(repeating: GridItem(.fixed(keyHeight), spacing: DockMetrics.gap), count: rows), spacing: DockMetrics.gap) {
                        ForEach(Array(keys.enumerated()), id: \.element.id) { index, key in
                            KeyCap(model: model, keyboard: keyboard, key: key, width: keyWidth, height: keyHeight, place: .strip(index))
                        }
                    }
                    .onGeometryChange(for: Bool.self) { geometry in
                        geometry.frame(in: .named("strip")).maxX > proxy.size.width - DockMetrics.actionWidth - DockMetrics.gap + 3
                    } action: { moreKeys = $0 }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    // A key dropped past the last one goes last.
                    .onDrop(of: [.plainText], delegate: KeyDrop(keyboard: keyboard, settings: settings, index: keys.count))
                }
                .overlay(alignment: .trailing) { if moreKeys { moreKeysCue } }
                KeyCap(model: model, keyboard: keyboard, key: ShortcutKeys.Key("Enter"), width: DockMetrics.actionWidth, height: proxy.size.height, place: nil)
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

/// One key of the strip or the library: Mac symbols for Tab, the modifiers and Del, names for the rest, a chord as its modifier symbols
/// then its base key, and a custom shortcut by its name, cut with an ellipsis (INPUT-43). Holding a strip or library key starts arranging
/// the strip; while arranging, keys wiggle, drag onto the strip, a strip key has a remove badge and a custom one opens its form (INPUT-110).
struct KeyCap: View {
    enum Place: Equatable { case strip(Int), library }

    @ObservedObject var model: AppModel
    @ObservedObject var keyboard: KeyboardState
    let key: ShortcutKeys.Key
    let width: CGFloat
    let height: CGFloat
    /// Where the key sits; nil for Enter, which is never arranged.
    let place: Place?

    private var arranging: Bool { keyboard.arranging && place != nil }
    private var badged: Bool { arranging && (place != .library || key.custom) }

    var body: some View {
        let mode = key.key.flatMap(Modifier.init(rawValue:)).flatMap { keyboard.modifiers.mode($0) }
        let button = Button { arranging ? edit() : press() } label: {
            // A badge takes the key's top-left corner while arranging; the label centers in the room beside it.
            label.padding(.leading, badged ? 14 : 0).frame(width: width, height: height).modifier(KeyChrome(mode: mode, danger: key.key == "Ctrl-C"))
        }
        Group {
            if place == nil { button.buttonStyle(.plain) }
            else { button.buttonStyle(TapPress(hold: { withAnimation(Motion.settle) { keyboard.arranging = true } }, lifts: arranging)) }
        }
        .disabled(!model.connected && !arranging).opacity(model.connected || arranging ? 1 : 0.45)
        .accessibilityLabel(key.label)
        .accessibilityIdentifier((place == .library ? "library-" : "") + (key.custom ? "shortcut-\(key.label)" : "key-\(key.key ?? "")"))
        .modifier(Arranging(on: arranging, key: key, place: place, keyboard: keyboard, settings: model.settings))
    }

    private func press() {
        keyboard.press(key).forEach { model.inputTarget?.send($0) }
        // A text shortcut tapped in the panel closes it, as inserting a snippet did (INPUT-63).
        if key.key == nil, place == .library { keyboard.panelOpen = false }
    }

    private func edit() {
        guard key.custom else { return }
        model.dialog = .shortcutForm(id: String(key.id.dropFirst(ShortcutKeys.Key.customId("").count)))
    }

    @ViewBuilder private var label: some View {
        if let name = key.key, key.label == name, case .chord(let modifiers, let base) = ShortcutKeys.parts(of: name) {
            HStack(spacing: 2) {
                ForEach(modifiers, id: \.self) { icon($0.rawValue) }
                Text(base).font(.mono(12))
            }
        } else if let name = key.key, key.label == name, WebIcon.keyPaths[name] != nil || Modifier(rawValue: name) != nil {
            icon(name)
        } else {
            Text(key.label).font(.mono(12)).lineLimit(1).truncationMode(.tail)
        }
    }

    private func icon(_ name: String) -> some View { WebIcon(name: .key(name), size: 18, lineWidth: name == "Shift" ? 2 : 1.8) }
}

/// While arranging: the key wiggles and lifts into a drag; a strip key takes drops and has a remove badge; a custom key has an edit badge.
private struct Arranging: ViewModifier {
    let on: Bool
    let key: ShortcutKeys.Key
    let place: KeyCap.Place?
    @ObservedObject var keyboard: KeyboardState
    @ObservedObject var settings: Settings

    func body(content: Content) -> some View {
        if on {
            content
                .overlay(alignment: .topLeading) {
                    if case .strip = place { badge("xmark", "Remove \(key.label)") { withAnimation(Motion.settle) { settings.update { $0.unplace(key.id) } } } }
                    else if key.custom { badge("pencil", "Edit \(key.label)", action: nil) }
                }
                .phaseAnimator([-1.5, 1.5]) { view, angle in view.rotationEffect(.degrees(angle)) } animation: { _ in .easeInOut(duration: 0.12) }
                .onDrag {
                    keyboard.dragging = key.id
                    return NSItemProvider(object: "pokemux-key:\(key.id)" as NSString)
                }
                .onDrop(of: [.plainText], delegate: KeyDrop(keyboard: keyboard, settings: settings, index: { if case .strip(let index) = place { index } else { nil } }()))
        } else {
            content
        }
    }

    /// A 16 pt round badge 2 pt inside the key's top-left corner, in a 28 pt touch area that stays inside the key: one that overhung the
    /// key lost taps in the strip's first column.
    private func badge(_ icon: String, _ label: String, action: (() -> Void)?) -> some View {
        let mark = Image(systemName: icon).font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.chrome)
            .frame(width: 16, height: 16).background(Theme.muted, in: Circle()).padding(2).frame(width: 28, height: 28, alignment: .topLeading)
        return Group {
            if let action {
                Button(action: action) { mark.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(label)
            } else {
                mark.allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

/// Fires on a tap gesture, which fails once the finger travels, so a drag that carries the button along with it (the panel's handle) fires
/// nothing, as Button's own tracking would. A 0.5 s `hold` runs instead of the tap. `lifts` leaves only the tap, so nothing competes with
/// a drag lift.
struct TapPress: PrimitiveButtonStyle {
    var hold: (() -> Void)? = nil
    var lifts = false

    func makeBody(configuration: Configuration) -> some View { Pressable(configuration: configuration, hold: hold, lifts: lifts) }

    private struct Pressable: View {
        let configuration: Configuration
        let hold: (() -> Void)?
        let lifts: Bool
        @State private var pressed = false

        var body: some View {
            if lifts {
                configuration.label.onTapGesture { configuration.trigger() }
            } else {
                configuration.label
                    .opacity(pressed ? 0.7 : 1)
                    .onTapGesture { configuration.trigger() }
                    .onLongPressGesture(minimumDuration: hold == nil ? .infinity : 0.5, perform: { hold?() }) { pressed = $0 }
            }
        }
    }
}

/// A key dragged over a strip key takes that key's place and the rest shift, as app icons do; over a library key it does nothing.
private struct KeyDrop: DropDelegate {
    let keyboard: KeyboardState
    let settings: Settings
    /// The strip position this target stands for; nil for a library key.
    let index: Int?

    func validateDrop(info: DropInfo) -> Bool { keyboard.dragging != nil }

    func dropEntered(info: DropInfo) {
        guard let id = keyboard.dragging, let index else { return }
        withAnimation(Motion.settle) { settings.update { $0.place(id, at: index) } }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: index == nil ? .cancel : .move) }

    func performDrop(info: DropInfo) -> Bool {
        keyboard.dragging = nil
        return index != nil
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
