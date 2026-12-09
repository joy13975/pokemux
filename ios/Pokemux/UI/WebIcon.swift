import SwiftUI

/// The web client's line icons (Lucide shapes and its own key glyphs in index.html), drawn from the same SVG path data on a 24 × 24
/// grid, so the two clients show identical icons. `.icon` strokes at 1.7, keys at 1.8 and Shift at 2, with round caps and joins.
struct WebIcon: View {
    enum Name {
        case shortcuts, scratchpad, keyboard, command, shift, capsLock, branch, search, lock, inbox, host, pin, pinOff, tabNext, tabPrevious
        case key(String)
    }

    let name: Name
    var size: CGFloat = 18
    var lineWidth: CGFloat = 1.7

    var body: some View {
        Self.path(name).stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            .frame(width: 24, height: 24)
            .scaleEffect(size / 24)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    /// `paths` in index.html's key labels.
    static let keyPaths: [String: String] = [
        "Tab": "M3 12h15m-5-5 5 5-5 5M21 5v14", "Ctrl": "m5 16 7-8 7 8", "Alt": "M3 5h5l8 14h5M3 19h7M14 5h7",
        "Del": "M3 5h12l7 7-7 7H3zM7 9l6 6m0-6-6 6", "←": "M20 12H4m6-6-6 6 6 6", "→": "M4 12h16m-6-6 6 6-6 6",
        "↑": "M12 20V4m-6 6 6-6 6 6", "↓": "M12 4v16m-6-6 6 6 6-6",
    ]

    static func path(_ name: Name) -> Path {
        switch name {
        case .shortcuts: rects([(4, 4, 6, 6, 1), (14, 4, 6, 6, 1), (4, 14, 6, 6, 1), (14, 14, 6, 6, 1)])
        case .scratchpad: rects([(5, 3, 14, 18, 2)]) + SVGPath.parse("M9 8h6m-6 4h6m-6 4h4")
        case .keyboard: rects([(2.5, 6, 19, 12, 2)]) + SVGPath.parse("M6.5 10h.5m4.75 0h.5m4.75 0h.5M8 14h8")
        case .command: SVGPath.parse("M15 6v12a3 3 0 1 0 3-3H6a3 3 0 1 0 3 3V6a3 3 0 1 0-3 3h12a3 3 0 1 0-3-3")
        case .shift: SVGPath.parse("M9 19a1 1 0 0 0 1 1h4a1 1 0 0 0 1-1v-6a1 1 0 0 1 1-1h3.293a.707.707 0 0 0 .5-1.207l-7.086-7.086a1 1 0 0 0-1.414 0l-7.086 7.086a.707.707 0 0 0 .5 1.207H8a1 1 0 0 1 1 1z")
        case .capsLock: SVGPath.parse("M14 16a1 1 0 0 0 1-1v-2a1 1 0 0 1 1-1h3.293a.707.707 0 0 0 .5-1.207l-6.939-6.939a1.207 1.207 0 0 0-1.708 0l-6.94 6.94a.707.707 0 0 0 .5 1.206H8a1 1 0 0 1 1 1v2a1 1 0 0 0 1 1zM9 20h6")
        case .branch: circles([(6, 5, 2), (18, 5, 2), (6, 19, 2)]) + SVGPath.parse("M6 7v10M18 7v2c0 4-12 1-12 6")
        case .search: circles([(10, 10, 6)]) + SVGPath.parse("m15 15 6 6")
        case .lock: rects([(5, 10, 14, 11, 2)]) + SVGPath.parse("M8 10V7a4 4 0 0 1 8 0v3M12 14v3")
        case .inbox: SVGPath.parse("M4 4h16l2 11v5H2v-5L4 4ZM2 15h6l2 3h4l2-3h6")
        case .host: rects([(3, 3, 18, 13, 2)]) + SVGPath.parse("M8 21h8M12 16v5")
        case .pin: SVGPath.parse("M12 17v5M9 10.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 5 15.24V16a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-.76a2 2 0 0 0-1.11-1.79l-1.78-.9A2 2 0 0 1 15 10.76V7a1 1 0 0 1 1-1 2 2 0 0 0 0-4H8a2 2 0 0 0 0 4 1 1 0 0 1 1 1z")
        case .pinOff: SVGPath.parse("M12 17v5M15 9.34V7a1 1 0 0 1 1-1 2 2 0 0 0 0-4H7.89m-5.89 0 20 20M9 9v1.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 5 15.24V16a1 1 0 0 0 1 1h11")
        // A browser window whose tab row and arrow point at the neighbouring tab (the tab swipe chip, GEST-13).
        case .tabNext: SVGPath.parse("M3 6Q3 4 5 4H19Q21 4 21 6V18Q21 20 19 20H5Q3 20 3 18Z M3 10H5L6.5 7H11L12.5 10H21 M15.5 7H18.5 M7.5 15H17 M14.5 12.5L17 15L14.5 17.5")
        case .tabPrevious: SVGPath.parse("M21 6Q21 4 19 4H5Q3 4 3 6V18Q3 20 5 20H19Q21 20 21 18Z M21 10H19L17.5 7H13L11.5 10H3 M8.5 7H5.5 M16.5 15H7 M9.5 12.5L7 15L9.5 17.5")
        case .key(let key):
            switch key {
            case "Shift": path(.shift)
            case "Cmd": path(.command)
            default:
                if let data = keyPaths[key] { SVGPath.parse(data) } else { fatalError("No icon for key \(key)") }
            }
        }
    }

    private static func rects(_ items: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)]) -> Path {
        var path = Path()
        for (x, y, w, h, r) in items { path.addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h), cornerSize: CGSize(width: r, height: r)) }
        return path
    }

    private static func circles(_ items: [(CGFloat, CGFloat, CGFloat)]) -> Path {
        var path = Path()
        for (x, y, r) in items { path.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
        return path
    }
}

