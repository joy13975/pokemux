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
    private var pinToBottomOnRender = false
    private var keyboardWasWanted = false
    /// True while the Scratchpad is open.
    var holdFit: () -> Bool = { false }
    var onSwipe: ((Swipe, CGFloat) -> Void)?
    /// The fingers on the screen: a second one turns a wheel drag into a local pan (GEST-60).
    var contacts: ContactMonitor?
    private let swipePan = UIPanGestureRecognizer()
    private let wheelPan = UIPanGestureRecognizer()
    private var wheel = WheelAccumulator()
    private var wheelTravel = CGPoint.zero
    /// The drag has had a second finger: it pans the content and never coasts, even after the second finger lifts (GEST-60).
    private var wheelPansLocally = false
    private var localPanFinger = CGPoint.zero
    private var swipeStartOffset: CGFloat = 0
    private var swipeStartY: CGFloat = 0
    /// Every wheel step of a drag and its coast targets the cell where the finger first touched (GEST-56).
    private var wheelStart = CGPoint.zero
    private var momentum: Momentum?
    private var momentumLink: CADisplayLink?
    private var momentumPoint = CGPoint.zero
    private let pinch = UIPinchGestureRecognizer()
    private let tap = UITapGestureRecognizer()
    private let hold = UILongPressGestureRecognizer()
    private var overlay: BlockSelectionOverlay?
    private let nativeSelection = NativeSelectionView()
    /// The grid taken when the selection began; painting stops on it (TERM-109).
    private var frozenGrid: GridModel?
    /// Told when a selection opens or closes, and when it starts, so the shell can close what the selection closes (TERM-107, TERM-110).
    var onSelection: (Bool) -> Void = { _ in }
    private var suppressTap = false
    var isSelecting: Bool { overlay != nil || nativeSelection.isActive }
    private var touchDown: (point: CGPoint, time: TimeInterval)?
    private var pinchStartSize: CGFloat = 0
    /// The device's saved settings; Text size is the size the terminal asks the phone for, whatever the local zoom is.
    var settings: Customizations = Customizations() {
        didSet {
            if settings.blockSelection != oldValue.blockSelection { closeSelection() }
            guard settings.typingSize != oldValue.typingSize else { return }
            // Moving the Text size slider returns to it at once, clearing a local zoom (GEST-65).
            manualSize = nil
            canvas.setFontSize(textSize)
            scheduleViewportReport(); render()
        }
    }

    private var textSize: CGFloat { CGFloat(settings.typingSize) }

    /// The Text size the last viewport report was measured with.
    private var fittedTextSize: CGFloat?

    /// A local zoom (pinch or Zoom toggle) that is never saved; nil shows the saved Text size (GEST-65).
    private(set) var manualSize: CGFloat? { didSet { if manualSize != oldValue { closeSelection(); canvas.setFontSize(manualSize ?? textSize); render() } } }

    /// The size at which the whole grid fits the view, never above 16 pt (floating.md FLOAT-51 `full`).
    private var fullViewSize: CGFloat {
        guard let grid = session?.grid else { return textSize }
        let base = TerminalCanvasView.metrics(forSize: 16), pad = 2 * TerminalCanvasView.blockPadding
        let content = CGFloat(canvas.lines.count) * base.lineHeight
        return 16 * min(1, bounds.width / (CGFloat(grid.columns) * base.cellWidth), (bounds.height - pad) / max(content, 1))
    }

    func resetZoom() { manualSize = nil }

    /// Zoom toggle: the full-grid size, or back to the saved Text size when already there.
    func toggleZoom() {
        if abs(canvas.fontSize - fullViewSize) < 0.16 { manualSize = nil } else {
            manualSize = fullViewSize
            scrollView.contentOffset.x = 0
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        addSubview(canvas)
        scrollView.delegate = self
        scrollView.alwaysBounceVertical = true
        scrollView.backgroundColor = .clear
        scrollView.showsVerticalScrollIndicator = true
        addSubview(scrollView)
        addSubview(nativeSelection)
        nativeSelection.onSelection = { [weak self] present in self?.nativeSelectionChanged(present) }
        nativeSelection.onReference = { [weak self] text in if let reference = TerminalReference.parse(text) { self?.session?.open(reference) } }
        input.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        input.onMarkedTextChange = { [weak self] in self?.canvas.markedText = $0 }
        input.copySelection = { [weak self] in self?.copySelectionIfAny() ?? false }
        input.caretRect = { [weak self] in self?.canvas.cursorRect() ?? .zero }
        addSubview(input)
        tap.addTarget(self, action: #selector(tapped))
        tap.delegate = self
        addGestureRecognizer(tap)
        hold.minimumPressDuration = 0.5
        hold.allowableMovement = 8
        hold.delegate = self
        hold.addTarget(self, action: #selector(held))
        addGestureRecognizer(hold)
        for pan in [swipePan, wheelPan] { pan.delegate = self; addGestureRecognizer(pan); tap.require(toFail: pan) }
        pinch.addTarget(self, action: #selector(pinched))
        addGestureRecognizer(pinch)
        scrollView.isDirectionalLockEnabled = true
        swipePan.addTarget(self, action: #selector(swiped))
        wheelPan.addTarget(self, action: #selector(wheeled))
    }

    // MARK: Gestures

    /// Scrollback scrolls natively; a full-screen application that takes the wheel gets wheel lines instead. A mostly horizontal drag switches tabs or pulls the sidebar.
    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        if isSelecting, recognizer === swipePan || recognizer === wheelPan || recognizer === pinch { return false }
        guard let pan = recognizer as? UIPanGestureRecognizer, pan === swipePan || pan === wheelPan else { return true }
        // Nothing is decided until the finger has moved; then the larger travel wins for the rest of the contact (GEST-7).
        let travel = pan.translation(in: self), horizontal = abs(travel.x) >= abs(travel.y)
        if pan === swipePan { return horizontal }
        return session?.grid.wheelMode == true && !horizontal
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        let scroll = scrollView.panGestureRecognizer
        if recognizer === swipePan && other === scroll || recognizer === scroll && other === swipePan { return true }
        if recognizer === wheelPan || other === wheelPan || recognizer === swipePan || other === swipePan { return false }
        return true
    }

    /// Pinching zooms the text locally, between the smaller of the start size and the full-grid size and 22 pt, keeping the content under
    /// the fingers' midpoint under it. The terminal's phone size stays at the saved Text size and nothing is saved (GEST-64, GEST-65).
    @objc private func pinched(_ pinch: UIPinchGestureRecognizer) {
        switch pinch.state {
        case .began: pinchStartSize = canvas.fontSize; session?.followsCursor = false
        case .changed:
            let old = canvas.fontSize
            manualSize = min(max(pinchStartSize * pinch.scale, min(pinchStartSize, fullViewSize)), TerminalCanvasView.fontSizes.upperBound)
            let ratio = canvas.fontSize / old, mid = pinch.location(in: self)
            scrollView.contentOffset = CGPoint(x: max(0, (scrollView.contentOffset.x + mid.x) * ratio - mid.x), y: max(0, (scrollView.contentOffset.y + mid.y) * ratio - mid.y))
        default: break
        }
    }

    @objc private func swiped(_ pan: UIPanGestureRecognizer) {
        let shortSide = min(window?.bounds.width ?? bounds.width, window?.bounds.height ?? bounds.height)
        if pan.state == .began {
            swipeStartOffset = scrollView.contentOffset.x
            swipeStartY = 0
            session?.followsCursor = false
        }
        let delta = pan.translation(in: self)
        let maxOffset = max(0, scrollView.contentSize.width - bounds.width)
        let travel = SwipeTravel.overscroll(dx: delta.x, startOffset: swipeStartOffset, maxOffset: maxOffset)
        if travel == 0 { swipeStartY = delta.y }
        let dy = delta.y - swipeStartY
        switch pan.state {
        case .began, .changed:
            if session?.grid.wheelMode == true { scrollView.contentOffset.x = min(maxOffset, max(0, swipeStartOffset - delta.x)) }
            onSwipe?(.moved(travel, dy: dy), shortSide)
        case .ended: onSwipe?(.ended(travel, dy: dy), shortSide)
        case .cancelled, .failed: onSwipe?(.cancelled, shortSide)
        default: break
        }
    }

    @objc private func wheeled(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            stopMomentum(); wheel = WheelAccumulator(pointsPerLine: 24 / CGFloat(settings.scrollSensitivity)); wheelTravel = .zero; wheelPansLocally = false
            wheelStart = pan.location(in: self)
            session?.followsCursor = false
        case .changed:
            let travel = pan.translation(in: self), finger = pan.location(ofTouch: 0, in: self)
            if contacts?.multiTouch == true {
                // The first finger's own movement, since the translation of two touches is their midpoint's.
                if wheelPansLocally { panContent(by: CGPoint(x: finger.x - localPanFinger.x, y: finger.y - localPanFinger.y)) }
                wheelPansLocally = true
            } else if !wheelPansLocally {
                sendWheel(points: travel.y - wheelTravel.y, at: wheelStart)
            }
            localPanFinger = finger
            wheelTravel = travel
        case .ended:
            guard !wheelPansLocally else { return }
            momentumPoint = wheelStart
            let velocity = pan.velocity(in: self).y
            let coasting = Momentum(velocity: velocity, inertia: CGFloat(settings.scrollInertia), pointsPerLine: wheel.pointsPerLine)
            guard coasting.isMoving else { return }
            momentum = coasting
            let link = CADisplayLink(target: self, selector: #selector(coast))
            link.add(to: .main, forMode: .common)
            momentumLink = link
        default:
            break
        }
    }

    /// The content follows the finger 1:1 on both axes, stopping at its edges (GEST-67).
    private func panContent(by delta: CGPoint) {
        let maxX = max(0, scrollView.contentSize.width - bounds.width), maxY = max(0, scrollView.contentSize.height - bounds.height)
        scrollView.contentOffset = CGPoint(x: min(max(0, scrollView.contentOffset.x - delta.x), maxX), y: min(max(0, scrollView.contentOffset.y - delta.y), maxY))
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
        if newWindow == nil {
            stopMomentum()
            closeSelection()
            if bounds.height > 0 {
                let atEnd = scrollView.contentOffset.y + bounds.height >= scrollView.contentSize.height - 1
                session?.viewport = (scrollView.contentOffset, manualSize, atEnd)
            }
        }
    }

    /// The cell is taken where the finger landed, as the web client does, so a layout shift during the tap cannot move the click.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if recognizer === tap {
            touchDown = (touch.location(in: self), touch.timestamp)
            // A press anywhere on the terminal closes the keys panel (INPUT-59) and stops the view following the cursor (TERM-82).
            input.keyboard?.panelOpen = false
            session?.followsCursor = false
        }
        // A new touch drops the wheel steps still waiting to be sent (GEST-59).
        if recognizer === tap { session?.dropQueuedScrolls() }
        // A press anywhere outside the handles and Copy closes the selection and is not also a terminal tap (TERM-118).
        if recognizer === tap, isSelecting, !(touch.view?.isDescendant(of: overlay ?? nativeSelection) ?? false) { suppressTap = true; closeSelection() }
        return true
    }

    /// A tap opens a link or a file path under the finger on the phone; otherwise a full-screen application that takes the mouse gets a click at that
    /// cell if the tap lasted at most 300 ms. A tap never opens the keyboard (INPUT-3).
    @objc private func tapped() {
        if suppressTap { suppressTap = false; return }
        guard let down = touchDown, let session else { return }
        let grid = session.grid
        let hit = TerminalHit(cellWidth: canvas.cellWidth, lineHeight: canvas.lineHeight, offset: scrollView.contentOffset, padding: TerminalCanvasView.blockPadding,
                              historyLines: canvas.lines.count - grid.screen.count, columns: grid.columns, rows: grid.rows)
        let cell = hit.cell(at: down.point)
        if let cell, let url = TerminalLinks.url(in: canvas.lines, line: cell.line, column: cell.column, columns: grid.columns) {
            UIApplication.shared.open(url)
            return
        }
        let quick = ProcessInfo.processInfo.systemUptime - down.time <= 0.3
        let click = { [weak session] in
            if grid.mouseReporting, quick, let cell, let row = cell.screenRow(hit) {
                session?.send(.mouse(col: cell.column, row: row))
            }
        }
        // Text that looks like a path opens the file when the Mac has it; otherwise the tap goes on as any other (TERM-98a). A held
        // selection owns the touch, so a tap on a selected path stays a tap on the selection (TERM-94).
        if !nativeSelection.isActive, let cell, let path = TerminalLinks.path(in: canvas.lines, line: cell.line, column: cell.column, columns: grid.columns) {
            session.openTapped(path: path, notAFile: click)
            return
        }
        click()
    }

    // MARK: Block selection (terminal.md TERM-105 to TERM-122)

    private var hit: TerminalHit {
        let grid = frozenGrid ?? session!.grid
        return TerminalHit(cellWidth: canvas.cellWidth, lineHeight: canvas.lineHeight, offset: scrollView.contentOffset, padding: TerminalCanvasView.blockPadding,
                           historyLines: canvas.lines.count - grid.screen.count, columns: grid.columns, rows: grid.rows)
    }

    /// The cell under a point after the edge easing, so the edge cells can be reached from inside the rim (TERM-113).
    private func easedCell(at point: CGPoint) -> TerminalHit.Cell? {
        let rimX = BlockSelection.rim(extent: bounds.width), rimY = BlockSelection.rim(extent: bounds.height)
        let eased = CGPoint(x: BlockSelection.eased(point.x, min: 0, max: bounds.width, rim: rimX), y: BlockSelection.eased(point.y, min: 0, max: bounds.height, rim: rimY))
        return hit.cell(at: eased)
    }

    @objc private func held(_ press: UILongPressGestureRecognizer) {
        guard let session else { return }
        switch press.state {
        case .began:
            guard overlay == nil, !nativeSelection.isActive, !input.isComposing else { press.state = .cancelled; return }
            let point = press.location(in: self)
            let cell = hit.cell(at: point)
            // A held link opens nothing and starts no selection; a tap opens it (TERM-93).
            if let cell, TerminalLinks.url(in: canvas.lines, line: cell.line, column: cell.column, columns: session.grid.columns) != nil { press.state = .cancelled; return }
            guard session.paintedIsCurrent else {
                session.toast("Wait for the terminal to finish drawing, then try Select block again."); press.state = .cancelled; return
            }
            guard let cell else { press.state = .cancelled; return }
            stopMomentum()
            session.followsCursor = false
            if !settings.blockSelection { beginNativeSelection(at: point); return }
            scrollView.panGestureRecognizer.isEnabled = false
            let frozen = session.grid.snapshot()
            frozenGrid = frozen
            let lines = (frozen.activeScreen == "alternate" ? [] : frozen.history) + frozen.screen
            let selection = BlockSelectionOverlay(lines: lines, start: cell, geometry: { [weak self] in
                guard let self else { return .init(cellWidth: 1, lineHeight: 1, padding: 0, offset: .zero) }
                return .init(cellWidth: canvas.cellWidth, lineHeight: canvas.lineHeight, padding: TerminalCanvasView.blockPadding, offset: scrollView.contentOffset)
            })
            selection.frame = bounds
            selection.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            selection.cellProvider = { [weak self] in self?.easedCell(at: $0) }
            selection.onCopy = { [weak session] text in UIPasteboard.general.string = text; session?.toast("Copied") }
            addSubview(selection)
            overlay = selection
            selection.beginDrawing()
            onSelection(true)
            render()
        case .changed:
            if let cell = easedCell(at: press.location(in: self)) { overlay?.move(end: cell) }
        case .ended, .cancelled, .failed:
            if overlay != nil { scrollView.panGestureRecognizer.isEnabled = true }
            overlay?.finishDrawing()
            if nativeSelection.isActive, press.state == .ended { nativeSelection.showCallout() }
        default: break
        }
    }

    /// Native selection: the text view takes over the painted text, and painting stops while a selection exists (TERM-99, TERM-101).
    private func beginNativeSelection(at point: CGPoint) {
        guard let session else { return }
        let frozen = session.grid.snapshot()
        let lines = (frozen.activeScreen == "alternate" ? [] : frozen.history) + frozen.screen
        nativeSelection.load(rows: PlainText.rows(lines), fontSize: canvas.fontSize, lineHeight: canvas.lineHeight)
        placeNativeSelection()
        nativeSelection.begin(at: convert(point, to: nativeSelection))
        if nativeSelection.selectedRange.length == 0 { nativeSelection.end() }
    }

    /// The text view is as tall as the whole terminal and moves with its scroll, so its lines sit exactly where the canvas draws them.
    private func placeNativeSelection() {
        let offset = scrollView.contentOffset, size = scrollView.contentSize
        nativeSelection.frame = CGRect(x: -offset.x, y: -offset.y, width: max(size.width, bounds.width), height: size.height)
    }

    private func nativeSelectionChanged(_ present: Bool) {
        if present, let session {
            frozenGrid = session.grid.snapshot()
            onSelection(true)
        } else if !present, frozenGrid != nil, overlay == nil {
            frozenGrid = nil
            onSelection(false)
            render()
        }
    }

    /// With a selection open, Ctrl-C or Ctrl-X copies it and sends nothing to the terminal (TERM-104, INPUT-28). Returns whether it did.
    func copySelectionIfAny() -> Bool {
        if let overlay, !overlay.text.isEmpty {
            UIPasteboard.general.string = overlay.text
            session?.toast("Copied")
            return true
        }
        if nativeSelection.isActive, let range = nativeSelection.selectedTextRange, !range.isEmpty, let text = nativeSelection.text(in: range) {
            UIPasteboard.general.string = text
            return true
        }
        return false
    }

    /// Closes the selection and paints the latest frame (TERM-118, TERM-120).
    /// Another screen takes the keyboard focus the native selection's handles need; the selection is kept across it (TERM-97).
    func suspendSelection() { nativeSelection.suspend() }
    func resumeSelection() { nativeSelection.resume() }

    func closeSelection() {
        if nativeSelection.isActive { nativeSelection.end(); return }
        guard let selection = overlay else { return }
        selection.removeFromSuperview()
        overlay = nil
        frozenGrid = nil
        scrollView.panGestureRecognizer.isEnabled = true
        onSelection(false)
        render()
    }

    /// Follows typing mode: tab switches rebuild this view, and the keyboard toggle turns it on and off.
    func syncKeyboard(wanted: Bool) {
        if wanted, !input.isFirstResponder, window != nil { _ = input.becomeFirstResponder() }
        if !wanted, input.isFirstResponder { _ = input.resignFirstResponder() }
        // Closing the keyboard returns a local zoom to the saved Text size (GEST-65).
        if !wanted, keyboardWasWanted, settings.restoreOverview { manualSize = nil }
        keyboardWasWanted = wanted
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let keyboard = input.keyboard { syncKeyboard(wanted: keyboard.wanted) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        // A terminal scrolled to the bottom stays there when the visible area changes (TERM-84); one being read stays put.
        let wasAtBottom = scrollView.contentOffset.y + scrollView.frame.height >= scrollView.contentSize.height - TerminalCanvasView.blockPadding - 1
        super.layoutSubviews()
        canvas.frame = bounds
        scrollView.frame = bounds
        overlay?.frame = bounds
        if nativeSelection.isActive { placeNativeSelection() }
        if wasAtBottom, scrollView.contentSize.height > bounds.height { pinToBottomOnRender = true }
        scheduleViewportReport()
        render()
        if let viewport = session?.viewport, bounds.height > 0 {
            session?.viewport = nil
            manualSize = viewport.zoom
            let end = max(0, scrollView.contentSize.height - bounds.height)
            scrollView.contentOffset = CGPoint(x: min(viewport.offset.x, max(0, scrollView.contentSize.width - bounds.width)),
                                               y: viewport.following ? end : min(viewport.offset.y, end))
        }
    }

    /// Cell counts that fit the visible area, asked of the lease after the layout settles (the keyboard animates through many sizes). The
    /// first measurement is not delayed, so the stream can carry it.
    private func scheduleViewportReport() {
        fitTimer?.invalidate()
        fitTimer = Timer.scheduledTimer(withTimeInterval: session?.hasWantedSize == false ? 0 : 0.15, repeats: false) { [weak self] _ in self?.reportViewport() }
    }

    /// With the keyboard open the fit keeps the height it had for the same width; otherwise it uses the visible height plus the keyboard's
    /// (TERM-126). While the Scratchpad is open it is not recomputed, except for the first measurement and a changed Text size (TERM-127).
    private func reportViewport() {
        guard let session, bounds.width > 0, bounds.height > 0 else { return }
        if holdFit(), session.hasWantedSize, fittedTextSize == textSize { return }
        var height = bounds.height
        if input.keyboard?.visible == true || holdFit() {
            if let rest = session.sizing.resting, rest.width == bounds.width { height = rest.height } else { height += input.keyboard?.keyboardHeight ?? 0 }
        } else {
            session.sizing.resting = bounds.size
        }
        fittedTextSize = textSize
        let base = TerminalCanvasView.metrics(forSize: textSize)
        session.setViewport(columns: Int(floor(bounds.width / base.cellWidth)), rows: Int(floor((height - 2 * TerminalCanvasView.blockPadding) / base.lineHeight)))
    }

    func render() {
        guard let session else { return }
        // A view that sits at the bottom stays there as output arrives, whatever has turned cursor following off; one scrolled up stays put.
        let wasAtBottom = scrollView.contentSize.height > 0 && scrollView.contentOffset.y >= max(0, scrollView.contentSize.height - bounds.height) - 1
        canvas.grid = frozenGrid ?? session.grid
        let lineCount = canvas.lines.count
        let contentHeight = max(bounds.height, CGFloat(lineCount) * canvas.lineHeight + 2 * TerminalCanvasView.blockPadding)
        let width = max(bounds.width, CGFloat((frozenGrid ?? session.grid).columns) * canvas.cellWidth)
        scrollView.contentSize = CGSize(width: width, height: contentHeight)
        scrollView.isScrollEnabled = !session.grid.wheelMode
        let maxOffset = max(0, contentHeight - bounds.height)
        var y = min(scrollView.contentOffset.y, maxOffset)
        if pinToBottomOnRender || (wasAtBottom && !isSelecting && !scrollView.isDragging && !scrollView.isDecelerating) { y = maxOffset }
        pinToBottomOnRender = false
        // The view follows the cursor only after input, never while a finger is on it or it is coasting (TERM-78, TERM-82).
        if (session.followsCursor || input.isFirstResponder), !isSelecting, !scrollView.isDragging, !scrollView.isDecelerating, let reveal = revealOffset(current: y, contentHeight: contentHeight) { y = reveal }
        if y != scrollView.contentOffset.y { scrollView.contentOffset.y = y }
        canvas.offset = scrollView.contentOffset
        canvas.setNeedsDisplay()
        overlay?.layout()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { session?.followsCursor = false }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        canvas.offset = scrollView.contentOffset
        canvas.setNeedsDisplay()
        overlay?.layout()
        if nativeSelection.isActive { placeNativeSelection() }
    }

    /// Where following the cursor scrolls to, or nil when the cursor row and the footer under it are in view.
    private func revealOffset(current: CGFloat, contentHeight: CGFloat) -> CGFloat? {
        guard let grid = session?.grid, let cursor = grid.cursor else { return nil }
        let lines = canvas.lines, pad = TerminalCanvasView.blockPadding
        let row = lines.count - grid.screen.count + cursor.row
        let footer = lines.lastIndex { !$0.isEmpty }.map { max($0, row) } ?? row
        return CursorReveal.offset(current: current, viewHeight: bounds.height, contentHeight: contentHeight,
                                   cursorTop: CGFloat(row) * canvas.lineHeight + pad, cursorBottom: CGFloat(row + 1) * canvas.lineHeight + pad,
                                   footerBottom: CGFloat(footer + 1) * canvas.lineHeight + pad)
    }
}

struct TerminalScreen: UIViewRepresentable {
    @ObservedObject var session: TerminalSession
    @ObservedObject var keyboard: KeyboardState
    var settings: Customizations
    var holdFit: () -> Bool
    var onSelection: (Bool) -> Void
    var onSwipe: (Swipe, CGFloat) -> Void
    var contacts: ContactMonitor

    func makeUIView(context: Context) -> TerminalContainerView {
        let view = TerminalContainerView()
        view.session = session
        session.view = view
        view.input.keyboard = keyboard
        view.onSwipe = onSwipe
        view.contacts = contacts
        view.holdFit = holdFit
        view.onSelection = onSelection
        view.settings = settings
        return view
    }

    func updateUIView(_ view: TerminalContainerView, context: Context) {
        _ = session.revision
        view.settings = settings
        view.render()
        view.syncKeyboard(wanted: keyboard.wanted)
    }
}
