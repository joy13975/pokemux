import SwiftUI
import UIKit

/// Hosts the canvas and a scroll view whose only job is to supply scrolling; the canvas repaints from its offset.
final class TerminalContainerView: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    let canvas = TerminalCanvasView()
    let scrollView = UIScrollView()
    let input = TerminalInputView()
    weak var session: TerminalSession? { didSet { input.session = session } }
    private var reportedSize: (Int, Int)?
    private var fitTimer: Timer?
    /// Stays true until the user scrolls away from the bottom, so a resize (keyboard) keeps the newest lines in view.
    private var followsBottom = true
    var onSwipe: ((Swipe, CGFloat) -> Void)?
    private let swipePan = UIPanGestureRecognizer()
    private let wheelPan = UIPanGestureRecognizer()
    private var wheel = WheelAccumulator()
    private var wheelTravel: CGFloat = 0
    private var momentum: Momentum?
    private var momentumLink: CADisplayLink?
    private var momentumPoint = CGPoint.zero
    private let pinch = UIPinchGestureRecognizer()
    private let tap = UITapGestureRecognizer()
    private var touchDown: (point: CGPoint, time: TimeInterval)?
    private var pinchStartSize: CGFloat = 0
    static let fontSizeKey = "terminalFontSize"

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        addSubview(canvas)
        scrollView.delegate = self
        scrollView.alwaysBounceVertical = true
        scrollView.backgroundColor = .clear
        scrollView.showsVerticalScrollIndicator = true
        addSubview(scrollView)
        input.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        input.onMarkedTextChange = { [weak self] in self?.canvas.markedText = $0 }
        input.caretRect = { [weak self] in self?.canvas.cursorRect() ?? .zero }
        addSubview(input)
        tap.addTarget(self, action: #selector(tapped))
        tap.delegate = self
        addGestureRecognizer(tap)
        for pan in [swipePan, wheelPan] { pan.delegate = self; addGestureRecognizer(pan); tap.require(toFail: pan) }
        let saved = UserDefaults.standard.double(forKey: Self.fontSizeKey)
        if saved > 0 { canvas.setFontSize(CGFloat(saved)) }
        pinch.addTarget(self, action: #selector(pinched))
        addGestureRecognizer(pinch)
        swipePan.addTarget(self, action: #selector(swiped))
        wheelPan.addTarget(self, action: #selector(wheeled))
    }

    // MARK: Gestures

    /// Scrollback scrolls natively; a full-screen application that takes the wheel gets wheel lines instead. A mostly horizontal drag switches tabs or pulls the sidebar.
    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: self)
        if pan === swipePan { return abs(velocity.x) > 2 * abs(velocity.y) }
        return session?.grid.wheelMode == true && abs(velocity.y) >= abs(velocity.x)
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    /// Pinching resizes the text; the terminal refits to the new cell count, and the size is remembered.
    @objc private func pinched(_ pinch: UIPinchGestureRecognizer) {
        switch pinch.state {
        case .began: pinchStartSize = canvas.fontSize
        case .changed:
            canvas.setFontSize((pinchStartSize * pinch.scale).rounded(.toNearestOrEven))
            scheduleViewportReport(); render()
        case .ended: UserDefaults.standard.set(Double(canvas.fontSize), forKey: Self.fontSizeKey)
        default: break
        }
    }

    @objc private func swiped(_ pan: UIPanGestureRecognizer) {
        let shortSide = min(window?.bounds.width ?? bounds.width, window?.bounds.height ?? bounds.height)
        let travel = pan.translation(in: self).x
        switch pan.state {
        case .changed: onSwipe?(.moved(travel), shortSide)
        case .ended: onSwipe?(.ended(travel), shortSide)
        case .cancelled, .failed: onSwipe?(.cancelled, shortSide)
        default: break
        }
    }

    @objc private func wheeled(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            stopMomentum(); wheel.reset(); wheelTravel = 0
        case .changed:
            let travel = pan.translation(in: self).y
            sendWheel(points: travel - wheelTravel, at: pan.location(in: self))
            wheelTravel = travel
        case .ended:
            momentumPoint = pan.location(in: self)
            let velocity = pan.velocity(in: self).y
            let coasting = Momentum(velocity: velocity)
            guard coasting.isMoving else { return }
            momentum = coasting
            let link = CADisplayLink(target: self, selector: #selector(coast))
            link.add(to: .main, forMode: .common)
            momentumLink = link
        default:
            break
        }
    }

    @objc private func coast(_ link: CADisplayLink) {
        guard var coasting = momentum, session?.grid.wheelMode == true else { return stopMomentum() }
        sendWheel(points: coasting.advance(by: CGFloat(link.targetTimestamp - link.timestamp)), at: momentumPoint)
        momentum = coasting
        if !coasting.isMoving { stopMomentum() }
    }

    private func stopMomentum() {
        momentumLink?.invalidate(); momentumLink = nil; momentum = nil
    }

    /// Finger travel down scrolls toward earlier output, as the web client does.
    private func sendWheel(points: CGFloat, at point: CGPoint) {
        guard let grid = session?.grid else { return }
        let lines = wheel.lines(forTravel: points)
        guard lines != 0 else { return }
        let col = min(max(0, Int(floor(point.x / canvas.cellWidth))), grid.columns - 1)
        let row = min(max(0, Int(floor((point.y - TerminalCanvasView.blockPadding) / canvas.lineHeight))), grid.rows - 1)
        session?.send(.scroll(lines: lines, col: col, row: row))
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { stopMomentum() }
    }

    /// The cell is taken where the finger landed, as the web client does, so a layout shift during the tap cannot move the click.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if recognizer === tap { touchDown = (touch.location(in: self), touch.timestamp) }
        return true
    }

    /// A tap opens a link under the finger on the phone. Otherwise it brings the keyboard up, and a full-screen application that
    /// takes the mouse first gets a click at that cell if the tap lasted at most 300 ms.
    @objc private func tapped() {
        guard let down = touchDown, let session else { return }
        let grid = session.grid
        let hit = TerminalHit(cellWidth: canvas.cellWidth, lineHeight: canvas.lineHeight, offset: scrollView.contentOffset, padding: TerminalCanvasView.blockPadding,
                              historyLines: canvas.lines.count - grid.screen.count, columns: grid.columns, rows: grid.rows)
        let cell = hit.cell(at: down.point)
        if let cell, let url = TerminalLinks.url(in: canvas.lines, line: cell.line, column: cell.column, columns: grid.columns) {
            UIApplication.shared.open(url)
            return
        }
        if grid.mouseReporting, ProcessInfo.processInfo.systemUptime - down.time <= 0.3, let cell, let row = cell.screenRow(hit) {
            session.send(.mouse(col: cell.column, row: row))
        }
        _ = input.becomeFirstResponder()
    }

    /// Follows the shared keyboard wish: tab switches rebuild this view, and Hide in the strip clears the wish.
    func syncKeyboard(wanted: Bool) {
        if wanted, !input.isFirstResponder, window != nil { _ = input.becomeFirstResponder() }
        if !wanted, input.isFirstResponder { _ = input.resignFirstResponder() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let keyboard = input.keyboard { syncKeyboard(wanted: keyboard.wanted) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        canvas.frame = bounds
        scrollView.frame = bounds
        scheduleViewportReport()
        render()
    }

    /// Cell counts that fit the visible area; the lease follows after the layout settles (the keyboard animates through many sizes).
    private func scheduleViewportReport() {
        fitTimer?.invalidate()
        fitTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { [weak self] _ in
            guard let self, bounds.width > 0, bounds.height > 0 else { return }
            let columns = Int(floor(bounds.width / canvas.cellWidth)), rows = Int(floor((bounds.height - 2 * TerminalCanvasView.blockPadding) / canvas.lineHeight))
            session?.setViewport(columns: columns, rows: rows)
        }
    }

    func render() {
        guard let session else { return }
        canvas.grid = session.grid
        let lineCount = canvas.lines.count
        let contentHeight = max(bounds.height, CGFloat(lineCount) * canvas.lineHeight + 2 * TerminalCanvasView.blockPadding)
        let width = max(bounds.width, CGFloat(session.grid.columns) * canvas.cellWidth)
        scrollView.contentSize = CGSize(width: width, height: contentHeight)
        scrollView.isScrollEnabled = !session.grid.wheelMode
        if followsBottom || scrollView.contentSize.height <= bounds.height {
            scrollView.contentOffset = CGPoint(x: scrollView.contentOffset.x, y: max(0, contentHeight - bounds.height))
        }
        canvas.offset = scrollView.contentOffset
        canvas.setNeedsDisplay()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView.isDragging || scrollView.isDecelerating {
            followsBottom = scrollView.contentOffset.y + bounds.height >= scrollView.contentSize.height - 2 * canvas.lineHeight
        }
        canvas.offset = scrollView.contentOffset
        canvas.setNeedsDisplay()
    }
}

struct TerminalScreen: UIViewRepresentable {
    @ObservedObject var session: TerminalSession
    @ObservedObject var keyboard: KeyboardState
    var onSwipe: (Swipe, CGFloat) -> Void

    func makeUIView(context: Context) -> TerminalContainerView {
        let view = TerminalContainerView()
        view.session = session
        view.input.keyboard = keyboard
        view.onSwipe = onSwipe
        return view
    }

    func updateUIView(_ view: TerminalContainerView, context: Context) {
        _ = session.revision
        view.render()
        view.syncKeyboard(wanted: keyboard.wanted)
    }
}
