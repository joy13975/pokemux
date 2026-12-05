import SwiftUI
import UIKit

/// The function handle with its pills, and the cursor joystick with its wings, floating above the terminal (floating.md).
struct FloatingLayer: View {
    @ObservedObject var model: AppModel
    @ObservedObject var floating: FloatingState
    @ObservedObject var keyboard: KeyboardState
    @ObservedObject var scratchpad: Scratchpad
    @ObservedObject var settings: Settings

    private static let space = "floating"
    private static let pill = Color(hex: 0x52617a), handleFill = Color(hex: 0x253449), halo = Color(hex: 0x80aaff).opacity(0.145)

    var body: some View {
        GeometryReader { proxy in
            let space = FloatingGeometry.Space(width: proxy.size.width, height: proxy.size.height, dock: floating.dockHeight, notice: 0)
            let handle = FloatingGeometry.center(fraction: floating.handleFraction, in: space)
            let wings = FloatingGeometry.wings(in: space)
            let joystick = floating.wingsOpen
                ? FloatingGeometry.openJoystickCenter(FloatingGeometry.center(fraction: floating.joystickFraction, in: space), wings: wings, in: space)
                : FloatingGeometry.center(fraction: floating.joystickFraction, in: space)
            ZStack(alignment: .topLeading) {
                if floating.wingsOpen, model.desktop == nil { WingsView(model: model, floating: floating, keyboard: keyboard, center: joystick, wings: wings).compositingGroup().opacity(settings.record.buttonsOpacity).zIndex(1) }
                if model.desktop == nil { Joystick(model: model, floating: floating, space: space, center: joystick).opacity(settings.record.handleOpacity).zIndex(2) }
                HandleAndPills(model: model, floating: floating, keyboard: keyboard, scratchpad: scratchpad, settings: settings, space: space, center: handle).zIndex(3)
            }
            .opacity(scratchpad.menuOpen ? 0 : 1).allowsHitTesting(!scratchpad.menuOpen)
            .coordinateSpace(name: Self.space)
            .background(OutsideTouches(floating: floating))
        }
    }
}

/// Reports a touch that starts outside every floating control without taking it from the view under it (FLOAT-42, FLOAT-94): the pills
/// fold, and unlatched wings fold.
private struct OutsideTouches: UIViewRepresentable {
    let floating: FloatingState

    final class Observer: UIGestureRecognizer, UIGestureRecognizerDelegate {
        var onOutside: () -> Void = {}
        var frames: () -> [CGRect] = { [] }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            if let touch = touches.first, !frames().contains(where: { $0.insetBy(dx: -2, dy: -2).contains(touch.location(in: nil)) }) { onOutside() }
            state = .failed
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    final class Anchor: UIView {
        let observer = Observer()
        override func didMoveToWindow() {
            super.didMoveToWindow()
            observer.cancelsTouchesInView = false
            observer.delaysTouchesBegan = false
            observer.delegate = observer
            window?.addGestureRecognizer(observer)
        }
        /// The anchor only hosts the recognizer; every touch goes to the views under it.
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
        override func willMove(toWindow newWindow: UIWindow?) { if newWindow == nil { window?.removeGestureRecognizer(observer) } }
    }

    func makeUIView(context: Context) -> Anchor { Anchor() }

    func updateUIView(_ view: Anchor, context: Context) {
        view.observer.frames = { Array(floating.frames.values) }
        view.observer.onOutside = { [weak floating] in
            guard let floating else { return }
            floating.collapse()
            if !floating.latched { floating.wingsOpen = false }
        }
    }
}

private extension View {
    /// Records where a control is on screen for `OutsideTouches`. It must come before `.position`, which makes a view as large as its container.
    func tracked(_ floating: FloatingState, as key: String) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { floating.frames[key] = $0 }
            .onDisappear { floating.frames[key] = nil }
    }
}

private struct HandleAndPills: View {
    @ObservedObject var model: AppModel
    @ObservedObject var floating: FloatingState
    @ObservedObject var keyboard: KeyboardState
    @ObservedObject var scratchpad: Scratchpad
    @ObservedObject var settings: Settings
    let space: FloatingGeometry.Space
    let center: CGPoint
    @State private var press: CGPoint?
    @State private var mode = Mode.pending
    @State private var chosen: Int?
    @State private var grab = CGSize.zero
    @State private var holdTask: Task<Void, Never>?
    @GestureState private var handleTouch = false
    @State private var handleDone = false

