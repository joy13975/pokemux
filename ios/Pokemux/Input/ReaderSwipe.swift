import UIKit

final class ReaderSwipe: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
    private weak var model: AppModel?

    init(model: AppModel) {
        self.model = model
        super.init(target: nil, action: nil)
        maximumNumberOfTouches = 1
        delegate = self
        addTarget(self, action: #selector(swiped))
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        let delta = translation(in: view)
        return abs(delta.x) >= abs(delta.y)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var hit = touch.view
        while let child = hit, child !== view {
            if let text = child as? UITextView, text.selectedRange.length > 0 { return false }
            if let scroll = child as? UIScrollView, scroll.isScrollEnabled, scroll.contentSize.width > scroll.bounds.width { return false }
            hit = child.superview
        }
        return true
    }

    @objc private func swiped() {
        guard let bounds = view?.window?.bounds else { return }
        let delta = translation(in: view)
        let event: Swipe
        switch state {
        case .began, .changed: event = .moved(delta.x, dy: delta.y)
        case .ended: event = .ended(delta.x, dy: delta.y)
        default: event = .cancelled
        }
        model?.handleSwipe(event, shortSide: min(bounds.width, bounds.height))
    }
}
