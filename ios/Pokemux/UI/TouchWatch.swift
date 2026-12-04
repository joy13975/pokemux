import SwiftUI

/// SwiftUI does not call `onEnded` for a gesture the system cancels (a scroll view takes the touch, the app goes inactive), so state a gesture
/// set in `onChanged` stays set: a pulled editor, a stowed strip, a Send menu or a repeating arrow that never lets go. These two pieces tell
/// that a touch ended with no `onEnded`, so the view can put that state back (scratchpad.md SCRATCH-14, SCRATCH-64; floating.md FLOAT-41, FLOAT-90).
extension Gesture {
    /// Marks the touch as live in `touching` while it lasts, and sets `completed` when `onEnded` runs.
    func trackingTouch(_ touching: GestureState<Bool>, completed: Binding<Bool>) -> some Gesture {
        updating(touching) { _, state, _ in state = true }.onEnded { _ in completed.wrappedValue = true }
    }
}

extension View {
    /// Runs `cancelled` when the touch ended and `onEnded` never ran.
    func onTouchCancelled(_ touching: Bool, completed: Binding<Bool>, perform cancelled: @escaping () -> Void) -> some View {
        onChange(of: touching) { _, now in
            guard !now else { return }
            if !completed.wrappedValue { cancelled() }
            completed.wrappedValue = false
        }
    }
}
