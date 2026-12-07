import SwiftUI

struct RootView: View {
    @StateObject private var model = AppModel()
    @State private var width: CGFloat = 390
    @State private var paneHeight: CGFloat = 0
    @Environment(\.scenePhase) private var scenePhase

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    /// `--drawer-width`: min(310, 86% of the width) in portrait and min(380, 48%) in landscape (STYLE-61).
    private var drawerWidth: CGFloat { verticalSizeClass == .compact ? min(380, width * 0.48) : min(310, width * 0.86) }
    /// How far a finger has dragged an open drawer toward its own edge (GEST-43).
    @State private var closeTravel: CGFloat = 0
    @GestureState private var edgeTouch = false
    @State private var edgeDone = false

    private func pulled(_ edge: SwipeZones.Edge) -> (distance: CGFloat, fade: CGFloat) {
        if case .drawer(edge, let distance, _, let fade) = model.swipe { return (distance, fade) }
        return (0, 1)
    }

    /// `--drawer-width` and `.app-drawer`: a drawer follows the finger while pulled and slides in from its edge. The sidebar's scrim is
    /// `#17212c` at 33% and the app drawer's black at 55%, both in proportion to how far the drawer is out (STYLE-62, STYLE-80).
    @ViewBuilder private func drawer(_ edge: SwipeZones.Edge) -> some View {
        let open = edge == .left ? model.sidebarOpen : model.menuOpen
        let (distance, fade) = pulled(edge)
        if open || distance > 0 {
            let progress = open ? 1 - closeTravel / drawerWidth : min(1, distance / drawerWidth)
            let hidden = (1 - progress) * drawerWidth
            // The scrim darkens along p² × (3 − 2p), more gently than the drawer moves at first (GEST-32).
            let smooth = progress * progress * (3 - 2 * progress)
            let scrim = edge == .left ? Color(hex: 0x17212c).opacity(0.33 * smooth) : Color.black.opacity(0.55 * smooth)
            scrim.opacity(fade).ignoresSafeArea().onTapGesture { Motion.settle { closeDrawers() } }
            Group {
                if edge == .left { Sidebar(model: model) { Motion.settle { closeDrawers() } } } else { AppMenu(model: model) { Motion.settle { closeDrawers() } } }
            }
            .frame(width: drawerWidth)
            .opacity(fade)
            .shadow(color: edge == .left ? Color(hex: 0x17212c).opacity(0.1) : .clear, radius: 20, x: 12)
            .offset(x: edge == .left ? -hidden : hidden)
            .frame(maxWidth: .infinity, alignment: edge == .left ? .leading : .trailing)
            .simultaneousGesture(closeDrag(edge), including: open ? .all : .none)
            .accessibilityAddTraits(open ? .isModal : [])
            .transition(.move(edge: edge == .left ? .leading : .trailing))
        }
    }

