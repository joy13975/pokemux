import SwiftUI
import UniformTypeIdentifiers

/// Saved Scratchpad entries, the current draft included, as the web client keeps them (`{"entries":[...],"index":n}`).
struct ScratchpadHistory: Codable, Equatable {
    static let capacity = 10
    private(set) var entries = [""]
    private(set) var index = 0

    init() {}
    init(entries: [String], index: Int) { self.entries = entries; self.index = index }

    func canBrowse(by step: Int) -> Bool { entries.indices.contains(index + step) }

    /// Keeps the editor text in the entry it leaves and returns the text of the entry it moves to.
    mutating func browse(by step: Int, saving text: String) -> String {
        entries[index] = text
        index = min(max(0, index + step), entries.count - 1)
        return entries[index]
    }

    mutating func save(_ text: String) { entries[index] = text }

    /// The sent text replaces the last entry, or follows the list when an older entry was sent; the new draft comes last.
    mutating func recordSend(_ sent: String, from sentIndex: Int, draft: String) {
        if sentIndex == entries.count - 1 { entries[sentIndex] = sent } else { entries.append(sent) }
        entries.append(draft)
        entries.removeFirst(max(0, entries.count - Self.capacity))
        index = entries.count - 1
    }
}

/// An image waiting in the Scratchpad to be sent with the draft; the thumbnail is made once, when it is added.
struct ScratchpadAttachment: Identifiable, Equatable {
    let id = UUID()
    let data: Data
    let type: String
    let thumbnail: UIImage

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

/// What one tab's Scratchpad holds: its draft and history (saved on the device) and the images waiting to be sent (in memory only).
struct ScratchpadDraft {
    var history = ScratchpadHistory()
    var text = ""
    var attachments = [ScratchpadAttachment]()

    /// What a delivered send leaves behind: the sent images gone, and a sent draft moved into the history.
    mutating func finishSend(_ sent: String, from sentIndex: Int, attachments sentAttachments: [ScratchpadAttachment]) {
        attachments.removeAll { sentAttachments.contains($0) }
        guard !sent.isEmpty else { return }
        let draft = text == sent ? "" : text
        history.recordSend(sent, from: sentIndex, draft: draft)
        text = draft
    }
}

/// The local editor docked under the shortcut strip: stowed, compact or maximized. Each tab has its own draft, history and attachments.
@MainActor
final class Scratchpad: ObservableObject {
    enum Size { case stowed, compact, maximized }

    static let defaultsKey = "pokemux-scratchpad-tabs"
    @Published var size = Size.stowed { didSet { notifyOpenChange(from: oldValue) } }
    /// Opening turns the active terminal's cursor following on and closing turns it off (terminal.md TERM-82).
    var onOpenChange: (Bool) -> Void = { _ in }
    @Published var text: String { didSet { if text != oldValue { scheduleSave() } } }
    @Published private(set) var sending = false
    /// The editor holds the keyboard.
    @Published var editing = false
    /// The compact and maximized heights the view works out, kept here for a push from the shortcut strip.
    var stops: (compact: CGFloat, maximized: CGFloat) = (0, 0)
    /// The editor's height while the shortcut strip's pull is pushing it down; nil when nothing is.
    @Published private(set) var pushedHeight: CGFloat?
    /// The Send options are open; the floating controls step aside so none of them draws over the options.
    @Published var menuOpen = false
    /// A pull from Send shows its arrow, which can reach under the floating controls; they step aside likewise.
    @Published var sendPulling = false
    @Published private(set) var history: ScratchpadHistory
    /// Images held until Send, in the order they are delivered. They live in memory only.
    @Published private(set) var attachments = [ScratchpadAttachment]()
    private var saveTask: Task<Void, Never>?
    /// The tab on screen; its draft is in `text`, `history` and `attachments`, every other tab's is in `others`.
    private var tab = ""
    private var others = [String: ScratchpadDraft]()

    private var saved: SavedData<[String: ScratchpadHistory]>
    /// Where a failed save is reported; the drafts stay in memory.
    var onProblem: ((String) -> Void)? {
        get { saved.onProblem }
        set { saved.onProblem = newValue }
    }
    /// Set when the saved drafts could not be read and were set aside.
    let startupProblem: String?

