import CoreGraphics

/// The drags on the action button that act on release: down enters read mode, left sends and then enters it (or only enters it when
/// there is nothing to send), up opens the Scratchpad. Each shows the pull arrow, which tells how far it has to go.
enum SendPull {
    enum Action { case readMode, sendAndRead, openScratchpad }

    /// The way a drag on Send lies, which chooses its pull (scratchpad.md SCRATCH-61c).
    enum Zone {
        case up, left, down

        /// The direction of straight up, left or down on screen, as an angle from the positive x axis with y pointing down.
        var axis: CGFloat { switch self { case .up: -.pi / 2; case .left: .pi; case .down: .pi / 2 } }

        /// How far a drag has gone the zone's way.
        func distance(_ translation: CGSize) -> CGFloat {
            switch self { case .down: translation.height; case .left: -translation.width; case .up: -translation.height }
        }
    }

    /// How far from a zone's axis a drag can lie and still be in it.
    static let coneHalfAngle: CGFloat = .pi / 4

    /// What the arrow shows while a pull is in progress: how far along it is, whether releasing now acts, and where the drag points.
    struct State: Equatable { var progress: CGFloat; var armed: Bool; var action: Action; var zone: Zone; var translation: CGSize }

    /// A drag of 6 pt or more within 45° of straight down, left or up; a tie between vertical and sideways goes to vertical.
    static func zone(_ translation: CGSize) -> Zone? {
        guard hypot(translation.width, translation.height) >= 6 else { return nil }
        if abs(translation.height) >= abs(translation.width) { return translation.height > 0 ? .down : .up }
        return translation.width < 0 ? .left : nil
    }

    /// How far a drag to the left goes before releasing acts (scratchpad.md SCRATCH-61b).
    static func sendDistance(shorterSide: CGFloat) -> CGFloat { DockMetrics.sendSwipeShare * shorterSide }

    private static func commit(_ zone: Zone, shorterSide: CGFloat) -> CGFloat {
        zone == .left ? sendDistance(shorterSide: shorterSide) : DockMetrics.commitDistance
    }

    static func progress(_ distance: CGFloat, commit: CGFloat) -> CGFloat { min(1, max(0, distance / commit)) }

    static func isArmed(_ translation: CGSize, zone: Zone, shorterSide: CGFloat) -> Bool {
        zone.distance(translation) >= commit(zone, shorterSide: shorterSide)
    }

    static func state(_ translation: CGSize, zone: Zone, action: Action, shorterSide: CGFloat) -> State {
        State(progress: progress(zone.distance(translation), commit: commit(zone, shorterSide: shorterSide)),
              armed: isArmed(translation, zone: zone, shorterSide: shorterSide), action: action, zone: zone, translation: translation)
    }
}
