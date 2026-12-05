import UIKit

private final class TextPosition: UITextPosition {
    let offset: Int
    init(_ offset: Int) { self.offset = offset }
}

private final class TextRange: UITextRange {
    let from: Int, to: Int
    init(_ from: Int, _ to: Int) { self.from = from; self.to = to }
    override var start: UITextPosition { TextPosition(from) }
    override var end: UITextPosition { TextPosition(to) }
    override var isEmpty: Bool { from == to }
}

/// An invisible first responder that receives both keyboards. The terminal keeps no editable text of its own: the only text it holds
/// is the marked (composing) text, which is drawn at the cursor and sent once when it is committed.
final class TerminalInputView: UIView, UITextInput {
    weak var session: (any InputTarget)?
    var keyboard: KeyboardState?
    var onMarkedTextChange: ((String) -> Void)?
    var caretRect: () -> CGRect = { .zero }
    /// Copies an open selection; true when it did, so the key is not also sent (input.md INPUT-28).
    var copySelection: () -> Bool = { false }
    var capsLockOn: () -> Bool = { SoftKeyboard.isCapsLockOn }

    var isComposing: Bool { !markedString.isEmpty }
    private(set) var markedString = "" { didSet { if markedString != oldValue { onMarkedTextChange?(markedString) } } }
    private var leavingWindow = false

    // MARK: Traits — a terminal wants raw keys: no suggestions, no autocorrect, no quote or dash substitution.

    var autocorrectionType = UITextAutocorrectionType.no
    var autocapitalizationType = UITextAutocapitalizationType.none
    var spellCheckingType = UITextSpellCheckingType.no
    var smartQuotesType = UITextSmartQuotesType.no
    var smartDashesType = UITextSmartDashesType.no
    var smartInsertDeleteType = UITextSmartInsertDeleteType.no
    var keyboardType = UIKeyboardType.default
    var keyboardAppearance = UIKeyboardAppearance.dark
    var returnKeyType = UIReturnKeyType.default
    var enablesReturnKeyAutomatically = false
    var isSecureTextEntry = false
    var textContentType: UITextContentType! = nil

    override init(frame: CGRect) {
        super.init(frame: frame)
        alpha = 0.01
        inputAssistantItem.leadingBarButtonGroups = []
        inputAssistantItem.trailingBarButtonGroups = []
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var canBecomeFirstResponder: Bool { true }

    override func willMove(toWindow newWindow: UIWindow?) {
        leavingWindow = newWindow == nil
        super.willMove(toWindow: newWindow)
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { keyboard?.wanted = true }
        return became
    }

    /// A resign that is not the view leaving the screen is the user hiding the keyboard.
    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        Diag.log("terminal input resigned=\(resigned) leavingWindow=\(leavingWindow) from \(Thread.callStackSymbols.dropFirst().prefix(8).map { $0.split(separator: " ", omittingEmptySubsequences: true).dropFirst(3).prefix(2).joined(separator: " ") })")
        if resigned, !leavingWindow { keyboard?.wanted = false }
        return resigned
    }

    // MARK: UIKeyInput

    var hasText: Bool { true }

    func insertText(_ text: String) {
        markedString = ""
        send(text)
    }

    func deleteBackward() {
        if markedString.isEmpty { session?.send(.key(InputRouting.key("Backspace", modifiers: keyboard?.modifiers.consume() ?? []))) } else { markedString.removeLast() }
    }

    private func send(_ text: String) {
        let modifiers = keyboard?.modifiers.consume() ?? []
        for input in InputRouting.route(text, modifiers: modifiers, capsLock: text.contains("\n") && capsLockOn()) { session?.send(input) }
    }

