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
}
