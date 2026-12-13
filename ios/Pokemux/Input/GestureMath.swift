import CoreGraphics
import Foundation

/// Horizontal swipe on the terminal (gestures.md GEST-12 to GEST-26). Distances are fractions of the screen's short side, so portrait and
/// landscape feel the same. A swipe arms the adjacent tab early (`tab`) and stays armed across a wide plateau, so overshooting does not
/// matter; only a longer pull breaks away (`drawer`) into the sidebar (swiping right) or the menu (swiping left), which fades in until
/// `opaque`. The drawer breaks away at 0.25 and is opaque at 0.40, the web client's values since commit 5f097b8 (GEST-26). The drawer opens on
/// release anywhere past the break. With no tab to switch to, the drawer follows the finger from the first point.
struct SwipeZones {
    static let tab: CGFloat = 0.09
    static let drawer: CGFloat = 0.25
    static let opaque: CGFloat = 0.40
    static let fadeFloor: CGFloat = 0.1
    /// Overscroll below this shows no chip while a tab is adjacent.
    static let recognition: CGFloat = 8

    enum Edge: Equatable { case left, right }

    enum State: Equatable {
        case idle
        case jump(JumpDestination, JumpSlot, progress: CGFloat, armed: Bool)
        /// `progress` is the chip's eased fill toward the adjacent tab; `armed` once releasing will switch to it; `pull` fills the chip's
        /// outline from 0 where the tab arms to 1 where the drawer breaks away.
        case tab(direction: Int, progress: CGFloat, armed: Bool, pull: CGFloat)
        /// The drawer on `edge` follows the finger by `distance` points at opacity `fade`; `opens` once releasing will leave it open.
        case drawer(Edge, distance: CGFloat, opens: Bool, fade: CGFloat)
    }

    /// `dx` is the finger's travel (positive to the right). `direction` -1 is the previous tab, +1 the next tab.
    static func state(dx: CGFloat, shortSide: CGFloat, hasPrevious: Bool, hasNext: Bool, dy: CGFloat = 0, choices: [JumpSlot: JumpDestination] = [:]) -> State {
        let distance = abs(dx)
        guard distance > 0, shortSide > 0 else { return .idle }
        let direction = dx > 0 ? -1 : 1
        let slot: JumpSlot = dx > 0 ? (dy < 0 ? .upperLeft : .lowerLeft) : (dy < 0 ? .upperRight : .lowerRight)
        if let target = choices[slot], distance >= recognition, abs(dy) >= max(recognition, distance * 0.4) {
            let fill = min(1, min(distance, abs(dy) / 0.6) / (tab * shortSide))
            return .jump(target, slot, progress: fill, armed: fill == 1)
        }
        let hasAdjacent = direction < 0 ? hasPrevious : hasNext
        let start = hasAdjacent ? drawer * shortSide : 0
        if distance >= start {
            let fade = fadeFloor + (1 - fadeFloor) * min(1, (distance - start) / ((opaque - drawer) * shortSide))
            return .drawer(dx > 0 ? .left : .right, distance: distance, opens: distance >= max(start, tab * shortSide), fade: fade)
        }
        guard distance >= recognition else { return .idle }
        let filled = min(1, distance / (tab * shortSide))
        let pull = max(0, (distance - tab * shortSide) / ((drawer - tab) * shortSide))
        return .tab(direction: direction, progress: 1 - (1 - filled) * (1 - filled), armed: filled == 1, pull: pull)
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
    case moved(CGFloat, dy: CGFloat = 0), ended(CGFloat, dy: CGFloat = 0), cancelled
}

enum SwipeTravel {
    /// The horizontal travel that is past the content's edge, signed like the finger: positive pulls toward the previous tab and left
    /// drawer. The content consumes the travel first (gestures.md GEST-9).
    static func overscroll(dx: CGFloat, startOffset: CGFloat, maxOffset: CGFloat) -> CGFloat {
        dx > 0 ? max(0, dx - startOffset) : min(0, dx + (maxOffset - startOffset))
    }
}
