import SwiftUI
import UIKit

/// Counts the fingers on the screen, wherever they land. A second finger abandons a terminal swipe, a drawer pull and a wheel drag, and the
/// rest of that contact does nothing, so the finger left down cannot start one on its own (gestures.md GEST-2, GEST-60, GEST-69).
@MainActor
final class ContactMonitor {
    private var fingers = Set<AnyHashable>()
    /// Two or more fingers have been down since every finger last lifted.
    private(set) var multiTouch = false
    /// Runs once, when the second finger lands.
    var onMultiTouch: (() -> Void)?
    var onAllUp: (() -> Void)?

    func down(_ finger: AnyHashable) {
        fingers.insert(finger)
        guard fingers.count > 1, !multiTouch else { return }
        multiTouch = true
        onMultiTouch?()
    }

    func up(_ finger: AnyHashable) {
        fingers.remove(finger)
        guard fingers.isEmpty else { return }
        multiTouch = false
        onAllUp?()
    }
}

/// Watches every touch in the window without taking any of them from the views that own them.
private final class ContactRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    let monitor: ContactMonitor

    init(_ monitor: ContactMonitor) {
        self.monitor = monitor
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        MainActor.assumeIsolated { for touch in touches { monitor.down(ObjectIdentifier(touch)) } }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches) }

    private func lift(_ touches: Set<UITouch>) {
        MainActor.assumeIsolated { for touch in touches { monitor.up(ObjectIdentifier(touch)) } }
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// Puts the watcher on the window this view is in.
struct ContactWatcher: UIViewRepresentable {
    let monitor: ContactMonitor

    final class Anchor: UIView {
        var monitor: ContactMonitor?
        private var recognizer: UIGestureRecognizer?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let recognizer { recognizer.view?.removeGestureRecognizer(recognizer); self.recognizer = nil }
            guard let window, let monitor else { return }
            let recognizer = ContactRecognizer(monitor)
            window.addGestureRecognizer(recognizer)
            self.recognizer = recognizer
        }
    }

    func makeUIView(context: Context) -> Anchor {
        let anchor = Anchor()
        anchor.monitor = monitor
        anchor.isUserInteractionEnabled = false
        return anchor
    }

    func updateUIView(_ view: Anchor, context: Context) {}
}
