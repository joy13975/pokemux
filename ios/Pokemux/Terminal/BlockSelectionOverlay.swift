import SwiftUI
import UIKit

/// The rectangular selection drawn over the terminal: a box, two corner handles and a Copy button (terminal.md TERM-111 to TERM-116).
/// Touches pass through everywhere except the handles and Copy, so a press anywhere else reaches the terminal, which closes the selection.
final class BlockSelectionOverlay: UIView {
    struct Geometry { var cellWidth, lineHeight, padding: CGFloat; var offset: CGPoint }

    private(set) var start: TerminalHit.Cell
    private(set) var end: TerminalHit.Cell
    private let box = UIView()
    private let startHandle = UIView(), endHandle = UIView()
    private let copyButton = UIButton(type: .custom)
    private let pointer = UIView()
    /// The grid copy taken when the selection began, so live output cannot move the selected text (TERM-109).
    let lines: [[Span]]
    var geometry: () -> Geometry
    var onCopy: (String) -> Void = { _ in }
    var onDragging: (Bool) -> Void = { _ in }
    private var dragging = false { didSet { if dragging != oldValue { onDragging(dragging); layout() } } }
    private var movesStart = false

    init(lines: [[Span]], start: TerminalHit.Cell, geometry: @escaping () -> Geometry) {
        self.lines = lines; self.start = start; self.end = start; self.geometry = geometry
        super.init(frame: .zero)
        isOpaque = false
        accessibilityLabel = "Rectangular text selection"
        box.layer.borderWidth = 1
        box.layer.borderColor = UIColor(Theme.blue).cgColor
        box.backgroundColor = UIColor(Color(hex: 0x80aaff)).withAlphaComponent(0x55 / 255)
        box.isUserInteractionEnabled = false
        addSubview(box)
        for (handle, name) in [(startHandle, "Selection start"), (endHandle, "Selection end")] {
            handle.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
            handle.accessibilityLabel = name
            let dot = UIView(frame: CGRect(x: 14, y: 14, width: 16, height: 16))
            dot.backgroundColor = UIColor(Theme.blue)
            dot.layer.cornerRadius = 8
            dot.layer.borderWidth = 2
            dot.layer.borderColor = UIColor(Theme.paper).cgColor
            dot.isUserInteractionEnabled = false
            let ring = UIView(frame: dot.frame.insetBy(dx: -1, dy: -1))
            ring.layer.cornerRadius = 9
            ring.layer.borderWidth = 1
            ring.layer.borderColor = UIColor(Theme.blue).cgColor
            ring.isUserInteractionEnabled = false
            handle.addSubview(ring); handle.addSubview(dot)
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan))
            handle.addGestureRecognizer(pan)
            handle.isAccessibilityElement = true
            addSubview(handle)
        }
        copyButton.setTitle("Copy", for: .normal)
        copyButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        copyButton.setTitleColor(UIColor(Theme.blue), for: .normal)
        copyButton.setTitleColor(UIColor(Theme.blue).withAlphaComponent(0.45), for: .disabled)
        copyButton.backgroundColor = UIColor(Theme.raised)
        copyButton.layer.cornerRadius = 11
        copyButton.layer.borderWidth = 1
        copyButton.layer.borderColor = UIColor(Theme.line).cgColor
        copyButton.layer.shadowColor = UIColor.black.cgColor
        copyButton.layer.shadowOpacity = 0.53
        copyButton.layer.shadowRadius = 6
        copyButton.layer.shadowOffset = CGSize(width: 0, height: 3)
        copyButton.addTarget(self, action: #selector(copyTapped), for: .touchUpInside)
        pointer.backgroundColor = UIColor(Theme.raised)
        pointer.layer.borderColor = UIColor(Theme.line).cgColor
        pointer.isUserInteractionEnabled = false
        copyButton.addSubview(pointer)
        addSubview(copyButton)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self || hit === box ? nil : hit
    }

    var text: String { BlockSelection.text(lines: lines, from: start, to: end) }

    /// Moves the dragged corner (the end while drawing) to a cell and redraws.
    func move(end cell: TerminalHit.Cell) { end = cell; layout() }

    func finishDrawing() { dragging = false }
    func beginDrawing() { dragging = true }

    private func rect(_ g: Geometry) -> CGRect {
        let left = min(start.column, end.column), top = min(start.line, end.line)
        return CGRect(x: CGFloat(left) * g.cellWidth - g.offset.x, y: CGFloat(top) * g.lineHeight + g.padding - g.offset.y,
                      width: CGFloat(abs(end.column - start.column) + 1) * g.cellWidth, height: CGFloat(abs(end.line - start.line) + 1) * g.lineHeight)
    }

    /// Redraws the box, handles and Copy for the current geometry, following the terminal as it scrolls (TERM-114).
    func layout() {
        let g = geometry(), box = rect(g)
        self.box.frame = box
        func place(_ handle: UIView, _ cell: TerminalHit.Cell, isStart: Bool) {
            let column = cell.column + (isStart ? (start.column > end.column ? 1 : 0) : (end.column >= start.column ? 1 : 0))
            let line = cell.line + (isStart ? (start.line > end.line ? 1 : 0) : (end.line >= start.line ? 1 : 0))
            handle.center = CGPoint(x: CGFloat(column) * g.cellWidth - g.offset.x, y: CGFloat(line) * g.lineHeight + g.padding - g.offset.y)
        }
        place(startHandle, start, isStart: true)
        place(endHandle, end, isStart: false)

        let visible = box.intersection(bounds)
        copyButton.isHidden = dragging || visible.isNull || visible.width <= 0 || visible.height <= 0
        guard !copyButton.isHidden else { return }
        copyButton.isEnabled = !text.isEmpty
        let size = CGSize(width: max(68, copyButton.intrinsicContentSize.width + 28), height: 44), gap: CGFloat = 8
        let anchor = visible.midX, above = visible.minY - size.height - gap, below = visible.maxY + gap
        let maxTop = max(0, bounds.height - size.height)
        let placeAbove = above >= 0 || (below > maxTop && visible.minY >= bounds.height - visible.maxY)
        let left = max(0, min(bounds.width - size.width, anchor - size.width / 2))
        let top = max(0, min(maxTop, placeAbove ? above : below))
        copyButton.frame = CGRect(origin: CGPoint(x: left, y: top), size: size)
        pointer.bounds = CGRect(x: 0, y: 0, width: 9, height: 9)
        let pointerX = min(max(12, anchor - left), size.width - 12)
        pointer.center = CGPoint(x: pointerX, y: placeAbove ? size.height : 0)
        pointer.transform = CGAffineTransform(rotationAngle: .pi / 4)
        pointer.layer.borderWidth = 0
        pointer.layer.sublayers?.forEach { $0.removeFromSuperlayer() }
        let edge = CALayer()
        edge.backgroundColor = UIColor(Theme.line).cgColor
        pointer.layer.addSublayer(edge)
        edge.frame = placeAbove ? CGRect(x: 0, y: 8, width: 9, height: 1) : CGRect(x: 0, y: 0, width: 9, height: 1)
    }

    @objc private func handlePan(_ pan: UIPanGestureRecognizer) {
        guard let handle = pan.view else { return }
        switch pan.state {
        case .began:
            movesStart = handle === startHandle
            dragging = true
        case .changed:
            let point = pan.location(in: self)
            if let cell = cellProvider?(point) { if movesStart { start = cell } else { end = cell }; layout() }
        case .ended, .cancelled, .failed:
            dragging = false
        default: break
        }
    }

    /// Maps a point in this view to the cell under it, with the edge easing applied (set by the terminal).
    var cellProvider: ((CGPoint) -> TerminalHit.Cell?)?

    @objc private func copyTapped() { onCopy(text) }
}