    // MARK: Paste (edit menu and Cmd+V); it never opens the keyboard and clears one-shot modifiers (INPUT-32, INPUT-90)

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        action == #selector(paste(_:)) ? UIPasteboard.general.hasStrings || UIPasteboard.general.hasImages : super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        _ = keyboard?.modifiers.consume()
        Clipboard.inputs(from: .general).forEach { session?.send($0) }
    }

    // MARK: Hardware keys the text system does not deliver as text

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled = Set<UIPress>()
        for press in presses {
            guard markedString.isEmpty, let key = press.key,
                  let name = InputRouting.hardwareKey(code: key.keyCode, characters: key.charactersIgnoringModifiers, modifiers: key.modifierFlags)
            else { unhandled.insert(press); continue }
            if name == "Ctrl-C" || name == "Ctrl-X", copySelection() { continue }
            session?.send(.key(InputRouting.key(name, modifiers: keyboard?.modifiers.consume() ?? [])))
        }
        if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
    }

    // MARK: UITextInput — composition only

    private var length: Int { markedString.utf16.count }
    var inputDelegate: UITextInputDelegate?
    lazy var tokenizer: UITextInputTokenizer = UITextInputStringTokenizer(textInput: self)
    var markedTextStyle: [NSAttributedString.Key: Any]?
    var beginningOfDocument: UITextPosition { TextPosition(0) }
    var endOfDocument: UITextPosition { TextPosition(length) }
    var selectedTextRange: UITextRange? {
        get { TextRange(length, length) }
        set {}
    }
    var markedTextRange: UITextRange? { markedString.isEmpty ? nil : TextRange(0, length) }

    func text(in range: UITextRange) -> String? {
        guard let range = range as? TextRange, range.from >= 0, range.to <= length else { return nil }
        return (markedString as NSString).substring(with: NSRange(location: range.from, length: range.to - range.from))
    }

    func replace(_ range: UITextRange, withText text: String) {
        guard let range = range as? TextRange, !markedString.isEmpty, range.to <= length else { return insertText(text) }
        markedString = (markedString as NSString).replacingCharacters(in: NSRange(location: range.from, length: range.to - range.from), with: text)
    }

    func setMarkedText(_ markedText: String?, selectedRange: NSRange) { markedString = markedText ?? "" }

    func unmarkText() {
        let committed = markedString
        markedString = ""
        if !committed.isEmpty { send(committed) }
    }

    func textRange(from fromPosition: UITextPosition, to toPosition: UITextPosition) -> UITextRange? {
        guard let from = fromPosition as? TextPosition, let to = toPosition as? TextPosition else { return nil }
        return TextRange(min(from.offset, to.offset), max(from.offset, to.offset))
    }

    func position(from position: UITextPosition, offset: Int) -> UITextPosition? {
        guard let position = position as? TextPosition, (0...length).contains(position.offset + offset) else { return nil }
        return TextPosition(position.offset + offset)
    }

    func position(from position: UITextPosition, in direction: UITextLayoutDirection, offset: Int) -> UITextPosition? {
        self.position(from: position, offset: direction == .left || direction == .up ? -offset : offset)
    }

    func compare(_ position: UITextPosition, to other: UITextPosition) -> ComparisonResult {
        guard let a = position as? TextPosition, let b = other as? TextPosition else { return .orderedSame }
        return a.offset == b.offset ? .orderedSame : a.offset < b.offset ? .orderedAscending : .orderedDescending
    }

    func offset(from: UITextPosition, to toPosition: UITextPosition) -> Int {
        ((toPosition as? TextPosition)?.offset ?? 0) - ((from as? TextPosition)?.offset ?? 0)
    }

    func position(within range: UITextRange, farthestIn direction: UITextLayoutDirection) -> UITextPosition? {
        direction == .left || direction == .up ? range.start : range.end
    }

    func characterRange(byExtending position: UITextPosition, in direction: UITextLayoutDirection) -> UITextRange? { nil }
    func baseWritingDirection(for position: UITextPosition, in direction: UITextStorageDirection) -> NSWritingDirection { .natural }
    func setBaseWritingDirection(_ writingDirection: NSWritingDirection, for range: UITextRange) {}
    func firstRect(for range: UITextRange) -> CGRect { caretRect() }
    func caretRect(for position: UITextPosition) -> CGRect { caretRect() }
    func selectionRects(for range: UITextRange) -> [UITextSelectionRect] { [] }
    func closestPosition(to point: CGPoint) -> UITextPosition? { endOfDocument }
    func closestPosition(to point: CGPoint, within range: UITextRange) -> UITextPosition? { range.end }
    func characterRange(at point: CGPoint) -> UITextRange? { nil }
}