    /// A horizontal drag inside an open drawer moves it with the finger; letting go at half or more keeps it open, less closes it. A vertical
    /// drag is left to the list (GEST-43).
    private func closeDrag(_ edge: SwipeZones.Edge) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard abs(value.translation.width) >= abs(value.translation.height) || closeTravel > 0 else { return }
                let toward = edge == .left ? -value.translation.width : value.translation.width
                closeTravel = min(max(0, toward), drawerWidth)
            }
            .onEnded { _ in
                let progress = 1 - closeTravel / drawerWidth
                Motion.settle { closeTravel = 0; if progress < 0.5 { closeDrawers() } }
            }
    }

    private func closeDrawers() { model.closeDrawers() }

    /// The two invisible edge strips, 18 pt wide from the top of the screen to the top of the dock: a pull from one drags its drawer out
    /// 1:1, and letting go at half or more opens it (gestures.md GEST-28 to GEST-33). They are how the drawers open from a tab that has
    /// no terminal to swipe on.
    private var edgeStrips: some View {
        HStack(spacing: 0) {
            edgeStrip(.left)
            Spacer(minLength: 0)
            edgeStrip(.right)
        }
        .padding(.bottom, model.floating.dockHeight)
        .ignoresSafeArea(edges: .top)
    }

    private func edgeStrip(_ edge: SwipeZones.Edge) -> some View {
        Color.clear.frame(width: 18).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 8, coordinateSpace: .global)
                .onChanged { value in
                    guard abs(value.translation.width) >= abs(value.translation.height) || model.pulledEdge == edge else { return }
                    let inward = max(0, edge == .left ? value.translation.width : -value.translation.width)
                    model.pullEdge(edge, distance: min(inward, drawerWidth), opens: inward / drawerWidth >= 0.5)
                }
                .onEnded { _ in
                    // Ending the pull and opening the drawer in one transaction keeps the drawer moving from where the finger left it.
                    let opens = model.edgePullOpens
                    Motion.settle { model.endEdgePull(); if opens { model.openDrawer(edge) } }
                }
                .trackingTouch($edgeTouch, completed: $edgeDone))
            .onTouchCancelled(edgeTouch, completed: $edgeDone) { model.endEdgePull() }
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Theme.bg.ignoresSafeArea()
            ContactWatcher(monitor: model.contacts).allowsHitTesting(false)
            content
            if model.phase == .connected { edgeStrips }
            drawer(.left)
            drawer(.right)
            if case .tab(let direction, let progress, let armed, let pull) = model.swipe, model.adjacentTab(direction) != nil {
                // The same icon and the width of the longer label on both sides, whatever the neighbouring tab is called (GEST-13).
                SwipeChip(title: direction < 0 ? "Previous tab" : "Next tab", widest: "Previous tab", icon: "rectangle.on.rectangle", progress: progress, armed: armed, pull: pull, edge: direction < 0 ? .leading : .trailing)
                    .frame(maxWidth: .infinity, alignment: direction < 0 ? .leading : .trailing)
            }
            SendPullChip(keyboard: model.keyboard)
            DialogLayer(model: model)
            if let notice = model.notice {
                Toast(text: notice).frame(maxHeight: .infinity, alignment: .bottom)
                    .onAppear { UIAccessibility.post(notification: .announcement, argument: notice) }
                    .id(notice)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .preferredColorScheme(.dark)
        .task { await model.start() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.activeSession?.foregrounded(); model.desktop?.foregrounded() }
            else if phase == .background { model.activeSession?.backgrounded(); model.desktop?.backgrounded() }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .starting:
            progress("Opening terminals…")
        case .signedOut:
            if model.login.running { progress("Signing in…") }
            else { message("Sign in to your Mac's Pokemux", detail: model.login.failure, action: ("Sign in", model.login.start)) }
        case .failed(let reason):
            message("Can't reach Pokemux", detail: reason, action: ("Retry", { Task { await model.start() } }))
        case .connected:
            VStack(spacing: 0) {
                if let offer = model.updateOffer, !model.sidebarVisible, !model.keyboard.active { UpdateNotice(model: model, offer: offer) }
                if let desktop = model.desktop {
                    desktopContent(desktop)
                } else {
                    TopBar(model: model) { withAnimation(Motion.settle) { model.openDrawer(.left) } }
                    if let workspace = model.workspaceId, let tab = model.currentTab {
                        VStack(spacing: 0) {
                            if tab.type == "terminal" {
                                TerminalPane(model: model, workspace: workspace, surface: tab.id).id(tab.id)
                                InputDock(model: model, settings: model.settings, keyboard: model.keyboard, scratchpad: model.scratchpad, space: paneHeight)
                            } else {
                                BrowserPlaceholder(tab: tab)
                            }
                        }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { paneHeight = $0 }
                        .overlay { if !model.blockSelecting { FloatingLayer(model: model, floating: model.floating, keyboard: model.keyboard, scratchpad: model.scratchpad, settings: model.settings) } }
                    } else {
                        Spacer(minLength: 0)
                        Text("No terminal in this workspace").foregroundStyle(Theme.muted)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    /// Remote Desktop in place of the tab bar and terminal, with the same dock and floating controls acting on the Mac (INPUT-104, FLOAT-59).
    private func desktopContent(_ desktop: DesktopSession) -> some View {
        VStack(spacing: 0) {
            DesktopScreen(model: model, desktop: desktop, keyboard: model.keyboard, settings: model.settings)
            InputDock(model: model, settings: model.settings, keyboard: model.keyboard, scratchpad: model.scratchpad, space: paneHeight)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { paneHeight = $0 }
        .overlay { FloatingLayer(model: model, floating: model.floating, keyboard: model.keyboard, scratchpad: model.scratchpad, settings: model.settings) }
    }

    private func progress(_ title: String) -> some View {
        VStack(spacing: 14) {
            ProgressView().tint(Theme.ink)
            Text(title).font(.footnote).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func message(_ title: String, detail: String?, action: (String, () -> Void)) -> some View {
        VStack(spacing: 14) {
            Text(title).font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
            if let detail { Text(detail).font(.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center) }
            Button(action.0, action: action.1).buttonStyle(.borderedProminent).tint(Theme.action)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct TerminalPane: View {
    @ObservedObject private var session: TerminalSession
    @ObservedObject private var keyboard: KeyboardState
    @ObservedObject private var settings: Settings
    private let model: AppModel

    init(model: AppModel, workspace: String, surface: String) {
        self.model = model
        keyboard = model.keyboard
        settings = model.settings
        session = model.session(workspace: workspace, surface: surface)
    }

    var body: some View {
        VStack(spacing: 0) {
            if session.lost { ConnectionNotice() }
            TerminalScreen(session: session, keyboard: keyboard, settings: model.settings.record, holdFit: { [model] in model.scratchpad.isOpen }, onSelection: { [model] in model.selectionChanged($0) }, onSwipe: { [weak model] event, shortSide in model?.handleSwipe(event, shortSide: shortSide) }, contacts: model.contacts)
        }
        .background {
            Color(red: Double(session.grid.background.red) / 255, green: Double(session.grid.background.green) / 255, blue: Double(session.grid.background.blue) / 255)
                .ignoresSafeArea()
        }
        .onAppear { model.show(session); session.activate() }
        .onDisappear { session.deactivate(); model.hide(session) }
    }
}

/// `.notice`: shown above the terminal while the connection is lost (STYLE-59).
struct ConnectionNotice: View {
    var body: some View {
        Text("Output paused · connection lost. Input disabled.")
            .font(.system(size: 10)).foregroundStyle(Theme.amber)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 10)
            .background(Color(hex: 0x2b2318))
            .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
    }
}

/// The card above the tabs that offers an update from the Mac (STYLE-156, STYLE-157): its title opens the Updates dialog, the button has the
/// Mac install and restart, and the cross dismisses it for this revision.
struct UpdateNotice: View {
    @ObservedObject var model: AppModel
    let offer: UpdateResult

    var body: some View {
        let busy = model.updateProgress != nil
        HStack(spacing: 2) {
            Button { model.dialog = .updates } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.to.line").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.blue)
                    Text(model.updateProgress ?? offer.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 10).padding(.trailing, 8).frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Update details")
            if let action = offer.action {
                Button { Task { await model.installUpdate(replacing: offer.running ?? "") } } label: {
                    Text(action).font(.system(size: 13, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 16).frame(minHeight: 44)
                        .background(Theme.action.opacity(busy ? 0.6 : 1), in: RoundedRectangle(cornerRadius: 9))
                }
                .disabled(busy).accessibilityIdentifier("update-apply")
            }
            Button { model.dismissUpdate() } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted).frame(width: 44, height: 44)
            }
            .disabled(busy).accessibilityLabel("Later")
        }
        .padding(4)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 9, y: 3)
        .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 6)
        .accessibilityElement(children: .contain).accessibilityLabel("Pokemux update")
    }
}

/// A tab that is not a terminal: its address and a note that Pokemux streams terminals only, with no input dock (NAV-66, STYLE-60).
struct BrowserPlaceholder: View {
    let tab: TreeSurface

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tab.url ?? tab.title).font(.mono(11)).foregroundStyle(Theme.ink)
                .padding(10).frame(maxWidth: 380, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.line, lineWidth: 1))
            Text("Browser tab on the Mac. Pokemux currently streams terminal tabs.")
                .font(.system(size: 13)).foregroundStyle(Theme.muted).lineSpacing(6).frame(maxWidth: 380, alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(22).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper.ignoresSafeArea())
    }
}

/// `.toast`: a short message over the bottom of the screen.
struct Toast: View {
    let text: String

    var body: some View {
        Text(text).font(.system(size: 11)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
            .padding(.horizontal, 17).padding(.vertical, 11)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.blue, lineWidth: 1))
            .padding(.bottom, 180).padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false)
    }
}

