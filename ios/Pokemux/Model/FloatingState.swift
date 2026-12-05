import SwiftUI

/// The floating handle and cursor joystick: where they are, what is open, and the last-used shortcut (floating.md).
@MainActor
final class FloatingState: ObservableObject {
    static let defaultHandle = CGPoint(x: 0.9, y: 0.7), defaultJoystick = CGPoint(x: 0.12, y: 0.7)

    @Published var expanded = false
    @Published var wingsOpen = false
    @Published var latched = false
    @Published private(set) var handleFraction: CGPoint
    @Published private(set) var joystickFraction: CGPoint
    @Published private(set) var lastShortcut: String?
    /// Height of the bottom dock (strip, Scratchpad and their grips), which the controls stay above.
    @Published var dockHeight: CGFloat = 0
    /// Where each control is on screen, so a touch outside them can be told apart.
    var frames = [String: CGRect]()

    private let settings: Settings

    init(settings: Settings) {
        self.settings = settings
        let record = settings.record
        handleFraction = record.floatingPosition.map { CGPoint(x: $0[0], y: $0[1]) } ?? Self.defaultHandle
        joystickFraction = record.joystickPosition.map { CGPoint(x: $0[0], y: $0[1]) } ?? Self.defaultJoystick
        lastShortcut = record.lastShortcut
    }

    func collapse() { expanded = false }

    func closeWings() { wingsOpen = false; latched = false }

    /// Both are saved when the finger lifts, not during the drag (FLOAT-72).
    func moveHandle(to fraction: CGPoint) { handleFraction = fraction }
    func moveJoystick(to fraction: CGPoint) { joystickFraction = fraction }

    func savePositions() {
        settings.update {
            $0.floatingPosition = [handleFraction.x, handleFraction.y].map(Double.init)
            $0.joystickPosition = [joystickFraction.x, joystickFraction.y].map(Double.init)
        }
    }

    func delivered(key: String) {
        guard lastShortcut != key else { return }
        lastShortcut = key
        settings.update { $0.lastShortcut = key }
    }
}
