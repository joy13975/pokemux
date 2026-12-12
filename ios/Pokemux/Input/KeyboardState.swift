import SwiftUI

/// The terminal's typing mode, the dock's modifiers and strip, and whether the system keyboard is on screen. Shared across tabs, so
/// switching tabs keeps typing.
@MainActor
final class KeyboardState: ObservableObject {
    /// Typing mode: the terminal holds the keyboard. Only the keyboard toggle turns it on (input.md INPUT-5).
    @Published var wanted = false
    @Published var modifiers = ModifierState()
    /// The shortcut strip; phones start with it stowed and the choice is not saved (INPUT-51).
    @Published var stripShown = false
    /// The keys panel above the strip and the category it shows (input.md INPUT-58 to INPUT-60).
    enum PanelSection: String, CaseIterable { case keys = "Keys", snippets = "Snippets", customize = "Customize" }
    @Published var panelOpen = false { didSet { if panelOpen { stripShown = true; if !oldValue { panelSection = .keys } } else { panelExpanded = false } } }
    /// The open panel was pulled up by its handle past its resting height (INPUT-56).
    @Published var panelExpanded = false
    @Published var panelSection = PanelSection.keys
    /// The system keyboard is on screen, for the terminal or the Scratchpad.
    @Published private(set) var visible = false
    private(set) var keyboardHeight: CGFloat = 0
    private var observers = [NSObjectProtocol]()
    private weak var covered: (any KeyCoverHost)?
    var keysCovered: Bool { covered != nil }

    init() {
        let center = NotificationCenter.default
        observers = [(UIResponder.keyboardWillShowNotification, true), (UIResponder.keyboardWillHideNotification, false)].map { name, shown in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let height = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect)?.height ?? 0
                MainActor.assumeIsolated { self?.visible = shown; if shown { self?.keyboardHeight = height } }
            }
        }
    }

    /// The keyboard toggle shows as pressed.
    var active: Bool { wanted || visible }

    /// Hiding from the toggle ends typing and releases every modifier, locks included (INPUT-8).
    func hide() {
        wanted = false
        modifiers = ModifierState()
    }

    /// Read mode (scratchpad.md SCRATCH-61a): the keyboard goes away, whichever of the terminal and the Scratchpad holds it, and the
    /// Scratchpad and the shortcut strip fold. The draft stays in the stowed Scratchpad.
    func enterReadMode(scratchpad: Scratchpad) {
        scratchpad.stow(keyboard: self)
        hide()
        panelOpen = false
        stripShown = false
    }

    /// While a pull on the action button runs, the system keyboard's keys give way to `panel`, made as tall as the keyboard, so the pull
    /// arrow can be drawn where the keys were (scratchpad.md SCRATCH-61c). The same view keeps the keyboard, so the layout does not move.
    /// Composing text is committed first, as a tap elsewhere would.
    func coverKeys(with panel: UIView) {
        guard covered == nil, let host = KeyCover.holder() else { return }
        host.unmarkText()
        panel.frame = CGRect(x: 0, y: 0, width: host.window?.bounds.width ?? 0, height: keyboardHeight)
        panel.autoresizingMask = .flexibleWidth
        host.keyCover = panel
        UIView.performWithoutAnimation { host.reloadInputViews() }
        covered = host
    }

    /// Brings the system keyboard back, or, with `resign`, lets the keyboard go without showing the keys again (read mode).
    func uncoverKeys(resign: Bool) {
        guard let host = covered else { return }
        covered = nil
        if resign {
            _ = host.resignFirstResponder()
            host.keyCover = nil
        } else {
            host.keyCover = nil
            UIView.performWithoutAnimation { host.reloadInputViews() }
        }
    }

    /// The dock keyboard toggle (scratchpad.md SCRATCH-38, SCRATCH-39): with the Scratchpad open it acts on its editor.
    func toggle(scratchpad: Scratchpad) {
        if !scratchpad.isOpen {
            if active { hide() } else { wanted = true }
        } else if wanted {
            hide()
        } else {
            scratchpad.editing = !visible
        }
    }
}
