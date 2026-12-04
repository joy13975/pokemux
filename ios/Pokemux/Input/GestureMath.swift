import CoreGraphics
import Foundation

/// Horizontal swipe on the terminal. Distances are fractions of the screen's short side, so portrait and landscape feel the same, and are
/// half the web client's (0.13, 0.25) on request. A short swipe arms the adjacent tab; a longer one pulls out the sidebar (swiping
/// right) or the menu (swiping left). The drawer opens on release once the finger has gone past the distance that arms a tab switch,
/// so no distance past that point cancels it. With no tab to switch to, the drawer follows the finger from the first point.
struct SwipeZones {
    static let tab: CGFloat = 0.065
    static let drawer: CGFloat = 0.125

    enum Edge: Equatable { case left, right }

    enum State: Equatable {
        case idle
        /// `progress` fills 0...1 toward the adjacent tab; `armed` once releasing will switch to it.
        case tab(direction: Int, progress: CGFloat, armed: Bool)
        /// The drawer on `edge` follows the finger by `distance` points; `opens` once releasing will leave it open.
        case drawer(Edge, distance: CGFloat, opens: Bool)
    }

    /// `dx` is the finger's travel (positive to the right). `direction` -1 is the previous tab, +1 the next tab.
    static func state(dx: CGFloat, shortSide: CGFloat, hasPrevious: Bool, hasNext: Bool) -> State {
        let distance = abs(dx)
        guard distance > 0, shortSide > 0 else { return .idle }
        let direction = dx > 0 ? -1 : 1
        let hasAdjacent = direction < 0 ? hasPrevious : hasNext
        let start = hasAdjacent ? drawer * shortSide : 0
        if distance >= start { return .drawer(dx > 0 ? .left : .right, distance: distance, opens: distance >= max(start, tab * shortSide)) }
        let progress = min(1, distance / (tab * shortSide))
        return .tab(direction: direction, progress: progress, armed: progress == 1)
    }
}

/// Turns finger travel into whole wheel lines, keeping the fraction for the next move.
struct WheelAccumulator {
    /// One line is 24 / Sensitivity points of travel: 12 at the default 2× (gestures.md GEST-54).
    var pointsPerLine: CGFloat
    private var remainder: CGFloat = 0

    init(pointsPerLine: CGFloat = 12) { self.pointsPerLine = pointsPerLine }

    /// Finger travel down is positive, and scrolls toward earlier output.
    mutating func lines(forTravel points: CGFloat) -> Int {
        remainder += points / pointsPerLine
        let whole = remainder.rounded(.towardZero)
        remainder -= whole
        return Int(whole)
    }

    mutating func reset() { remainder = 0 }
}

/// Coasting after the finger lifts: velocity decays exponentially with time constant `tau`.
struct Momentum {
    let tau: CGFloat
    let pointsPerLine: CGFloat
    private(set) var velocity: CGFloat

    /// Inertia 0 turns coasting off; the time constant is 6 ms per point of Inertia (GEST-62).
    init(velocity: CGFloat, inertia: CGFloat = 50, pointsPerLine: CGFloat = 12) {
        self.velocity = velocity
        self.pointsPerLine = pointsPerLine
        tau = inertia * 6 / 1000
    }

    var isMoving: Bool { tau > 0 && abs(velocity) * tau / pointsPerLine >= 0.5 }

    /// Points travelled over `dt` seconds.
    mutating func advance(by dt: CGFloat) -> CGFloat {
        let decay = exp(-dt / tau)
        let travel = velocity * tau * (1 - decay)
        velocity *= decay
        return travel
    }
}

/// A horizontal swipe on the terminal, reported to the app shell with the finger's travel to the right.
enum Swipe: Equatable {
    case moved(CGFloat), ended(CGFloat), cancelled
}

enum SwipeTravel {
    /// The horizontal travel that is past the content's edge, signed like the finger: positive pulls toward the previous tab and left
    /// drawer. The content consumes the travel first (gestures.md GEST-9).
    static func overscroll(dx: CGFloat, startOffset: CGFloat, maxOffset: CGFloat) -> CGFloat {
        dx > 0 ? max(0, dx - startOffset) : min(0, dx + (maxOffset - startOffset))
    }
}