    private enum Mode { case pending, choose, move }

    private struct Pill { let title: String, label: String, enabled: Bool, run: () -> Void }

    /// One pill per slot of the saved Function 1 to 5 list (FLOAT-49, FLOAT-60 to FLOAT-65).
    private var pills: [Pill] {
        let session = model.activeSession, target = model.inputTarget
        let last = floating.lastShortcut
        return settings.record.floatingFunctionList.map { slot in
            switch slot {
            case "zoom": Pill(title: "Zoom toggle", label: "Zoom toggle", enabled: target != nil) { target?.toggleZoom() }
            case "recent": Pill(title: last ?? "Last shortcut", label: last.map { "Last-used shortcut: \($0)" } ?? "Last-used shortcut", enabled: target != nil) { repeatLastShortcut() }
            case "paste": Pill(title: "Paste", label: "Paste", enabled: target != nil) { paste() }
            case "keyboard":
                Pill(title: keyboard.active ? "Hide keyboard" : "Show keyboard", label: keyboard.active ? "Hide keyboard" : "Show keyboard", enabled: model.connected) { keyboard.toggle(scratchpad: scratchpad) }
            case "selection":
                // Flips the selection mode, saves it as the Block text selection setting, sends nothing and leaves the keyboard alone (FLOAT-57).
                selectionPill(session)
            case let key where key.hasPrefix("key:"):
                Pill(title: String(key.dropFirst(4)), label: String(key.dropFirst(4)), enabled: model.connected) { sendKey(String(key.dropFirst(4))) }
            case let slot where slot.hasPrefix("snippet:"):
                // A snippet slot pastes the snippet's text, clearing one-shot modifiers (FLOAT-64); a removed one says so (FLOAT-65).
                if let snippet = settings.record.customSnippets.first(where: { $0.id == String(slot.dropFirst(8)) }) {
                    Pill(title: snippet.name, label: snippet.name, enabled: model.connected) { _ = keyboard.modifiers.consume(); target?.send(.paste(snippet.text)) }
                } else {
                    Pill(title: "Removed action", label: "Removed action", enabled: true) { model.toast("This saved action was removed. Choose another in Settings.") }
                }
            default:
                Pill(title: "Removed action", label: "Removed action", enabled: true) { model.toast("This saved action was removed. Choose another in Settings.") }
            }
        }
    }

    private func selectionPill(_ session: TerminalSession?) -> Pill {
        let box = settings.record.blockSelection
        return Pill(title: box ? "Box select" : "Native select", label: box ? "Switch to native selection" : "Switch to box selection", enabled: session != nil) {
            settings.update { $0.blockSelection = !box }
        }
    }

