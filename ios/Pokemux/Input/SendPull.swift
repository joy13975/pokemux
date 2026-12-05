import CoreGraphics

/// The drag down on Send that dismisses the keyboard, and the chip that shows how far it has to go.
enum SendPull {
    /// What the chip shows while a pull is in progress: how far along it is, and whether releasing now dismisses the keyboard.
    struct State: Equatable { var progress: CGFloat; var armed: Bool }

    /// A drag of 6 pt or more that is more down than sideways; any other drag opens the options.
    static func isDownward(_ translation: CGSize) -> Bool { translation.height >= 6 && translation.height >= abs(translation.width) }

    static func progress(_ dy: CGFloat) -> CGFloat { min(1, max(0, dy / DockMetrics.commitDistance)) }

    static func isArmed(_ dy: CGFloat) -> Bool { dy >= DockMetrics.commitDistance }

    static func state(_ dy: CGFloat) -> State { State(progress: progress(dy), armed: isArmed(dy)) }
}