private func + (lhs: Path, rhs: Path) -> Path {
    var path = lhs
    path.addPath(rhs)
    return path
}

/// SVG path data (M L H V C S Q A Z, absolute and relative) to a SwiftUI path.
enum SVGPath {
    static func parse(_ data: String) -> Path {
        var tokens = tokenize(data)[...]
        var path = Path()
        var current = CGPoint.zero, start = CGPoint.zero, lastControl: CGPoint?
        var command: Character = "M"
        func number() -> CGFloat {
            guard case .number(let value)? = tokens.popFirst() else { fatalError("SVG path \(data): expected a number") }
            return value
        }
        func point(_ relative: Bool) -> CGPoint {
            let x = number(), y = number()
            return relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
        }
        while let token = tokens.first {
            if case .command(let next) = token { command = next; tokens.removeFirst() }
            let relative = command.isLowercase
            switch command.uppercased() {
            case "M":
                current = point(relative); start = current; path.move(to: current)
                command = relative ? "l" : "L"; lastControl = nil
            case "L": current = point(relative); path.addLine(to: current); lastControl = nil
            case "H": let x = number(); current.x = relative ? current.x + x : x; path.addLine(to: current); lastControl = nil
            case "V": let y = number(); current.y = relative ? current.y + y : y; path.addLine(to: current); lastControl = nil
            case "C":
                let c1 = point(relative), c2 = point(relative), end = point(relative)
                path.addCurve(to: end, control1: c1, control2: c2); current = end; lastControl = c2
            case "S":
                let c1 = lastControl.map { CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                let c2 = point(relative), end = point(relative)
                path.addCurve(to: end, control1: c1, control2: c2); current = end; lastControl = c2
            case "Q":
                let c = point(relative), end = point(relative)
                path.addQuadCurve(to: end, control: c); current = end; lastControl = c
            case "A":
                let rx = number(), ry = number(), rotation = number(), large = number() != 0, sweep = number() != 0
                let end = point(relative)
                arc(&path, from: current, to: end, rx: rx, ry: ry, rotation: rotation, large: large, sweep: sweep)
                current = end; lastControl = nil
            case "Z":
                path.closeSubpath(); current = start; lastControl = nil
                if case .number? = tokens.first { fatalError("SVG path \(data): number after Z") }
            default: fatalError("SVG path \(data): unsupported command \(command)")
            }
        }
        return path
    }

    private enum Token { case command(Character), number(CGFloat) }

    /// Numbers may run together (`.5.5`, `1-2`); arc flags are single digits but the paths used here always separate them.
    private static func tokenize(_ data: String) -> [Token] {
        var tokens = [Token](), number = ""
        func flush() { if !number.isEmpty { tokens.append(.number(CGFloat(Double(number)!))); number = "" } }
        for character in data {
            if character.isLetter, character != "e" { flush(); tokens.append(.command(character)) }
            else if character == "-" { if number.last != "e" { flush() }; number.append(character) }
            else if character == "." { if number.contains(".") { flush() }; number.append(character) }
            else if character.isNumber || character == "e" { number.append(character) }
            else { flush() }
        }
        flush()
        return tokens
    }

    /// The SVG endpoint arc as cubic curves (SVG 1.1 implementation notes F.6).
    private static func arc(_ path: inout Path, from p0: CGPoint, to p1: CGPoint, rx: CGFloat, ry: CGFloat, rotation: CGFloat, large: Bool, sweep: Bool) {
        guard rx != 0, ry != 0, p0 != p1 else { path.addLine(to: p1); return }
        var rx = abs(rx), ry = abs(ry)
        let phi = rotation * .pi / 180, cosPhi = cos(phi), sinPhi = sin(phi)
        let dx = (p0.x - p1.x) / 2, dy = (p0.y - p1.y) / 2
        let x1 = cosPhi * dx + sinPhi * dy, y1 = -sinPhi * dx + cosPhi * dy
        let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if lambda > 1 { rx *= sqrt(lambda); ry *= sqrt(lambda) }
        let numerator = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let denominator = rx * rx * y1 * y1 + ry * ry * x1 * x1
        var factor = sqrt(max(0, numerator / denominator))
        if large == sweep { factor = -factor }
        let cx1 = factor * rx * y1 / ry, cy1 = -factor * ry * x1 / rx
        let cx = cosPhi * cx1 - sinPhi * cy1 + (p0.x + p1.x) / 2, cy = sinPhi * cx1 + cosPhi * cy1 + (p0.y + p1.y) / 2
        func angle(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
            let sign: CGFloat = ux * vy - uy * vx < 0 ? -1 : 1
            return sign * acos(max(-1, min(1, (ux * vx + uy * vy) / (hypot(ux, uy) * hypot(vx, vy)))))
        }
        let theta = angle(1, 0, (x1 - cx1) / rx, (y1 - cy1) / ry)
        var delta = angle((x1 - cx1) / rx, (y1 - cy1) / ry, (-x1 - cx1) / rx, (-y1 - cy1) / ry)
        if !sweep, delta > 0 { delta -= 2 * .pi } else if sweep, delta < 0 { delta += 2 * .pi }
        let segments = Int(ceil(abs(delta) / (.pi / 2)))
        let step = delta / CGFloat(segments), k = 4 / 3 * tan(step / 4)
        func at(_ t: CGFloat) -> (CGPoint, CGPoint) {
            let x = rx * cos(t), y = ry * sin(t), tx = -rx * sin(t), ty = ry * cos(t)
            return (CGPoint(x: cx + cosPhi * x - sinPhi * y, y: cy + sinPhi * x + cosPhi * y), CGPoint(x: cosPhi * tx - sinPhi * ty, y: sinPhi * tx + cosPhi * ty))
        }
        var t = theta
        for _ in 0..<segments {
            let (a, da) = at(t), (b, db) = at(t + step)
            path.addCurve(to: b, control1: CGPoint(x: a.x + k * da.x, y: a.y + k * da.y), control2: CGPoint(x: b.x - k * db.x, y: b.y - k * db.y))
            t += step
        }
    }
}
