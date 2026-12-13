import SwiftUI

/// Where a release of a pull on the shortcut strip, its grip or the panel's handle lands (input.md INPUT-53 to INPUT-56).
enum StripPull {
    enum Landing { case stay, showStrip, stowStrip, openPanel, closePanel, expandPanel, restPanel }
    /// The keys panel: closed, at its resting height, or expanded upward.
    enum Panel { case closed, rest, expanded }

    /// `dy` is the finger's travel, negative upward. Up from stowed shows the strip, and 60 beyond the strip's own height opens the panel
    /// in the same drag; from the strip, 60 up opens the panel and 40 down stows it. With the panel open the pull is on its handle: 40 up
    /// expands it when its content is taller than its resting height, 40 down from expanded brings it back, and 60 below the resting
    /// height closes it.
    static func landing(shown: Bool, panel: Panel, dy: CGFloat, stripHeight: CGFloat, panelRest: CGFloat, panelMax: CGFloat) -> Landing {
        switch panel {
        case .rest:
            if dy >= 60 { return .closePanel }
            return -dy >= DockMetrics.commitDistance && panelMax > panelRest ? .expandPanel : .stay
        case .expanded:
            if dy >= panelMax - panelRest + 60 { return .closePanel }
            return dy >= DockMetrics.commitDistance ? .restPanel : .stay
        case .closed:
            if shown {
                if -dy >= 60 { return .openPanel }
                return dy >= DockMetrics.commitDistance ? .stowStrip : .stay
            }
            if -dy >= stripHeight + 60 { return .openPanel }
            return -dy >= DockMetrics.commitDistance ? .showStrip : .stay
        }
    }

    /// How tall the strip and the panel are while a pull is held; a nil panel is not shown.
    struct Heights: Equatable { var strip: CGFloat; var panel: CGFloat?; var push: CGFloat = 0 }

    /// The pull as it follows the finger (INPUT-53, INPUT-55, INPUT-56): the strip grows to its height first, then the panel comes out of the
    /// strip's top edge; with the panel open, its handle resizes it between nothing and `panelMax` and leaves the strip alone. A drag down
    /// past the strip's minimum carries on as `push`, the distance the Scratchpad is pushed down.
    static func heights(shown: Bool, panel: Panel, dy: CGFloat, stripHeight: CGFloat, panelRest: CGFloat, panelMax: CGFloat) -> Heights {
        if panel != .closed { return Heights(strip: stripHeight, panel: min(max(0, (panel == .expanded ? panelMax : panelRest) - dy), panelMax)) }
        let up = -dy, start = shown ? stripHeight : 0
        let opened = up - (stripHeight - start)
        return Heights(strip: min(max(0, start + up), stripHeight), panel: opened > 0 ? min(opened, panelRest) : nil, push: max(0, dy - start))
    }
}
