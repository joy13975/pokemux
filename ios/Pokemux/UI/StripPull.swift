import SwiftUI

/// Where a release of a pull on the shortcut strip's grip lands (input.md INPUT-53 to INPUT-55).
enum StripPull {
    enum Landing { case stay, showStrip, stowStrip, openPanel, closePanel }

    /// `dy` is the finger's travel, negative upward. Up from stowed shows the strip, and 60 beyond the strip's own height opens the panel
    /// in the same drag; from the strip, 60 up opens the panel and 40 down stows it; with the panel open, 60 down closes it.
    static func landing(shown: Bool, panelOpen: Bool, dy: CGFloat, stripHeight: CGFloat) -> Landing {
        if panelOpen { return dy >= 60 ? .closePanel : .stay }
        if shown {
            if -dy >= 60 { return .openPanel }
            return dy >= DockMetrics.commitDistance ? .stowStrip : .stay
        }
        if -dy >= stripHeight + 60 { return .openPanel }
        return -dy >= DockMetrics.commitDistance ? .showStrip : .stay
    }

    /// How tall the strip and the panel are while a pull is held; a nil panel is not shown.
    struct Heights: Equatable { var strip: CGFloat; var panel: CGFloat?; var push: CGFloat = 0 }

    /// The pull as it follows the finger (INPUT-53, INPUT-55, INPUT-56): the strip grows to its height first, then the panel comes out of the
    /// strip's top edge; with the panel open, a drag down shrinks the panel and leaves the strip alone. A drag down past the strip's
    /// minimum carries on as `push`, the distance the Scratchpad is pushed down.
    static func heights(shown: Bool, panelOpen: Bool, dy: CGFloat, stripHeight: CGFloat, panelHeight: CGFloat) -> Heights {
        if panelOpen { return Heights(strip: stripHeight, panel: min(max(0, panelHeight - dy), panelHeight)) }
        let up = -dy, start = shown ? stripHeight : 0
        let panel = up - (stripHeight - start)
        return Heights(strip: min(max(0, start + up), stripHeight), panel: panel > 0 ? min(panel, panelHeight) : nil, push: max(0, dy - start))
    }
}
