import CoreGraphics

/// The drags on the action button that act on release: down enters read mode, left sends and then enters it, up opens the Scratchpad.
/// Each shows the pull arrow, which tells how far it has to go.
enum SendPull {
    enum Action {
        case readMode, sendAndRead, openScratchpad

        var zone: Zone { switch self { case .readMode: .down; case .sendAndRead: .left; case .openScratchpad: .up } }
    }

    /// The way a drag on Send lies, which chooses its pull (scratchpad.md SCRATCH-61c).
    enum Zone { case up, left, down }

    /// What the arrow shows while a pull is in progress: how far along it is, and whether releasing now acts.
    struct State: Equatable { var progress: CGFloat; var armed: Bool; var action: Action }

    /// A drag of 6 pt or more within 45° of straight down, left or up; a tie between vertical and sideways goes to vertical.
    static func zone(_ translation: CGSize) -> Zone? {
        guard hypot(translation.width, translation.height) >= 6 else { return nil }
        if abs(translation.height) >= abs(translation.width) { return translation.height > 0 ? .down : .up }
        return translation.width < 0 ? .left : nil
    }

    /// How far a drag to the left goes before releasing sends (scratchpad.md SCRATCH-61b).
    static func sendDistance(shorterSide: CGFloat) -> CGFloat { DockMetrics.sendSwipeShare * shorterSide }

    static func progress(_ distance: CGFloat, commit: CGFloat = DockMetrics.commitDistance) -> CGFloat { min(1, max(0, distance / commit)) }

    static func isArmed(_ distance: CGFloat, commit: CGFloat = DockMetrics.commitDistance) -> Bool { distance >= commit }

    static func state(_ distance: CGFloat, commit: CGFloat = DockMetrics.commitDistance, action: Action = .readMode) -> State {
        State(progress: progress(distance, commit: commit), armed: isArmed(distance, commit: commit), action: action)
    }
}
