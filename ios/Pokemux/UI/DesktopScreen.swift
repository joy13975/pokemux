import SwiftUI

/// The Remote Desktop screen: a header, then the Mac's screen driven as a touchpad (navigation.md NAV-129 to NAV-132, styling.md STYLE-160 to STYLE-162).
struct DesktopScreen: View {
    @ObservedObject var model: AppModel
    @ObservedObject var desktop: DesktopSession
    @ObservedObject var keyboard: KeyboardState
    @ObservedObject var settings: Settings

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack(alignment: .top) {
                DesktopStage(session: desktop, keyboard: keyboard, typing: keyboard.wanted, ready: desktop.ready, cursorSize: settings.record.desktopCursorSize)
                if !desktop.status.isEmpty {
                    Text(desktop.status).font(.system(size: 12)).foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                        .background(Theme.chrome, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line, lineWidth: 1))
                        .padding(.horizontal, 16).padding(.top, 18)
                        .accessibilityIdentifier("desktop-status")
                }
            }
        }
    }

    /// `.workspacehead` on the Desktop: back, sidebar, the title filling the row, and Settings (STYLE-160). No App menu button.
    private var header: some View {
        HStack(spacing: 0) {
            Button { model.closeDesktop() } label: { Text("←") }
                .buttonStyle(IconButtonStyle()).accessibilityLabel("Back to terminals")
            Button { withAnimation(Motion.settle) { model.openDrawer(.left) } } label: { WebIcon(name: .host, size: 17) }
                .buttonStyle(IconButtonStyle()).accessibilityLabel("Open sidebar")
            Text("Desktop").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 4)
            Button { model.dialog = .settings } label: {
                Text("Settings").font(.system(size: 11)).foregroundStyle(Theme.ink).padding(.horizontal, 12).frame(minHeight: 44)
            }
        }
        .frame(minHeight: 46)
        .background(alignment: .bottom) {
            Theme.chrome.overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
                .ignoresSafeArea(edges: [.top, .horizontal])
        }
    }
}

/// The touch surface (`.desktop-stage`): the Mac's picture on `#06080b`, the remote pointer over it, and the invisible text input.
struct DesktopStage: UIViewRepresentable {
    let session: DesktopSession
    let keyboard: KeyboardState
    /// Passed by value so a change to it reaches `updateUIView`.
    let typing: Bool
    let ready: Bool
    let cursorSize: Double

    func makeUIView(context: Context) -> DesktopStageView { DesktopStageView(session: session, keyboard: keyboard) }

    func updateUIView(_ view: DesktopStageView, context: Context) {
        view.cursorSize = cursorSize
        view.cursorHidden = !ready
        view.syncKeyboard(wanted: typing)
    }
}

final class DesktopStageView: UIView {
    private let session: DesktopSession
    private let input = TerminalInputView()
    private let cursor = CAShapeLayer()
    private var ids: [ObjectIdentifier: Int] = [:]
    private var nextId = 0

    /// The arrow's own box, from `M2 1v23l6-6 5 9 4-2-5-9h9Z` in a 24 × 28 viewBox (STYLE-162).
    private static let arrow: CGPath = {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 2, y: 1))
        for point in [(2.0, 24.0), (8.0, 18.0), (13.0, 27.0), (17.0, 25.0), (12.0, 16.0), (21.0, 16.0)] { path.addLine(to: CGPoint(x: point.0, y: point.1)) }
        path.closeSubpath()
        return path
    }()

    var cursorHidden = true { didSet { cursor.isHidden = cursorHidden } }
    var cursorSize: Double = 12 { didSet { if cursorSize != oldValue { cursor.setAffineTransform(CGAffineTransform(scaleX: cursorSize / 24, y: cursorSize / 24)) } } }

    init(session: DesktopSession, keyboard: KeyboardState) {
        self.session = session
        super.init(frame: .zero)
        backgroundColor = UIColor(red: 6 / 255, green: 8 / 255, blue: 11 / 255, alpha: 1)
        clipsToBounds = true
        isMultipleTouchEnabled = true
        accessibilityLabel = "Remote desktop touchpad"
        accessibilityIdentifier = "desktop-stage"
        layer.addSublayer(session.canvas)
        cursor.path = Self.arrow
        cursor.bounds = CGRect(x: 0, y: 0, width: 24, height: 28)
        cursor.anchorPoint = .zero
        cursor.fillColor = UIColor.white.cgColor
        cursor.strokeColor = UIColor(white: 0x11 / 255, alpha: 1).cgColor
        cursor.lineWidth = 1.5
        cursor.shadowOffset = CGSize(width: 0, height: 1)
        cursor.shadowRadius = 2
        cursor.shadowOpacity = 1
        cursor.isHidden = true
        cursor.setAffineTransform(CGAffineTransform(scaleX: cursorSize / 24, y: cursorSize / 24))
        layer.addSublayer(cursor)
        input.session = session
        input.keyboard = keyboard
        input.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        addSubview(input)
        session.onLayout = { [weak self] view in self?.apply(view) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The picture's box and the pointer's place on it; the pointer glows while holding or dragging.
    private func apply(_ view: DesktopPointer.View) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        session.canvas.frame = CGRect(x: view.left, y: view.top, width: view.width, height: view.height)
        cursor.position = CGPoint(x: view.left + view.pointerX * view.width, y: view.top + view.pointerY * view.height)
        let glowing = view.holding || view.dragging
        cursor.shadowColor = glowing ? UIColor(red: 0x80 / 255, green: 0xaa / 255, blue: 1, alpha: 1).cgColor : UIColor.black.cgColor
        cursor.shadowRadius = glowing ? 6 : 2
        cursor.shadowOffset = glowing ? .zero : CGSize(width: 0, height: 1)
        CATransaction.commit()
        let state = view.dragging ? ", dragging" : view.holding ? ", holding" : ""
        let zoom = view.zoom.formatted(.number.precision(.fractionLength(1)))
        accessibilityValue = "pointer \(Int((view.pointerX * 100).rounded()))%, \(Int((view.pointerY * 100).rounded()))%, zoom \(zoom)\(state)"
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        session.layoutStage(bounds.size)
    }

    func syncKeyboard(wanted: Bool) {
        if wanted, !input.isFirstResponder, window != nil { _ = input.becomeFirstResponder() }
        if !wanted, input.isFirstResponder { _ = input.resignFirstResponder() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, let keyboard = input.keyboard { syncKeyboard(wanted: keyboard.wanted) }
    }

    // MARK: Touches (DESK-12 to DESK-25)

    private func id(for touch: UITouch) -> Int {
        if let existing = ids[ObjectIdentifier(touch)] { return existing }
        nextId += 1
        ids[ObjectIdentifier(touch)] = nextId
        return nextId
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { session.touchDown(id(for: touch), touch.location(in: self), at: touch.timestamp) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { if let id = ids[ObjectIdentifier(touch)] { session.touchMove(id, touch.location(in: self), at: touch.timestamp) } }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let id = ids.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            session.touchUp(id, touch.location(in: self), at: touch.timestamp)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        ids.removeAll()
        session.touchCancel()
    }
}