    private var centers: [CGPoint] { FloatingGeometry.pillCenters(handle: center, in: space) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if floating.expanded {
                pillGroup
            }
            handle.position(center).opacity(settings.record.handleOpacity)
        }
    }

    private var pillGroup: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(pills.enumerated()), id: \.offset) { index, pill in
                    let armed = chosen == index
                    Text(pill.title).font(.system(size: 12)).lineLimit(1).truncationMode(.tail)
                        .foregroundStyle(armed ? Color.white : Theme.ink)
                        .padding(.horizontal, 8).frame(width: FloatingGeometry.pillSize.width, height: FloatingGeometry.pillSize.height)
                        .background(armed ? Theme.action : Theme.raised, in: Capsule())
                        .overlay(Capsule().stroke(armed ? Theme.blue : Color(hex: 0x52617a), lineWidth: armed ? 2 : 1))
                        .overlay(Capsule().stroke(armed ? Color(hex: 0x80aaff).opacity(0.145) : .clear, lineWidth: 4).padding(-4))
                        .shadow(color: .black.opacity(armed ? 0.73 : 0.53), radius: armed ? 8 : 6, y: armed ? 3 : 2)
                        .opacity(pill.enabled ? 1 : 0.45)
                        .tracked(floating, as: "pill\(index)")
                        .position(centers[index])
                        .onTapGesture { run(pill) }
                        .accessibilityElement().accessibilityLabel(pill.label).accessibilityAddTraits(.isButton)
                        .accessibilityAction { run(pill) }
            }
        }
        .compositingGroup().opacity(settings.record.buttonsOpacity)
    }

    private var handle: some View {
        Circle().fill(Color(hex: 0x253449)).frame(width: 44, height: 44)
            .overlay(Circle().stroke(mode == .move ? Theme.blue : Color(hex: 0x52617a), lineWidth: mode == .move ? 2 : 1))
            .overlay(Circle().stroke(mode == .move ? Color(hex: 0x80aaff).opacity(0.145) : .clear, lineWidth: 5).padding(-5))
            .overlay(WebIcon(name: .command, size: 24, lineWidth: 2).foregroundStyle(Theme.ink))
            .shadow(color: .black.opacity(0.53), radius: 6, y: 2)
            .contentShape(Circle())
            .tracked(floating, as: "handle")
            .gesture(drag.trackingTouch($handleTouch, completed: $handleDone))
            .onTouchCancelled(handleTouch, completed: $handleDone) {
                // A cancelled touch ends the gesture and collapses the pills without running an action (FLOAT-41).
                holdTask?.cancel(); press = nil; mode = .pending; chosen = nil; floating.collapse()
            }
            .accessibilityElement().accessibilityLabel("Floating functions")
            .accessibilityValue(floating.expanded ? "Expanded" : "Collapsed").accessibilityAddTraits(.isButton)
            .accessibilityAction { floating.closeWings(); floating.expanded.toggle() }
    }

    /// Tap toggles the pills; moving 8 before 350 ms opens them and chooses by release; holding 350 ms moves the handle (FLOAT-35 to FLOAT-41).
    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("floating"))
            .onChanged { value in
                if press == nil {
                    Diag.log("joystick down at \(value.startLocation) center=\(center) wingsOpen=\(floating.wingsOpen)")
                    press = value.startLocation; mode = .pending; chosen = nil
                    grab = CGSize(width: center.x - value.startLocation.x, height: center.y - value.startLocation.y)
                    holdTask = Task {
                        try? await Task.sleep(for: .milliseconds(350))
                        guard !Task.isCancelled, mode == .pending else { return }
                        mode = .move; floating.collapse()
                    }
                }
                guard let press else { return }
                switch mode {
                case .pending:
                    if hypot(value.location.x - press.x, value.location.y - press.y) >= 8 {
                        holdTask?.cancel(); mode = .choose; floating.closeWings(); floating.expanded = true
                    }
                case .choose:
                    chosen = FloatingGeometry.choice(finger: value.location, press: press, pills: centers, enabled: pills.map(\.enabled))
                case .move:
                    let moved = CGPoint(x: value.location.x + grab.width, y: value.location.y + grab.height)
                    floating.moveHandle(to: FloatingGeometry.fraction(of: moved, in: space))
                }
            }
            .onEnded { value in
                Diag.log("joystick ended moving=\(moving) held=\(held) cancelled=\(cancelled) loc=\(value.location) wingsOpen=\(floating.wingsOpen)")
                holdTask?.cancel()
                defer { press = nil; mode = .pending; chosen = nil }
                switch mode {
                case .pending:
                    floating.closeWings(); floating.expanded.toggle()
                case .choose:
                    let pick = chosen
                    floating.collapse()
                    if let pick { run(pills[pick], collapse: false) }
                case .move:
                    floating.savePositions()
                }
            }
    }

    private func run(_ pill: Pill, collapse: Bool = true) {
        if collapse { floating.collapse() }
        if pill.enabled { pill.run() }
    }

    private func repeatLastShortcut() {
        guard let key = floating.lastShortcut else { model.toast("Use a shortcut first"); return }
        sendKey(key)
    }

    /// A key slot sends the key exactly as a strip key does (FLOAT-63).
    private func sendKey(_ key: String) {
        if let modifier = Modifier(rawValue: key) { keyboard.modifiers.tap(modifier); return }
        model.inputTarget?.send(.key(InputRouting.key(key, modifiers: keyboard.modifiers.consume())))
    }

    /// The tab is captured before the read, so a switch while it waits cannot redirect the paste (INPUT-87).
    private func paste() {
        _ = keyboard.modifiers.consume()
        guard let target = model.inputTarget else { return }
        Task { await Clipboard.read().forEach(target.send) }
    }
}

