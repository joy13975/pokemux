import CoreGraphics

/// Which haptic a left or right swipe plays as it moves through its zones (gestures.md GEST-15b): a tap on entering the tab zone, a
/// ramp that rises with the pull toward the sidebar, and a different tap on entering the sidebar zone. Decides only; `HapticPlayer` plays.
struct SwipeHaptics {
    enum Event: Equatable { case tabGate, ramp(CGFloat), drawerGate, stop }

    /// The ramp's strength at the tab gate and at the sidebar gate.
    static let rampLow: CGFloat = 0.2, rampHigh: CGFloat = 1
    /// A ramp step smaller than this is not worth sending to the motor.
    private static let rampStep: CGFloat = 0.02

    private enum Zone: Equatable { case none, tab, drawer, jump(JumpSlot) }
    private var zone = Zone.none
    private var lastRamp: CGFloat = 0

    mutating func events(for state: SwipeZones.State) -> [Event] {
        switch state {
        case .jump(_, let slot, _, true):
            defer { zone = .jump(slot) }
            if zone == .jump(slot) { return [] }
            return zone == .tab ? [.stop, .tabGate] : [.tabGate]
        case .tab(_, _, true, let pull):
            let strength = Self.rampLow + min(1, max(0, pull)) * (Self.rampHigh - Self.rampLow)
            if zone != .tab { zone = .tab; lastRamp = strength; return [.tabGate, .ramp(strength)] }
            guard abs(strength - lastRamp) >= Self.rampStep else { return [] }
            lastRamp = strength
            return [.ramp(strength)]
        case .drawer(_, _, true, _):
            defer { zone = .drawer }
            switch zone { case .tab: return [.stop, .drawerGate]; case .none, .jump: return [.drawerGate]; case .drawer: return [] }
        default:
            defer { zone = .none }
            return zone == .tab ? [.stop] : []
        }
    }
}
