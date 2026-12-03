import SwiftUI
import UIKit

/// Hosts the canvas and a scroll view whose only job is to supply scrolling; the canvas repaints from its offset.
final class TerminalContainerView: UIView, UIScrollViewDelegate {
    let canvas = TerminalCanvasView()
    let scrollView = UIScrollView()
    weak var session: TerminalSession?
    private var reportedSize: (Int, Int)?
    private var fitTimer: Timer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        addSubview(canvas)
        scrollView.delegate = self
        scrollView.alwaysBounceVertical = true
        scrollView.backgroundColor = .clear
        scrollView.showsVerticalScrollIndicator = true
        addSubview(scrollView)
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
            let columns = Int(floor(bounds.width / canvas.cellWidth)), rows = Int(floor(bounds.height / canvas.lineHeight))
            session?.setViewport(columns: columns, rows: rows)
        }
    }

    func render() {
        guard let session else { return }
        canvas.grid = session.grid
        let lineCount = canvas.lines.count
        let contentHeight = max(bounds.height, CGFloat(lineCount) * canvas.lineHeight)
        let wasAtBottom = scrollView.contentOffset.y + bounds.height >= scrollView.contentSize.height - 2 * canvas.lineHeight
        let width = max(bounds.width, CGFloat(session.grid.columns) * canvas.cellWidth)
        scrollView.contentSize = CGSize(width: width, height: contentHeight)
        if wasAtBottom || scrollView.contentSize.height <= bounds.height {
            scrollView.contentOffset = CGPoint(x: scrollView.contentOffset.x, y: max(0, contentHeight - bounds.height))
        }
        canvas.offset = scrollView.contentOffset
        canvas.setNeedsDisplay()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        canvas.offset = scrollView.contentOffset
        canvas.setNeedsDisplay()
    }
}

struct TerminalScreen: UIViewRepresentable {
    @ObservedObject var session: TerminalSession

    func makeUIView(context: Context) -> TerminalContainerView {
        let view = TerminalContainerView()
        view.session = session
        return view
    }

    func updateUIView(_ view: TerminalContainerView, context: Context) {
        _ = session.revision
        view.render()
    }
}