/// `.cursor-joystick`: tap opens the wings, holding 350 ms and lifting latches them open, holding and dragging 10 moves the joystick (FLOAT-84 to FLOAT-87).
private struct Joystick: View {
    @ObservedObject var model: AppModel
    @ObservedObject var floating: FloatingState
    let space: FloatingGeometry.Space
    let center: CGPoint
    @State private var press: CGPoint?
    @State private var held = false
    @State private var moving = false
    @State private var cancelled = false
    @State private var grab = CGSize.zero
    @State private var holdTask: Task<Void, Never>?
    @GestureState private var joystickTouch = false
    @State private var joystickDone = false

    private static let glyph = SVGPath.parse("m18 13 4-4 4 4m5 5 4 4-4 4m-5 5-4 4-4-4m-5-5-4-4 4-4")

    var body: some View {
        let open = floating.wingsOpen
        let tint = floating.latched ? Theme.amber : open ? Theme.blue : Color(hex: 0x52617a)
        RoundedRectangle(cornerRadius: 13).fill(open ? Theme.wash : Color(hex: 0x253449)).frame(width: 44, height: 44)
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(floating.latched ? Theme.amber : open ? Theme.blue : Color(hex: 0x52617a), lineWidth: 1))
            .overlay {
                ZStack {
                    Self.glyph.stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    Circle().frame(width: 5, height: 5).position(x: 22, y: 22)
                }
                .frame(width: 44, height: 44).foregroundStyle(floating.latched ? Theme.amber : open ? Theme.blue : Theme.ink)
            }
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(held && !moving ? Theme.blue : .clear, lineWidth: 2).padding(-5))
            .shadow(color: .black.opacity(0.53), radius: 6, y: 2)
            .contentShape(RoundedRectangle(cornerRadius: 13))
            .tracked(floating, as: "joystick")
            .position(center)
            .gesture(drag.trackingTouch($joystickTouch, completed: $joystickDone))
            .onTouchCancelled(joystickTouch, completed: $joystickDone) {
                // A hold or move cut short neither latches nor moves (FLOAT-97).
                holdTask?.cancel(); press = nil; held = false; moving = false; cancelled = false
            }
            .accessibilityElement().accessibilityLabel("Cursor arrows")
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            .accessibilityHint(floating.latched ? "Arrows locked open. Tap to close." : "Tap for one arrow action. Hold to lock open; hold and drag to move.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { floating.collapse(); if floating.wingsOpen { floating.closeWings() } else { floating.wingsOpen = true } }
            .tint(tint)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("floating"))
            .onChanged { value in
                if press == nil {
                    press = value.startLocation; held = false; moving = false; cancelled = false
                    grab = CGSize(width: center.x - value.startLocation.x, height: center.y - value.startLocation.y)
                    holdTask = Task { try? await Task.sleep(for: .milliseconds(350)); if !Task.isCancelled, !cancelled { held = true } }
                }
                guard let press, !cancelled else { return }
                let distance = hypot(value.location.x - press.x, value.location.y - press.y)
                if !held, distance >= 10 { holdTask?.cancel(); cancelled = true; return }
                if held, distance >= 10 { moving = true }
                if moving {
                    let moved = CGPoint(x: value.location.x + grab.width, y: value.location.y + grab.height)
                    floating.moveJoystick(to: FloatingGeometry.fraction(of: moved, in: space))
                }
            }
            .onEnded { value in
                holdTask?.cancel()
                defer { press = nil; held = false; moving = false; cancelled = false }
                guard let press, !cancelled else { return }
                if moving { floating.savePositions(); return }
                guard hypot(value.location.x - press.x, value.location.y - press.y) < 10 else { return }
                floating.collapse()
                if held { floating.wingsOpen = true; floating.latched = true }
                else if floating.wingsOpen { floating.closeWings() } else { floating.wingsOpen = true }
            }
    }
}

