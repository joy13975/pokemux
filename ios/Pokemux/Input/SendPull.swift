import CoreGraphics

/// The drags on the action button that act on release: down enters read mode, left sends and then enters it. Each shows a chip that
/// tells how far it has to go.
enum SendPull {
    enum Action { case readMode, sendAndRead }

    /// What the chip shows while a pull is in progress: how far along it is, and whether releasing now acts.
    struct State: Equatable { var progress: CGFloat; var armed: Bool; var action: Action }

    /// A drag of 6 pt or more that is more down than sideways; any other drag opens the options.
    static func isDownward(_ translation: CGSize) -> Bool { translation.height >= 6 && translation.height >= abs(translation.width) }

    /// A drag of 6 pt or more to the left that is at least twice as far across as up or down; a steeper one reaches the options.
    static func isLeftward(_ translation: CGSize) -> Bool { -translation.width >= 6 && -translation.width >= 2 * abs(translation.height) }

    /// How far a drag to the left goes before releasing sends (scratchpad.md SCRATCH-61b).
    static func sendDistance(shorterSide: CGFloat) -> CGFloat { DockMetrics.sendSwipeShare * shorterSide }

    static func progress(_ distance: CGFloat, commit: CGFloat = DockMetrics.commitDistance) -> CGFloat { min(1, max(0, distance / commit)) }

    static func isArmed(_ distance: CGFloat, commit: CGFloat = DockMetrics.commitDistance) -> Bool { distance >= commit }

    static func state(_ distance: CGFloat, commit: CGFloat = DockMetrics.commitDistance, action: Action = .readMode) -> State {
        State(progress: progress(distance, commit: commit), armed: isArmed(distance, commit: commit), action: action)
    }
}
