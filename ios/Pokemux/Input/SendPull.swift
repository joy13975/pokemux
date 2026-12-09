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

    /// Decided afresh at every move, so the pull follows the finger across a zone's border. A finger in the open options' reach (`inMenu`,
    /// `optionsHold`) keeps them; otherwise a zone with no pull (`action` nil), a drag right, or a hold opens them while the Scratchpad is open.
    static func mode(_ translation: CGSize, held: Bool, inMenu: Bool, menuAvailable: Bool, action: (Zone) -> Action?) -> Mode {
        if inMenu { return .menu }
        if let zone = zone(translation), let chosen = action(zone) { return .pull(zone, chosen) }
        return menuAvailable && (held || hypot(translation.width, translation.height) >= 6) ? .menu : .none
    }

    /// Whether the open options keep a finger at `point`: anywhere in the smallest convex shape around them and the button, so the way from
    /// the button to any option keeps them, and a finger that leaves it for a pull gets the pull.
    static func optionsHold(_ point: CGPoint, options: CGRect, button: CGRect) -> Bool {
        let corners = [options, button].flatMap { [CGPoint(x: $0.minX, y: $0.minY), CGPoint(x: $0.maxX, y: $0.minY), CGPoint(x: $0.maxX, y: $0.maxY), CGPoint(x: $0.minX, y: $0.maxY)] }
            .sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        func chain(_ points: [CGPoint]) -> [CGPoint] {
            var hull = [CGPoint]()
            for p in points {
                while hull.count >= 2, cross(hull[hull.count - 2], hull[hull.count - 1], p) <= 0 { hull.removeLast() }
                hull.append(p)
            }
            return hull.dropLast()
        }
        let hull = chain(corners) + chain(corners.reversed())
        return hull.indices.allSatisfy { cross(hull[$0], hull[($0 + 1) % hull.count], point) >= 0 }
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
              armed: isArmed(translation, zone: zone, shorterSide: shorterSide), action: action, zone: zone)
    }
}