    init(defaults: UserDefaults) {
        let store = SavedData<[String: ScratchpadHistory]>(key: Self.defaultsKey, name: "Scratchpad drafts", defaults: defaults)
        let loaded = store.load()
        saved = store
        startupProblem = loaded.problem
        others = (loaded.value ?? [:]).mapValues { ScratchpadDraft(history: $0, text: $0.entries[$0.index]) }
        history = ScratchpadHistory()
        text = ""
        current = others[tab] ?? ScratchpadDraft()
    }

    private var current: ScratchpadDraft {
        get { ScratchpadDraft(history: history, text: text, attachments: attachments) }
        set { history = newValue.history; text = newValue.text; attachments = newValue.attachments }
    }

    /// Puts the draft of another tab in the editor; the one on screen is kept for when its tab comes back.
    func show(tab new: String) {
        guard new != tab else { return }
        save()
        carets[tab] = caret
        caret = carets[new]
        tab = new
        current = others[new] ?? ScratchpadDraft()
    }

    var caret: NSRange?
    private var carets = [String: NSRange]()

    func appendDraft(_ passage: String, quoting: Bool) {
        let addition = quoting ? passage.components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n") + "\n\n" : passage
        if !text.isEmpty && !text.hasSuffix("\n\n") { text += text.hasSuffix("\n") ? "\n" : "\n\n" }
        text += addition
        caret = NSRange(location: text.utf16.count, length: 0)
        save()
        size = .compact
    }

    var isOpen: Bool { size != .stowed }

    private func notifyOpenChange(from old: Size) { if (old == .stowed) != (size == .stowed) { onOpenChange(isOpen) } }

    /// Stowing saves the draft; an editor typing on the keyboard hands it straight to the terminal (SCRATCH-15).
    func stow(keyboard: KeyboardState) {
        save()
        if editing, keyboard.visible { keyboard.wanted = true }
        editing = false
        size = .stowed
    }

    /// A tap on the stowed Scratchpad opens it to write in: the keyboard comes up for the editor, taken over from the terminal if the
    /// terminal had it (SCRATCH-19a).
    func compose(keyboard: KeyboardState) {
        size = .compact
        keyboard.wanted = false
        editing = true
    }

    /// One step up or down, as a pull or an arrow key moves it (SCRATCH-13, SCRATCH-16).
    func step(up: Bool, keyboard: KeyboardState) {
        switch (size, up) {
        case (.stowed, true): size = .compact
        case (.compact, true): size = .maximized
        case (.maximized, false): size = .compact
        case (.compact, false): stow(keyboard: keyboard)
        default: break
        }
    }

    /// A release of a pull that moved the finger `up` points (negative is down) with the editor `height` tall. One step in the pull's
    /// direction from an open size; from stowed, the step nearest the height the finger reached (SCRATCH-13).
    func release(up: CGFloat, height: CGFloat, compact: CGFloat, maximized: CGFloat, keyboard: KeyboardState) {
        guard abs(up) >= DockMetrics.commitDistance else { return }
        if size == .stowed, up > 0 { size = height > (compact + maximized) / 2 ? .maximized : .compact }
        else { step(up: up > 0, keyboard: keyboard) }
    }

    private var restHeight: CGFloat { switch size { case .stowed: 0; case .compact: stops.compact; case .maximized: stops.maximized } }

    /// The strip's pull went `extra` points past its minimum: the editor follows the finger down (shortcut strip, INPUT-54a).
    func push(by extra: CGFloat) {
        pushedHeight = isOpen ? max(0, restHeight - extra) : nil
    }

    /// The release: 40 points or more lands on the step nearest the height reached, down to closed; less springs back.
    func finishPush(by extra: CGFloat, keyboard: KeyboardState) {
        defer { pushedHeight = nil }
        guard isOpen, extra >= DockMetrics.commitDistance else { return }
        let height = max(0, restHeight - extra)
        let steps: [(Size, CGFloat)] = [(.stowed, 0), (.compact, stops.compact), (.maximized, stops.maximized)]
        let nearest = steps.min { abs($0.1 - height) < abs($1.1 - height) }!.0
        if nearest == .stowed { stow(keyboard: keyboard) } else { size = nearest }
    }

    func canSend(to session: (any InputTarget)?) -> Bool { !sending && (!text.isEmpty || !attachments.isEmpty) && session?.connected == true }

