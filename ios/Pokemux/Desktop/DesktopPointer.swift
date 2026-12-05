import Foundation

/// The Remote Desktop stage as a touchpad (desktop.md DESK-12 to DESK-25). Touch times are in seconds. Two things happen later than a touch
/// and are driven by `tick(at:)`: the hold look after half a second, and a pair of fingers whose gesture is decided a frame after one moves.
final class DesktopPointer {
    struct View: Equatable {
        var left = 0.0, top = 0.0, width = 0.0, height = 0.0, zoom = 1.0
        var pointerX = 0.5, pointerY = 0.5
        var holding = false, dragging = false
    }

    private struct Contact { let id: Int; var x: Double; var y: Double; let startX: Double, startY: Double; let at: Double; var moved = false }
    private struct Multi {
        var origins: [Int: (x: Double, y: Double)]
        var distance: Double, x: Double, y: Double, zoom: Double, scrollX: Double, scrollY: Double
        var mode: Mode?
        var moved = false
    }
    private enum Mode { case zoom, scroll }

    static let holdDelay = 0.5
    private static let moveThreshold = 6.0, pairDelay = 0.016, scrollStep = 12.0

    private let send: (DesktopInput) -> Void
    private let view: (View) -> Void
    private let sensitivity: () -> (pan: Double, pinch: Double)
    private var contacts: [Contact] = []
    private var multi: Multi?
    private var holdDue: (id: Int, at: Double)?
    private var pairDue: Double?
    private var width = 0.0, height = 0.0, visibleWidth = 0.0, visibleHeight = 0.0
    private var image: View?

    private(set) var x = 0.5, y = 0.5, zoom = 1.0
    private(set) var holding = false, dragging = false
    var isTouching: Bool { !contacts.isEmpty }

    init(sensitivity: @escaping () -> (pan: Double, pinch: Double), send: @escaping (DesktopInput) -> Void, view: @escaping (View) -> Void) {
        self.sensitivity = sensitivity; self.send = send; self.view = view
    }

    private func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double { max(low, min(high, value)) }

    func resize(width: Double, height: Double, visibleWidth: Double, visibleHeight: Double) {
        self.width = width; self.height = height; self.visibleWidth = visibleWidth; self.visibleHeight = visibleHeight
        paint()
    }

    /// DESK-13: the largest copy of the screen that fits, times the zoom, panned to keep the pointer centered but never past an edge.
    private func paint() {
        guard width > 0, visibleWidth > 0, visibleHeight > 0 else { return }
        let fit = min(visibleWidth / width, visibleHeight / height)
        let imageWidth = width * fit * zoom, imageHeight = height * fit * zoom
        let limitX = max(0, (imageWidth - visibleWidth) / 2), limitY = max(0, (imageHeight - visibleHeight) / 2)
        let panX = clamp(imageWidth * (0.5 - x), -limitX, limitX), panY = clamp(imageHeight * (0.5 - y), -limitY, limitY)
        let next = View(left: (visibleWidth - imageWidth) / 2 + panX, top: (visibleHeight - imageHeight) / 2 + panY, width: imageWidth, height: imageHeight,
                        zoom: zoom, pointerX: x, pointerY: y, holding: holding, dragging: dragging)
        image = next
        view(next)
    }

    private func click(_ button: Int) {
        send(.buttonDown(button: button, x: x, y: y))
        send(.buttonUp(button: button, x: x, y: y))
    }

    func tick(at now: Double) {
        if let due = holdDue, now >= due.at {
            holdDue = nil
            if contacts.count == 1, contacts.first(where: { $0.id == due.id })?.moved == false { holding = true; paint() }
        }
        if let due = pairDue, now >= due { updateMulti() }
    }

    func down(_ id: Int, x touchX: Double, y touchY: Double, at: Double) {
        holdDue = nil; holding = false; paint()
        let contact = Contact(id: id, x: touchX, y: touchY, startX: touchX, startY: touchY, at: at)
        if let index = contacts.firstIndex(where: { $0.id == id }) { contacts[index] = contact } else { contacts.append(contact) }
        if contacts.count == 1 {
            dragging = false; multi = nil
            holdDue = (id, at + Self.holdDelay)
        }
        if contacts.count == 2 {
            let a = contacts[0], b = contacts[1]
            multi = Multi(origins: Dictionary(uniqueKeysWithValues: contacts.map { ($0.id, ($0.x, $0.y)) }), distance: hypot(a.x - b.x, a.y - b.y),
                          x: (a.x + b.x) / 2, y: (a.y + b.y) / 2, zoom: zoom, scrollX: (a.x + b.x) / 2, scrollY: (a.y + b.y) / 2)
            if dragging { send(.buttonUp(button: 1, x: x, y: y)); dragging = false }
        }
    }

