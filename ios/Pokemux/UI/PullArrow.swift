import SwiftUI

/// The pull arrow of the action button (scratchpad.md SCRATCH-61c): a tag ending in a point that comes out of the button straight along the
/// pull's zone and carries the icon of what releasing will do, over a faint shadow arrow that points at the finger.
enum PullArrow {
    static let thickness: CGFloat = 56, point: CGFloat = 20
    /// The icon's centre lies this far from the tip.
    static let iconInset = point + thickness / 2
    static let minLength = point + thickness
    /// The icon stays this far ahead of the contact along the pull.
    static let clearance: CGFloat = 48
    /// The shadow arrow that follows the finger is a thin, faint line, so the straight arrow stays the thing to read.
    static let shadowOpacity = 0.35, shadowLine: CGFloat = 2, shadowHead: CGFloat = 10

    /// The arrow from its base's centre: where that is in the button's space, which way it points (a unit vector), how long it is, and how far
    /// along it the icon's centre lies.
    struct Placement: Equatable { var base: CGPoint; var direction: CGVector; var length: CGFloat; var iconDistance: CGFloat }

    /// The arrow in the button's own space, straight along its zone, `start` being where the contact began and `finger` where it is, and
    /// `textTop` and `textBottom` the text area's edges, which a sideways arrow's base stays inside.
    static func placement(zone: SendPull.Zone, button: CGSize, textTop: CGFloat, textBottom: CGFloat, start: CGPoint, finger: CGPoint) -> Placement {
        let o = origin(button: button, textTop: textTop, textBottom: textBottom, start: start)
        let base = switch zone {
        case .left: CGPoint(x: 0, y: o.y)
        case .up: CGPoint(x: o.x, y: 0)
        case .down: CGPoint(x: o.x, y: button.height)
        }
        return reaching(finger, from: base, along: CGVector(dx: cos(zone.axis), dy: sin(zone.axis)))
    }

    /// The shadow arrow, pointing at the finger at any angle from where that line from the contact leaves the button, so it slides round a
    /// corner as the finger turns, and on a zone's axis it lies along the arrow's middle.
    static func shadow(button: CGSize, textTop: CGFloat, textBottom: CGFloat, start: CGPoint, finger: CGPoint) -> Placement {
        let o = origin(button: button, textTop: textTop, textBottom: textBottom, start: start)
        let dx = finger.x - start.x, dy = finger.y - start.y, d = max(hypot(dx, dy), .ulpOfOne)
        let u = CGVector(dx: dx / d, dy: dy / d)
        func exit(_ p: CGFloat, _ v: CGFloat, _ size: CGFloat) -> CGFloat { v > 0 ? (size - p) / v : v < 0 ? -p / v : .infinity }
        let t = min(exit(o.x, u.dx, button.width), exit(o.y, u.dy, button.height))
        return reaching(finger, from: CGPoint(x: o.x + t * u.dx, y: o.y + t * u.dy), along: u)
    }

    /// The contact held inside the button's width and its text area, where a base sits level with or across from it.
    private static func origin(button: CGSize, textTop: CGFloat, textBottom: CGFloat, start: CGPoint) -> CGPoint {
        let half = thickness / 2
        let y = max(textTop + half, min(start.y, textBottom - half))
        return CGPoint(x: min(max(start.x, half), button.width - half), y: min(max(y, 0), button.height))
    }

    private static func reaching(_ finger: CGPoint, from base: CGPoint, along u: CGVector) -> Placement {
        let length = max(minLength, (finger.x - base.x) * u.dx + (finger.y - base.y) * u.dy + clearance + iconInset)
        return Placement(base: base, direction: u, length: length, iconDistance: length - iconInset)
    }
}

/// The arrow's outline from its base, along one side, around the point and back along the other side, turned by `angle` about the middle of
/// its base, which is the left-middle of the rect. Closed, it is the arrow's body; open, it is what the pull gauge runs along (GEST-15a).
struct PullArrowShape: Shape {
    let angle: CGFloat
    var closed = true