    /// The shorter side of a thumbnail in pixels: the tile shows the middle of the image 56 pt wide, and 224 is 4 pixels per point.
    static let thumbnailShortSide: CGFloat = 224
    /// What the server takes for an image upload (input.md INPUT-94); anything else iOS can read, such as a HEIC photo, goes as PNG.
    private static let uploadTypes: Set<String> = ["image/png", "image/jpeg", "image/gif", "image/webp"]

    /// Adds an image to the end of the strip; false when the bytes are not an image iOS can read. The type sent is the one the bytes
    /// have, because the server refuses an image whose label differs from them and a label from the clipboard or a file name can.
    func attach(_ data: Data) -> Bool {
        guard let image = UIImage(data: data) else { return false }
        let shrink = min(1, Self.thumbnailShortSide / min(image.size.width, image.size.height))
        guard let thumbnail = image.preparingThumbnail(of: CGSize(width: (image.size.width * shrink).rounded(), height: (image.size.height * shrink).rounded())) else { return false }
        var data = data
        var type = CGImageSourceCreateWithData(data as CFData, nil).flatMap(CGImageSourceGetType).flatMap { UTType($0 as String)?.preferredMIMEType }
        if type.map(Self.uploadTypes.contains) != true {
            guard let png = image.pngData() else { return false }
            data = png; type = "image/png"
        }
        attachments.append(ScratchpadAttachment(data: data, type: type!, thumbnail: thumbnail))
        return true
    }

    func remove(_ id: UUID) { attachments.removeAll { $0.id == id } }

    /// Puts an attachment before another, or at the end when `before` is nil.
    func move(_ id: UUID, before target: UUID?) {
        guard id != target, let from = attachments.firstIndex(where: { $0.id == id }) else { return }
        let item = attachments.remove(at: from)
        attachments.insert(item, at: target.flatMap { target in attachments.firstIndex { $0.id == target } } ?? attachments.count)
    }

    /// Keeps the tab on screen with the others and writes every draft with something in it to the device.
    func save() {
        saveTask?.cancel()
        history.save(text)
        others[tab] = current
        let histories = others.mapValues(\.history).filter { $0.value != ScratchpadHistory() }
        saved.save(histories)
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    func browse(by step: Int) {
        guard !sending, history.canBrowse(by: step) else { return }
        let next = history.browse(by: step, saving: text)
        text = next
        save()
    }

    /// Keeps the draft as the previous history entry, as a send would, without sending it, and empties the editor. Attachments stay.
    func stash() {
        guard !sending, !text.isEmpty else { return }
        save()
        current.finishSend(text, from: history.index, attachments: [])
        save()
    }

    /// Retire each confirmed part on its original tab so retrying never repeats a confirmed paste.
    @discardableResult
    func send(to session: (any InputTarget)?, pressEnter: Bool, keyboard: KeyboardState) async -> Bool {
        guard canSend(to: session), let session else { return false }
        let deliver = session.pinDelivery()
        save()
        _ = keyboard.modifiers.consume()
        let sent = text, from = history.index, sentAttachments = attachments, sentTab = tab
        sending = true
        defer { sending = false }
        var accepted = [ScratchpadAttachment]()
        for image in sentAttachments {
            if await deliver([.image(image.data, type: image.type)]) { accepted.append(image) }
        }
        let imagesDone = accepted.count == sentAttachments.count
        var pasted = false
        if imagesDone && !sent.isEmpty { pasted = await deliver([.paste(sent)]) }
        if pasted || !accepted.isEmpty {
            let words = pasted ? sent : ""
            if sentTab == tab { current.finishSend(words, from: from, attachments: accepted) }
            else { others[sentTab]?.finishSend(words, from: from, attachments: accepted) }
            save()
        }
        guard imagesDone else {
            if !accepted.isEmpty { onProblem?("\(accepted.count) of \(sentAttachments.count) images confirmed. Check the terminal before retrying.") }
            return false
        }
        guard sent.isEmpty || pasted else {
            onProblem?(accepted.isEmpty ? "Paste unconfirmed. Check the terminal before retrying." : "Images sent. Paste unconfirmed. Check the terminal.")
            return false
        }
        if pressEnter, !(await deliver([.key("Enter")])) {
            onProblem?("Content pasted. Enter unconfirmed. Check the terminal.")
            return false
        }
        return true
    }
}
