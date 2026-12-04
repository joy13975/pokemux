import SwiftUI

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

/// The local editor docked under the shortcut strip: stowed, compact or maximized, with history kept on the device.
@MainActor
final class Scratchpad: ObservableObject {
    enum Size { case stowed, compact, maximized }

    static let defaultsKey = "pokemux-scratchpad-history"
    @Published var size = Size.stowed { didSet { notifyOpenChange(from: oldValue) } }
    /// Opening turns the active terminal's cursor following on and closing turns it off (terminal.md TERM-82).
    var onOpenChange: (Bool) -> Void = { _ in }
    @Published var text: String { didSet { if text != oldValue { scheduleSave() } } }
    @Published private(set) var sending = false
    /// The editor holds the keyboard.
    @Published var editing = false
    @Published private(set) var history: ScratchpadHistory
    private var saveTask: Task<Void, Never>?

    init() {
        var saved = ScratchpadHistory()
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey) {
            do { saved = try JSONDecoder().decode(ScratchpadHistory.self, from: data) }
            catch { fatalError("Saved Scratchpad history is unreadable: \(error)") }
        }
        history = saved
        text = saved.entries[saved.index]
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

    func canSend(to session: (any InputTarget)?) -> Bool { !sending && !text.isEmpty && session?.connected == true }

    func save() {
        saveTask?.cancel()
        history.save(text)
        do { UserDefaults.standard.set(try JSONEncoder().encode(history), forKey: Self.defaultsKey) }
        catch { fatalError("Could not save the Scratchpad: \(error)") }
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

    /// Pastes the draft into `session`, then presses Enter if asked; history moves on only once delivery succeeded.
    func send(to session: (any InputTarget)?, pressEnter: Bool, keyboard: KeyboardState) async {
        guard canSend(to: session), let session else { return }
        save()
        _ = keyboard.modifiers.consume()
        let sent = text, from = history.index
        sending = true
        let delivered = await session.deliver(pressEnter ? [.paste(sent), .key("Enter")] : [.paste(sent)])
        sending = false
        guard delivered else { return }
        let draft = text == sent ? "" : text
        history.recordSend(sent, from: from, draft: draft)
        text = draft
        save()
    }
}