    func path(in rect: CGRect) -> Path {
        let inset: CGFloat = 1.5, length = rect.width, thick = rect.height, bent: CGFloat = 12, tipRadius: CGFloat = 6
        // `a` runs from the base to the tip, `c` across the arrow.
        func at(_ a: CGFloat, _ c: CGFloat) -> CGPoint { CGPoint(x: a, y: c - thick / 2) }
        let shoulder = length - PullArrow.point
        var path = Path()
        path.move(to: at(0, inset))
        path.addArc(tangent1End: at(shoulder, inset), tangent2End: at(length - inset, thick / 2), radius: bent)
        path.addArc(tangent1End: at(length - inset, thick / 2), tangent2End: at(shoulder, thick - inset), radius: tipRadius)
        path.addArc(tangent1End: at(shoulder, thick - inset), tangent2End: at(0, thick - inset), radius: bent)
        path.addLine(to: at(0, thick - inset))
        if closed { path.closeSubpath() }
        return path.applying(CGAffineTransform(translationX: rect.minX, y: rect.midY).rotated(by: angle))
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

/// The shadow arrow: a line from its base to its tip with a head of two short strokes, in the button's space.
private struct ShadowArrowShape: Shape {
    let placement: PullArrow.Placement

    func path(in rect: CGRect) -> Path {
        let u = placement.direction, base = placement.base
        let tip = CGPoint(x: base.x + placement.length * u.dx, y: base.y + placement.length * u.dy)
        var path = Path()
        path.move(to: base)
        path.addLine(to: tip)
        for side: CGFloat in [-1, 1] {
            let a = atan2(u.dy, u.dx) + .pi + side * .pi / 5
            path.move(to: tip)
            path.addLine(to: CGPoint(x: tip.x + PullArrow.shadowHead * cos(a), y: tip.y + PullArrow.shadowHead * sin(a)))
        }
        return path
    }
}

/// What the arrow is drawn from: the pull, the button's size, the text area's edges and the contact, all in the button's space.
struct PullArrowDrawing: Equatable {
    let state: SendPull.State
    let button: CGSize
    let textTop: CGFloat
    let textBottom: CGFloat
    let start: CGPoint
    let finger: CGPoint
}

/// The arrow itself, placed by `PullArrow.placement` in the button's space.
struct PullArrowView: View {
    let drawing: PullArrowDrawing

    private var label: String {
        switch drawing.state.action { case .readMode: "Read mode"; case .sendAndRead: "Send and read"; case .openScratchpad: "Open Scratchpad" }
    }

    var body: some View {
        let state = drawing.state, half = PullArrow.thickness / 2
        let placed = PullArrow.placement(zone: state.zone, button: drawing.button, textTop: drawing.textTop, textBottom: drawing.textBottom, start: drawing.start, finger: drawing.finger)
        let trail = PullArrow.shadow(button: drawing.button, textTop: drawing.textTop, textBottom: drawing.textBottom, start: drawing.start, finger: drawing.finger)
        let angle = atan2(placed.direction.dy, placed.direction.dx)
        // The arrow's frame is the arrow before it turns, its base's middle at the frame's left-middle; the outline and the icon are placed turned.
        ZStack(alignment: .topLeading) {
            ShadowArrowShape(placement: trail)
                .stroke(Theme.ink.opacity(PullArrow.shadowOpacity), style: StrokeStyle(lineWidth: PullArrow.shadowLine, lineCap: .round, lineJoin: .round))
                .frame(width: drawing.button.width, height: drawing.button.height)
                // Cut out under the arrow, which is see-through while the pull is short, so the line never crosses it.
                .overlay(alignment: .topLeading) {
                    PullArrowShape(angle: angle).fill(Color.black).frame(width: placed.length, height: PullArrow.thickness)
                        .offset(x: placed.base.x, y: placed.base.y - half).blendMode(.destinationOut)
                }
                .compositingGroup()
                .accessibilityHidden(true)
            ZStack {
                Group {
                    switch state.action {
                    case .readMode: Image(systemName: "keyboard.chevron.compact.down").font(.system(size: 24))
                    case .sendAndRead: Image(systemName: "paperplane").font(.system(size: 24))
                    case .openScratchpad: WebIcon(name: .scratchpad, size: 24)
                    }
                }
                .accessibilityHidden(true)
                .position(x: placed.iconDistance * placed.direction.dx, y: half + placed.iconDistance * placed.direction.dy)
            }
            .frame(width: placed.length, height: PullArrow.thickness)
            .pullIndicator(PullArrowShape(angle: angle), outline: PullArrowShape(angle: angle, closed: false), progress: state.progress, armed: state.armed, pull: state.progress, gaugeOnlyWhenArmed: false)
            .offset(x: placed.base.x, y: placed.base.y - half)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityIdentifier("send-pull-arrow")
        }
        .allowsHitTesting(false)
    }
}

/// The arrow and where the button stands on screen, for the panel that stands in for the keys.
@MainActor
final class CoveredArrow: ObservableObject {
    @Published var drawing: PullArrowDrawing?
    @Published var buttonOrigin = CGPoint.zero
}

/// The panel that stands in for the system keyboard's keys while a pull runs (scratchpad.md SCRATCH-61c). The system draws it above the
/// app, so it draws the arrow again where the arrow lies on screen; both windows fill the screen, so their coordinates agree.
private struct CoverArrowLayer: View {
    @ObservedObject var arrow: CoveredArrow

    var body: some View {
        GeometryReader { geometry in
            if let drawing = arrow.drawing {
                let here = geometry.frame(in: .global)
                PullArrowView(drawing: drawing)
                    .accessibilityHidden(true)
                    .offset(x: arrow.buttonOrigin.x - here.minX, y: arrow.buttonOrigin.y - here.minY)
            }
        }
        .clipped()
    }
}

/// Holds the SwiftUI host of the layer, which must live as long as its view.
final class CoverArrowPanel: UIView {
    private let host: UIHostingController<CoverArrowLayer>

    @MainActor init(_ arrow: CoveredArrow) {
        host = UIHostingController(rootView: CoverArrowLayer(arrow: arrow))
        host.safeAreaRegions = []
        super.init(frame: .zero)
        host.view.backgroundColor = .clear
        host.view.frame = bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(host.view)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("CoverArrowPanel is made in code") }
}
