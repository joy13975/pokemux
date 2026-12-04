import SwiftUI

/// The spec's 0.17 s ease-out for drawers, scrims and settling pulls; none at all with Reduce Motion (styling.md STYLE-163, STYLE-166).
enum Motion {
    static var settle: Animation? { UIAccessibility.isReduceMotionEnabled ? nil : .easeOut(duration: 0.17) }

    /// Runs a state change with the settle animation.
    static func settle(_ change: () -> Void) { withAnimation(settle, change) }
}
