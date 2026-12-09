import SwiftUI

/// The pull arrow of the action button (scratchpad.md SCRATCH-61c): a tag ending in a point that comes out of the button the way the pull
/// goes, carrying the icon of what releasing will do.
enum PullArrow {
    static let thickness: CGFloat = 56, point: CGFloat = 20
    /// The icon's centre lies this far from the tip.
    static let iconInset = point + thickness / 2
    static let minLength = point + thickness
    /// The icon stays this far ahead of the contact along the pull.
    static let clearance: CGFloat = 48

    /// The arrow's frame in the button's own space, `start` being where the contact began and `finger` where it is, and `textTop` and `textBottom`
    /// the text area's edges, which a sideways arrow stays inside (a button shorter than its text area keeps the arrow at the top).
    static func frame(zone: SendPull.Zone, button: CGSize, textTop: CGFloat, textBottom: CGFloat, start: CGPoint, finger: CGPoint, progress: CGFloat) -> CGRect {
        let half = thickness / 2
        switch zone {
        case .left:
            let tip = min(-minLength, finger.x - clearance - iconInset)
            return CGRect(x: tip, y: max(textTop + half, min(start.y, textBottom - half)) - half, width: -tip, height: thickness)
        case .up:
            let tip = min(-minLength, finger.y - clearance - iconInset)
            return CGRect(x: min(max(start.x, half), button.width - half) - half, y: tip, width: thickness, height: -tip)
        case .down:
            let top = min(start.y, button.height - minLength)
            return CGRect(x: -thickness * progress, y: top, width: thickness, height: button.height - top)
        }
    }

    static func iconCenter(in frame: CGRect, zone: SendPull.Zone) -> CGPoint {
        switch zone {
        case .left: CGPoint(x: frame.minX + iconInset, y: frame.midY)
        case .up: CGPoint(x: frame.midX, y: frame.minY + iconInset)
        case .down: CGPoint(x: frame.midX, y: frame.maxY - iconInset)
        }
    }
}

/// The arrow's outline from its base, along one side, around the point and back along the other side. Closed, it is the arrow's body;
/// open, it is what the pull gauge runs along (GEST-15a).
struct PullArrowShape: Shape {
    let zone: SendPull.Zone
    var closed = true

    func path(in rect: CGRect) -> Path {
        let inset: CGFloat = 1.5, across = rect.size, bent: CGFloat = 12, tipRadius: CGFloat = 6
        let length = zone == .left ? across.width : across.height, thick = zone == .left ? across.height : across.width
        // `a` runs from the base to the tip, `c` across the arrow.
        func at(_ a: CGFloat, _ c: CGFloat) -> CGPoint {
            switch zone {
            case .left: CGPoint(x: rect.maxX - a, y: rect.minY + c)
            case .up: CGPoint(x: rect.minX + c, y: rect.maxY - a)
            case .down: CGPoint(x: rect.minX + c, y: rect.minY + a)
            }
        }
        let shoulder = length - PullArrow.point
        var path = Path()
        path.move(to: at(0, inset))
        path.addArc(tangent1End: at(shoulder, inset), tangent2End: at(length - inset, thick / 2), radius: bent)
        path.addArc(tangent1End: at(length - inset, thick / 2), tangent2End: at(shoulder, thick - inset), radius: tipRadius)
        path.addArc(tangent1End: at(shoulder, thick - inset), tangent2End: at(0, thick - inset), radius: bent)
        path.addLine(to: at(0, thick - inset))
        if closed { path.closeSubpath() }
        return path
    }
}

extension View {
    /// The look every pull indicator shares (GEST-14, GEST-15, GEST-15a): it fades in with the pull, turns action-blue once releasing will
    /// act, and its outline fills (`pull`) with the pull's progress.
    func pullIndicator<S: Shape, O: Shape>(_ shape: S, outline: O, progress: CGFloat, armed: Bool, pull: CGFloat, gaugeOnlyWhenArmed: Bool) -> some View {
        foregroundStyle(armed ? Color.white : Theme.ink)
            .background(armed ? Theme.action : Theme.chrome, in: shape)
            .overlay(shape.stroke(armed ? Theme.blue : Theme.line, lineWidth: 1))
            .overlay {
                ZStack {
                    outline.stroke(Color.white.opacity(0.28), style: StrokeStyle(lineWidth: 3))
                    outline.trim(from: 0, to: pull).stroke(Color.white, style: StrokeStyle(lineWidth: 3))
                }
                .padding(-1).opacity(armed || !gaugeOnlyWhenArmed ? 1 : 0).animation(.easeOut(duration: 0.1), value: armed)
            }
            .shadow(color: armed ? Theme.blue.opacity(0.4) : .black.opacity(0.67), radius: armed ? 2 : 12, y: armed ? 0 : 6)
            .opacity(0.55 + 0.45 * progress)
    }
}

/// The arrow itself, placed by `PullArrow.frame` in the button's space.
struct PullArrowView: View {
    let state: SendPull.State
    let button: CGSize
    let textTop: CGFloat
    let textBottom: CGFloat
    let start: CGPoint
    let finger: CGPoint

    private var label: String {
        switch state.action { case .readMode: "Read mode"; case .sendAndRead: "Send and read"; case .openScratchpad: "Open Scratchpad" }
    }

    var body: some View {
        let zone = state.action.zone
        let frame = PullArrow.frame(zone: zone, button: button, textTop: textTop, textBottom: textBottom, start: start, finger: finger, progress: state.progress)
        let icon = PullArrow.iconCenter(in: CGRect(origin: .zero, size: frame.size), zone: zone)
        ZStack {
            Group {
                switch state.action {
                case .readMode: Image(systemName: "keyboard.chevron.compact.down").font(.system(size: 24))
                case .sendAndRead: Image(systemName: "paperplane").font(.system(size: 24))
                case .openScratchpad: WebIcon(name: .scratchpad, size: 24)
                }
            }
            .accessibilityHidden(true)
            .position(icon)
        }
        .frame(width: frame.width, height: frame.height)
        .pullIndicator(PullArrowShape(zone: zone), outline: PullArrowShape(zone: zone, closed: false), progress: state.progress, armed: state.armed, pull: state.progress, gaugeOnlyWhenArmed: false)
        .offset(x: frame.minX, y: frame.minY)
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityIdentifier("send-pull-arrow")
    }
}
