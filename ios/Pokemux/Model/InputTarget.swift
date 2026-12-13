import Foundation

/// What typed text, keys, paste and Scratchpad sends go to: the shown terminal tab, or the Mac's desktop while Remote Desktop is open
/// (input.md INPUT-104, scratchpad.md SCRATCH-52).
@MainActor
protocol InputTarget: AnyObject {
    var connected: Bool { get }
    /// Called with the key after it was delivered; the last-used shortcut follows it (floating.md FLOAT-53).
    var onKeyDelivered: ((String) -> Void)? { get set }
    func send(_ input: TerminalSession.Input)
    func deliver(_ inputs: [TerminalSession.Input]) async -> Bool
    func pinDelivery() -> @MainActor ([TerminalSession.Input]) async -> Bool
    /// The floating Zoom toggle (floating.md FLOAT-51, FLOAT-59).
    func toggleZoom()
}

extension InputTarget {
    func pinDelivery() -> @MainActor ([TerminalSession.Input]) async -> Bool { deliver }
}

extension TerminalSession: InputTarget {
    func toggleZoom() { view?.toggleZoom() }
}

extension DesktopSession {
    var connected: Bool { ready }
}
