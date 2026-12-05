import CoreGraphics

/// Whether a vertical swipe in the Scratchpad's text resizes the Scratchpad (scratchpad.md SCRATCH-14a): the text scrolls first, and a swipe
/// past its top or bottom edge resizes. Text that fits has both edges.
enum EditorSwipe {
    /// A swipe that resizes the Scratchpad: its travel upward so far, and its end.
    enum Phase { case moved(up: CGFloat), ended(up: CGFloat) }

    /// A scroll position this close to an edge is at it.
    private static let edge: CGFloat = 0.5

    /// `dy` is the finger's travel, negative upward.
    static func resizes(dy: CGFloat, offsetY: CGFloat, contentHeight: CGFloat, viewHeight: CGFloat) -> Bool {
        let atTop = offsetY <= edge, atBottom = offsetY >= contentHeight - viewHeight - edge
        return dy < 0 ? atBottom : dy > 0 ? atTop : false
    }
}
