import SwiftUI

/// Whether the user wants the keyboard up, and the Ctrl state of the shortcut strip. Shared across tabs so switching tabs keeps the keyboard.
@MainActor
final class KeyboardState: ObservableObject {
    @Published var wanted = false
    @Published var modifiers = ModifierState()
}
