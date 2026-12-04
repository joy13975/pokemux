import CoreGraphics

/// Where the floating controls go (floating.md FLOAT-14 to FLOAT-30, FLOAT-78 to FLOAT-80).
enum FloatingGeometry {
    static let margin: CGFloat = 24
    static let pillSize = CGSize(width: 108, height: 44)
    static let pillStep: CGFloat = 112, pillRow: CGFloat = 56
    static let slots = 5

    /// The floating layer: its size, the bottom dock's height, and the bottom of the update notice strip (0 when there is none).
    struct Space { var width, height, dock, notice: CGFloat }

    private static func limits(_ space: Space) -> (left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat) {
        let bottom = max(margin, space.height - space.dock - margin)
        return (margin, space.width - margin, min(bottom, space.notice + margin), bottom)
    }

    static func center(fraction: CGPoint, in space: Space) -> CGPoint {
        let box = limits(space)
        return CGPoint(x: min(max(fraction.x * space.width, box.left), box.right), y: min(max(fraction.y * space.height, box.top), box.bottom))
    }

    static func fraction(of center: CGPoint, in space: Space) -> CGPoint {
        CGPoint(x: min(max(center.x / space.width, 0), 1), y: min(max(center.y / space.height, 0), 1))
    }

    /// The five pill centres, opening toward the middle of the screen from the handle at `handle`.
    static func pillCenters(handle: CGPoint, in space: Space) -> [CGPoint] {
        let sx: CGFloat = handle.x < space.width / 2 ? 1 : -1, sy: CGFloat = handle.y < space.height / 2 ? 1 : -1
        let hw = pillSize.width / 2 + 2, hh = pillSize.height / 2 + 2
        let anchorX = sx > 0 ? min(space.width - hw - pillStep, max(hw, handle.x)) : max(hw + pillStep, min(space.width - hw, handle.x))
        let anchorY = sy > 0 ? min(space.height - hh - pillStep, max(hh, handle.y)) : max(hh + pillStep, min(space.height - hh, handle.y))
        let offsets = [(pillStep * sx, 0), (pillStep * sx, pillRow * sy), (0, pillRow * sy), (pillStep * sx, pillStep * sy), (0, pillStep * sy)]
        return offsets.map { dx, dy in
            CGPoint(x: min(max(anchorX + dx, hw), space.width - hw), y: min(max(anchorY + dy, space.notice + hh), space.height - hh))
        }
    }

    /// The pill a press-drag release would run: none within 28 of the press, else the enabled pill within 52 across and 28 down.
    static func choice(finger: CGPoint, press: CGPoint, pills: [CGPoint], enabled: [Bool]) -> Int? {
        guard hypot(finger.x - press.x, finger.y - press.y) > 28 else { return nil }
        return pills.indices.first { enabled[$0] && abs(finger.x - pills[$0].x) <= 52 && abs(finger.y - pills[$0].y) <= 28 }
    }

    struct Wings { var stride, size, radius, room: CGFloat }

    static func wings(in space: Space) -> Wings {
        let dockTop = limits(space).bottom + margin
        let room = dockTop - space.notice >= 240 ? dockTop : space.height
        let stride = min(48, max(26, (room - space.notice - 8) / 5))
        let size = min(44, stride - 4)
        return Wings(stride: stride, size: size, radius: 2 * stride + size / 2 + 4, room: room)
    }

    /// While the wings are open the joystick stays far enough in that every wing fits.
    static func openJoystickCenter(_ center: CGPoint, wings: Wings, in space: Space) -> CGPoint {
        let box = limits(space)
        return CGPoint(x: min(max(center.x, box.left + wings.radius - margin), box.right - (wings.radius - margin)),
                       y: min(max(center.y, space.notice + wings.radius), wings.room - wings.radius))
    }
}
