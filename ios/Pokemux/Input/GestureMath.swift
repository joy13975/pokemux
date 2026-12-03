import CoreGraphics
import Foundation

/// Horizontal swipe on the terminal. Distances are fractions of the screen's short side, so portrait and landscape feel the same.
/// A short swipe arms the adjacent tab; a long swipe to the right pulls the sidebar out.
struct SwipeZones {
    static let tab: CGFloat = 0.13
    static let drawer: CGFloat = 0.25
    static let drawerOpens: CGFloat = 0.4

    enum State: Equatable {
        case idle
        /// `progress` fills 0...1 toward the adjacent tab; `armed` once releasing will switch to it.
        case tab(direction: Int, progress: CGFloat, armed: Bool)
        /// The sidebar follows the finger by `distance` points.
        case drawer(distance: CGFloat, opens: Bool)
    }

    /// `dx` is the finger's travel (positive to the right). `direction` -1 is the previous tab, +1 the next tab.
    static func state(dx: CGFloat, shortSide: CGFloat, hasPrevious: Bool, hasNext: Bool) -> State {
        let distance = abs(dx)
        guard distance > 0, shortSide > 0 else { return .idle }
        if dx > 0 {
            if distance >= drawer * shortSide || !hasPrevious { return .drawer(distance: distance, opens: distance >= drawerOpens * shortSide) }
            let progress = min(1, distance / (tab * shortSide))
            return .tab(direction: -1, progress: progress, armed: progress == 1)
        }
        guard hasNext else { return .idle }
        let progress = min(1, distance / (tab * shortSide))
        return .tab(direction: 1, progress: progress, armed: progress == 1)
    }
}

/// Turns finger travel into whole wheel lines, keeping the fraction for the next move.
struct WheelAccumulator {
    static let pointsPerLine: CGFloat = 12
    private var remainder: CGFloat = 0

    /// Finger travel down is positive, and scrolls toward earlier output.
    mutating func lines(forTravel points: CGFloat) -> Int {
        remainder += points / Self.pointsPerLine
        let whole = remainder.rounded(.towardZero)
        remainder -= whole
        return Int(whole)
    }

    mutating func reset() { remainder = 0 }
}

/// Coasting after the finger lifts: velocity decays exponentially with time constant `tau`.
struct Momentum {
    let tau: CGFloat
    private(set) var velocity: CGFloat

    init(velocity: CGFloat, inertia: CGFloat = 50) {
        self.velocity = velocity
        tau = inertia * 6 / 1000
    }

    var isMoving: Bool { abs(velocity) * tau / WheelAccumulator.pointsPerLine >= 0.5 }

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
