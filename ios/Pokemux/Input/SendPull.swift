import CoreGraphics

/// The drags on the action button that act on release: down enters read mode; up sends and keeps the Scratchpad open, or opens a stowed
/// one; left sends and enters read mode, or presses Enter while the Scratchpad is stowed. Each shows the pull arrow, which tells how far
/// it has to go.
enum SendPull {
    enum Action { case readMode, send, sendAndRead, openScratchpad, enter }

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

    /// What the arrow shows while a pull is in progress: how far along it is, whether releasing now acts, and which way it points.
    struct State: Equatable { var progress: CGFloat; var armed: Bool; var action: Action; var zone: Zone }

    /// A drag of 6 pt or more within 45° of straight down, left or up; a tie between vertical and sideways goes to vertical.
    static func zone(_ translation: CGSize) -> Zone? {
        guard hypot(translation.width, translation.height) >= 6 else { return nil }
        if abs(translation.height) >= abs(translation.width) { return translation.height > 0 ? .down : .up }
        return translation.width < 0 ? .left : nil
    }

    /// What a press on Send shows at a moment: the options or one pull, never both (SCRATCH-61c).
    enum Mode: Equatable { case none, menu, pull(Zone, Action) }

    /// Decided afresh at every move, so the pull follows the finger across a zone's border. A hold opens the options while the Scratchpad
    /// is open; open, they give way only to a pull down, or to a pull left that runs below the line from where the press began (`start`) to
    /// the options' lower left corner: every straight way to an option runs above it, so a finger on its way to one keeps them. Without the
    /// options, a drag with no pull its way does nothing.
    static func mode(_ translation: CGSize, from start: CGPoint, options: CGRect?, held: Bool, menuAvailable: Bool, action: (Zone) -> Action?) -> Mode {
        let zone = zone(translation), chosen = zone.flatMap(action)
        if held && menuAvailable {
            if let zone, let chosen, zone == .down || (zone == .left && below(translation, cornerOf: options, from: start)) { return .pull(zone, chosen) }
            return .menu
        }
        if let zone, let chosen { return .pull(zone, chosen) }
        return .none
    }

    /// Whether a drag runs below the line from `start` to the options' lower left corner; with no options laid out yet, any drag does.
    private static func below(_ drag: CGSize, cornerOf options: CGRect?, from start: CGPoint) -> Bool {
        guard let options else { return true }
        let corner = CGSize(width: options.minX - start.x, height: options.maxY - start.y)
        return corner.width * drag.height - corner.height * drag.width < 0
    }

    static func state(_ translation: CGSize, zone: Zone, action: Action) -> State {
        let distance = zone.distance(translation)
        return State(progress: min(1, max(0, distance / DockMetrics.commitDistance)), armed: distance >= DockMetrics.commitDistance, action: action, zone: zone)
    }
}
