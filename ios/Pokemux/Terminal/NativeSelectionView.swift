import UIKit

/// The system's own text selection over the terminal: a transparent, read-only text view that holds the painted rows in the same font and line
/// height, so the system handles, magnifier and Copy callout act on the text the canvas draws (terminal.md TERM-99 to TERM-104). It only
/// takes touches while a selection exists.
final class NativeSelectionView: UITextView, UITextViewDelegate {
    /// Told when a selection appears or goes away; painting stops while it exists (TERM-101).
    var onSelection: (Bool) -> Void = { _ in }
    private var hasSelection = false
    private lazy var menu = UIEditMenuInteraction(delegate: nil)

    init() {
        // TextKit 1: it honors the fixed line height that keeps these lines on the canvas's rows.
        let storage = NSTextStorage(), layout = NSLayoutManager(), container = NSTextContainer()
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        super.init(frame: .zero, textContainer: container)
        delegate = self
        isEditable = false
        isSelectable = true
        isScrollEnabled = false
        backgroundColor = .clear
        textColor = .clear
        tintColor = UIColor(Theme.blue)
        contentInsetAdjustmentBehavior = .never
        textContainerInset = UIEdgeInsets(top: TerminalCanvasView.blockPadding, left: 0, bottom: TerminalCanvasView.blockPadding, right: 0)
        textContainer.lineFragmentPadding = 0
        textContainer.widthTracksTextView = false
        textContainer.size = CGSize(width: 100_000, height: CGFloat.greatestFiniteMagnitude)
        textContainer.lineBreakMode = .byClipping
        isUserInteractionEnabled = false
        isHidden = true
        accessibilityElementsHidden = true
        addInteraction(menu)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Fills the view with the painted rows at the canvas's font and line height, with the glyphs centered in each line as the canvas centers them.
    func load(rows: [String], fontSize: CGFloat, lineHeight: CGFloat) {
        let font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        style.lineBreakMode = .byClipping
        let baseline = (lineHeight - font.lineHeight) / 2
        attributedText = NSAttributedString(string: rows.joined(separator: "\n"), attributes: [
            .font: font, .foregroundColor: UIColor.clear, .paragraphStyle: style, .baselineOffset: baseline,
        ])
    }

    /// Starts a selection on the word under a point of this view and shows the system handles and callout.
    func begin(at point: CGPoint) {
        isHidden = false
        isUserInteractionEnabled = true
        layoutIfNeeded()
        _ = becomeFirstResponder()
        // The nearest caret position can sit on either edge of a word, so the word is looked up on both sides of it.
        guard let position = closestPosition(to: point),
              let word = [UITextStorageDirection.forward, .backward].lazy.compactMap({ self.tokenizer.rangeEnclosingPosition(position, with: .word, inDirection: UITextDirection(rawValue: $0.rawValue)) }).first
        else { return }
        selectedTextRange = word
        textViewDidChangeSelection(self)
    }

    /// The system's Copy callout over the selection, shown once the hold ends, as the browser does after a long press.
    func showCallout() {
        guard let range = selectedTextRange, !range.isEmpty else { return }
        let rect = firstRect(for: range)  // in this view's coordinates, which the menu interaction also uses
        DispatchQueue.main.async { [weak self] in
            guard let self, isActive else { return }
            menu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: CGPoint(x: rect.midX, y: rect.minY)))
        }
    }

    /// Clears the selection and stops taking touches.
    func end() {
        selectedTextRange = nil
        resignFirstResponder()
        isUserInteractionEnabled = false
        isHidden = true
        report(false)
    }

    var isActive: Bool { !isHidden }

    private func report(_ present: Bool) {
        guard present != hasSelection else { return }
        hasSelection = present
        onSelection(present)
    }

    func textViewDidChangeSelection(_ textView: UITextView) { report(selectedRange.length > 0) }
}