/// The chip for a drag on the action button in progress (scratchpad.md SCRATCH-61a, SCRATCH-61b). Down enters read mode: the system keyboard draws over
/// every window of the app, so the chip cannot cover it and stands on its top edge instead. Left sends and then enters read mode: the chip hangs
/// from the left edge, which the finger is moving toward.
private struct SendPullChip: View {
    @ObservedObject var keyboard: KeyboardState

    var body: some View {
        if let pull = keyboard.sendPull {
            switch pull.action {
            case .readMode:
                SwipeChip(title: "Read mode", progress: pull.progress, armed: pull.armed, pull: pull.progress, edge: .bottom, showsGaugeOnlyWhenArmed: false, identifier: "keyboard-pull-chip")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            case .sendAndRead:
                SwipeChip(title: "Send and read", progress: pull.progress, armed: pull.armed, pull: pull.progress, edge: .leading, showsGaugeOnlyWhenArmed: false, identifier: "send-pull-chip")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// The edge a pull chip hangs from.
enum ChipEdge { case leading, trailing, bottom }

/// `.swipe-break` (GEST-15a): the chip's outline from its screen edge, around its rounded end and back to the edge.
struct ChipOutline: Shape {
    let edge: ChipEdge

    func path(in rect: CGRect) -> Path {
        let radius = rect.height / 2, inset: CGFloat = 1.5
        var path = Path()
        if edge == .bottom {
            path.move(to: CGPoint(x: inset, y: rect.maxY))
            path.addLine(to: CGPoint(x: inset, y: radius))
            path.addArc(center: CGPoint(x: radius, y: radius), radius: radius - inset, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
            path.addLine(to: CGPoint(x: rect.maxX - radius, y: inset))
            path.addArc(center: CGPoint(x: rect.maxX - radius, y: radius), radius: radius - inset, startAngle: .degrees(270), endAngle: .degrees(360), clockwise: false)
            path.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.maxY))
            return path
        }
        let leading = edge == .leading
        let from = leading ? rect.minX : rect.maxX, turn = leading ? rect.maxX - radius : rect.minX + radius
        path.move(to: CGPoint(x: from, y: inset))
        path.addLine(to: CGPoint(x: turn, y: inset))
        path.addArc(center: CGPoint(x: turn, y: radius), radius: radius - inset, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: !leading)
        path.addLine(to: CGPoint(x: from, y: rect.height - inset))
        return path
    }
}

/// `.swipe-chip`: names where a pull is heading, on the edge it lies toward; it turns action-blue once releasing will do it, and its
/// outline fills (`pull`) with the pull's progress toward that.
struct SwipeChip: View {
    let title: String
    /// The longest label the chip can show on any side, so the chip has one width.
    var widest: String?
    var icon: String?
    let progress: CGFloat
    let armed: Bool
    let pull: CGFloat
    let edge: ChipEdge
    var showsGaugeOnlyWhenArmed = true
    var identifier = "swipe-chip"

    var body: some View {
        let leading = edge == .leading
        let shape = switch edge {
        case .bottom: UnevenRoundedRectangle(topLeadingRadius: 28, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 28)
        default: UnevenRoundedRectangle(topLeadingRadius: leading ? 0 : 28, bottomLeadingRadius: leading ? 0 : 28, bottomTrailingRadius: leading ? 28 : 0, topTrailingRadius: leading ? 28 : 0)
        }
        HStack(spacing: 10) {
            if edge == .bottom { Image(systemName: "chevron.down").font(.system(size: 20, weight: .medium)).accessibilityHidden(true) }
            if leading { Image(systemName: "chevron.left").font(.system(size: 20, weight: .medium)).accessibilityHidden(true) }
            if let icon { Image(systemName: icon).font(.system(size: 16, weight: .medium)).accessibilityHidden(true) }
            Text(widest ?? title).hidden().accessibilityHidden(true).overlay(alignment: .leading) { Text(title) }.font(.system(size: 15, weight: .semibold)).lineLimit(1)
            if edge == .trailing { Image(systemName: "chevron.right").font(.system(size: 20, weight: .medium)).accessibilityHidden(true) }
        }
        .foregroundStyle(armed ? Color.white : Theme.ink)
        .padding(.leading, edge == .bottom ? 22 : leading ? 14 : 22).padding(.trailing, edge == .bottom ? 22 : leading ? 22 : 14)
        .frame(height: 56)
        .background(armed ? Theme.action : Theme.chrome, in: shape)
        .overlay(shape.stroke(armed ? Theme.blue : Theme.line, lineWidth: 1))
        .overlay {
            ZStack {
                ChipOutline(edge: edge).stroke(Color.white.opacity(0.28), style: StrokeStyle(lineWidth: 3))
                ChipOutline(edge: edge).trim(from: 0, to: pull).stroke(Color.white, style: StrokeStyle(lineWidth: 3))
            }
            .padding(-1).opacity(armed || !showsGaugeOnlyWhenArmed ? 1 : 0).animation(.easeOut(duration: 0.1), value: armed)
        }
        .shadow(color: armed ? Theme.blue.opacity(0.4) : .black.opacity(0.67), radius: armed ? 2 : 12, y: armed ? 0 : 6)
        .opacity(0.55 + 0.45 * progress)
        .offset(x: edge == .bottom ? 0 : (1 - progress) * (leading ? -40 : 40), y: edge == .bottom ? (1 - progress) * 40 : 0)
        .allowsHitTesting(false)
        .accessibilityIdentifier(identifier)
    }
}