/// The eight wings around the joystick: near and far Left, Up, Down and Right (FLOAT-77 to FLOAT-83, FLOAT-88 to FLOAT-93).
private struct WingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var floating: FloatingState
    @ObservedObject var keyboard: KeyboardState
    let center: CGPoint
    let wings: FloatingGeometry.Wings
    @State private var pressed: Int?
    @State private var repeating: Task<Void, Never>?
    @GestureState private var wingTouch = false
    @State private var wingDone = false

    private struct Wing { let dx: CGFloat, dy: CGFloat, distance: CGFloat, key: String, count: Int, name: String }

    private static let all: [Wing] = [
        Wing(dx: -1, dy: 0, distance: 1, key: "Left", count: 1, name: "1 character left"), Wing(dx: -1, dy: 0, distance: 2, key: "Alt-Left", count: 1, name: "1 word left"),
        Wing(dx: 0, dy: -1, distance: 1, key: "Up", count: 1, name: "1 line up"), Wing(dx: 0, dy: -1, distance: 2, key: "Up", count: 3, name: "3 lines up"),
        Wing(dx: 0, dy: 1, distance: 1, key: "Down", count: 1, name: "1 line down"), Wing(dx: 0, dy: 1, distance: 2, key: "Down", count: 3, name: "3 lines down"),
        Wing(dx: 1, dy: 0, distance: 1, key: "Right", count: 1, name: "1 character right"), Wing(dx: 1, dy: 0, distance: 2, key: "Alt-Right", count: 1, name: "1 word right"),
    ]

    var body: some View {
        ZStack {
            ForEach(Array(Self.all.enumerated()), id: \.offset) { index, wing in
                let down = pressed == index
                let rotation: Double = wing.dy < 0 ? 0 : wing.dx > 0 ? 90 : wing.dy > 0 ? 180 : 270
                let glyph = min(21, wings.size * 0.72)
                RoundedRectangle(cornerRadius: 10).fill(down ? Theme.action : wing.distance == 1 ? Color(hex: 0x253449) : Theme.raised)
                    .frame(width: wings.size, height: wings.size)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(down ? Theme.blue : Color(hex: 0x52617a), lineWidth: 1))
                    .overlay {
                        SVGPath.parse(wing.distance == 1 ? "m6 15 6-6 6 6" : "m6 16 6-6 6 6M6 10l6-6 6 6")
                            .stroke(style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
                            .frame(width: 24, height: 24).scaleEffect(glyph / 24).frame(width: glyph, height: glyph)
                            .rotationEffect(.degrees(rotation)).foregroundStyle(down ? Color.white : Theme.ink)
                    }
                    .shadow(color: .black.opacity(0.53), radius: 6, y: 2)
                    .contentShape(RoundedRectangle(cornerRadius: 10))
                    .tracked(floating, as: "wing\(index)")
                    .position(x: center.x + wing.dx * wing.distance * wings.stride, y: center.y + wing.dy * wing.distance * wings.stride)
                    .gesture(press(index, wing).trackingTouch($wingTouch, completed: $wingDone))
                    .onTouchCancelled(wingTouch, completed: $wingDone) { stop() }
                    .accessibilityElement().accessibilityLabel(wing.name).accessibilityAddTraits(.isButton)
                    .accessibilityAction { send(wing, mods: keyboard.modifiers.consume()); if !floating.latched { floating.closeWings() } }
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Cursor steps")
        .onDisappear { stop() }
        .onChange(of: model.surfaceId) { _, _ in stop() }
    }

    /// Sends at once, then again after 350 ms and every 170 ms after each delivery is acknowledged, until released (FLOAT-88, FLOAT-89).
    private func press(_ index: Int, _ wing: Wing) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                Diag.log("wing \(wing.name) changed pressed=\(String(describing: pressed)) session=\(model.activeSession != nil) connected=\(model.activeSession?.connected ?? false)")
                guard pressed == nil, let session = model.activeSession else { return }
                pressed = index
                let mods = keyboard.modifiers.consume()
                repeating = Task {
                    var wait = 350
                    while !Task.isCancelled {
                        guard await deliver(wing, mods: mods, to: session) else { break }
                        try? await Task.sleep(for: .milliseconds(wait))
                        wait = 170
                    }
                }
            }
            .onEnded { _ in
                Diag.log("wing \(wing.name) ended pressed=\(String(describing: pressed))")
                guard pressed == index else { return }
                stop()
                if !floating.latched { floating.closeWings() }
            }
    }

    private func keys(_ wing: Wing, mods: [Modifier]) -> [TerminalSession.Input] {
        Array(repeating: .key(InputRouting.key(wing.key, modifiers: mods)), count: wing.count)
    }

    private func deliver(_ wing: Wing, mods: [Modifier], to session: TerminalSession) async -> Bool {
        let ok = await session.deliver(keys(wing, mods: mods))
        Diag.log("wing \(wing.name) delivered=\(ok)")
        return ok
    }

    private func send(_ wing: Wing, mods: [Modifier]) { keys(wing, mods: mods).forEach { model.activeSession?.send($0) } }

    private func stop() { repeating?.cancel(); repeating = nil; pressed = nil }
}
