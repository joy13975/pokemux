import SwiftUI
import UIKit

/// Hosts the canvas and a scroll view whose only job is to supply scrolling; the canvas repaints from its offset.
final class TerminalContainerView: UIView, UIScrollViewDelegate {
    let canvas = TerminalCanvasView()
    let scrollView = UIScrollView()
    let input = TerminalInputView()
    weak var session: TerminalSession? { didSet { input.session = session } }
    private var reportedSize: (Int, Int)?
    private var fitTimer: Timer?
    /// Stays true until the user scrolls away from the bottom, so a resize (keyboard) keeps the newest lines in view.
    private var followsBottom = true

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
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    /// A tap on the terminal is the only thing that brings the keyboard up by itself.
    @objc private func tapped() { _ = input.becomeFirstResponder() }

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
            let columns = Int(floor((bounds.width - 2 * TerminalCanvasView.inset) / canvas.cellWidth)), rows = Int(floor(bounds.height / canvas.lineHeight))
            session?.setViewport(columns: columns, rows: rows)
        }
    }

    func render() {
        guard let session else { return }
        canvas.grid = session.grid
        let lineCount = canvas.lines.count
        let contentHeight = max(bounds.height, CGFloat(lineCount) * canvas.lineHeight)
        let width = max(bounds.width, CGFloat(session.grid.columns) * canvas.cellWidth + 2 * TerminalCanvasView.inset)
        scrollView.contentSize = CGSize(width: width, height: contentHeight)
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

    func makeUIView(context: Context) -> TerminalContainerView {
        let view = TerminalContainerView()
        view.session = session
        view.input.keyboard = keyboard
        return view
    }

    func updateUIView(_ view: TerminalContainerView, context: Context) {
        _ = session.revision
        view.render()
        view.syncKeyboard(wanted: keyboard.wanted)
    }
}