    func move(_ id: Int, x touchX: Double, y touchY: Double, at: Double) {
        guard let index = contacts.firstIndex(where: { $0.id == id }) else { return }
        let dx = touchX - contacts[index].x, dy = touchY - contacts[index].y
        var firstMove = !contacts[index].moved
        contacts[index].x = touchX; contacts[index].y = touchY
        if hypot(touchX - contacts[index].startX, touchY - contacts[index].startY) > Self.moveThreshold { contacts[index].moved = true }
        if multi != nil, contacts.count == 1 { multi = nil; contacts[index].moved = true; firstMove = false }
        if let current = multi {
            guard contacts.count == 2 else { return }
            let allMoved = contacts.allSatisfy { contact in
                guard let origin = current.origins[contact.id] else { return false }
                return hypot(contact.x - origin.x, contact.y - origin.y) > Self.moveThreshold
            }
            if current.mode != nil || allMoved { updateMulti() } else if pairDue == nil { pairDue = at + Self.pairDelay }
            return
        }
        guard let image, contacts[index].moved else { return }
        if !dragging, firstMove, at - contacts[index].at >= Self.holdDelay {
            dragging = true
            send(.buttonDown(button: 1, x: x, y: y))
        }
        let speed = sensitivity().pan
        self.x = clamp(x + dx / image.width * speed, 0, 1)
        self.y = clamp(y + dy / image.height * speed, 0, 1)
        send(.pointerMove(x: x, y: y))
        paint()
    }

    private func updateMulti() {
        pairDue = nil
        guard var m = multi, contacts.count == 2 else { return }
        let a = contacts[0], b = contacts[1]
        let distance = hypot(a.x - b.x, a.y - b.y), cx = (a.x + b.x) / 2, cy = (a.y + b.y) / 2
        if m.mode == nil {
            let travel = hypot(cx - m.x, cy - m.y), stretch = abs(distance - m.distance)
            if stretch > max(12, m.distance * 0.12), stretch > travel * 1.35 { m.mode = .zoom } else if travel > 10 { m.mode = .scroll }
        }
        if m.mode == .zoom {
            zoom = clamp(m.zoom * pow(distance / m.distance, sensitivity().pinch), 1, 6)
            paint()
        }
        if m.mode == .scroll {
            let verticalSteps = Int(((cy - m.scrollY) / Self.scrollStep).rounded(.towardZero))
            if verticalSteps != 0 {
                send(.wheel(horizontal: false, delta: Int(clamp(Double(-verticalSteps * 120), -1200, 1200)), x: x, y: y))
                m.scrollY += Double(verticalSteps) * Self.scrollStep
            }
            let horizontalSteps = Int(((cx - m.scrollX) / Self.scrollStep).rounded(.towardZero))
            if horizontalSteps != 0 {
                send(.wheel(horizontal: true, delta: Int(clamp(Double(-horizontalSteps * 120), -1200, 1200)), x: x, y: y))
                m.scrollX += Double(horizontalSteps) * Self.scrollStep
            }
        }
        m.moved = m.moved || m.mode != nil
        multi = m
    }

    func up(_ id: Int, x touchX: Double, y touchY: Double, at: Double) {
        holdDue = nil
        guard let index = contacts.firstIndex(where: { $0.id == id }) else { return }
        updateMulti()
        let contact = contacts.remove(at: index)
        if let current = multi {
            if contacts.isEmpty {
                if !current.moved { click(3) }
                multi = nil
            }
            return
        }
        if dragging { send(.buttonUp(button: 1, x: x, y: y)) } else if !contact.moved { click(at - contact.at >= Self.holdDelay ? 3 : 1) }
        holding = false; dragging = false
        paint()
    }

    func cancel() {
        holdDue = nil; pairDue = nil
        contacts.removeAll(); multi = nil
        dragging = false; holding = false
        send(.releaseAll)
        paint()
    }

    func toggleZoom() {
        zoom = zoom == 1 ? 2 : 1
        paint()
    }

    /// The pointer's position on screen, for the client to draw its cursor.
    var imageFrame: View? { image }
}
