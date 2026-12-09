import UIKit

/// A view that holds the system keyboard and can give it way to a panel of ours (`KeyboardState.coverKeys`).
@MainActor
protocol KeyCoverHost: UIView, UITextInput {
    var keyCover: UIView? { get set }
}

@MainActor
enum KeyCover {
    fileprivate static weak var found: UIResponder?

    /// The view holding the keyboard now, when it is one that can be covered.
    static func holder() -> (any KeyCoverHost)? {
        found = nil
        UIApplication.shared.sendAction(#selector(UIResponder.pmxReportFirstResponder), to: nil, from: nil, for: nil)
        return found as? any KeyCoverHost
    }
}

extension UIResponder {
    /// An action sent to no target reaches the first responder, which reports itself.
    @objc fileprivate func pmxReportFirstResponder() { MainActor.assumeIsolated { KeyCover.found = self } }
}
