import QuartzCore
import SwiftUI

/// The Remote Desktop screen's life: the connection to the Mac's screen stream, what it shows, and where typed input goes (desktop.md).
@MainActor
final class DesktopSession: ObservableObject, InputTarget {
    /// The status box text; empty hides it (DESK-6).
    @Published private(set) var status = ""
    /// The first frame was drawn: the cursor shows and keys are enabled (DESK-6).
    @Published private(set) var ready = false

    /// The Mac's picture, drawn by the stage.
    let canvas = CALayer()
    var onLayout: ((DesktopPointer.View) -> Void)?
    var onReadyChange: ((Bool) -> Void)?
    /// Called with the key after it went to the Mac; the last-used shortcut follows it (floating.md FLOAT-53).
    var onKeyDelivered: ((String) -> Void)?

    private struct Pending { let generation: UInt32, sequence: UInt32; let size: Int; let arrived: Double }

    static let firstRetryDelay = 0.5, longestRetryDelay = 5.0

    private let client: PokemuxClient
    private var pointer: DesktopPointer!
    private var socket: DesktopSocket?
    private var decoder: DesktopDecoder?
    private var epoch = 0, attempt = 0
    private var generation: UInt32 = 0, sequence: UInt32 = 0, bytesInFlight = 0
    private var pending: [UInt64: Pending] = [:]
    private var retryTask: Task<Void, Never>?
    private var ticker: Timer?
    private var tail: Task<Bool, Never> = Task { true }
    private var canvasSize = CGSize(width: 1280, height: 720), stageSize = CGSize.zero
    private var closed = false

    init(client: PokemuxClient, sensitivity: @escaping () -> (pan: Double, pinch: Double)) {
        self.client = client
        canvas.magnificationFilter = .linear
        canvas.contentsGravity = .resize
        pointer = DesktopPointer(sensitivity: sensitivity, send: { [weak self] input in self?.emitPointer(input) }, view: { [weak self] view in self?.onLayout?(view) })
    }

    // MARK: Stage

    func layoutStage(_ size: CGSize) {
        stageSize = size
        pointer.resize(width: canvasSize.width, height: canvasSize.height, visibleWidth: size.width, visibleHeight: size.height)
    }

    func toggleZoom() { pointer.toggleZoom() }

    func touchDown(_ id: Int, _ point: CGPoint, at time: TimeInterval) {
        pointer.down(id, x: point.x, y: point.y, at: time)
        ticker = ticker ?? Timer.scheduledTimer(withTimeInterval: 0.016, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func touchMove(_ id: Int, _ point: CGPoint, at time: TimeInterval) { pointer.move(id, x: point.x, y: point.y, at: time) }

    func touchUp(_ id: Int, _ point: CGPoint, at time: TimeInterval) {
        pointer.up(id, x: point.x, y: point.y, at: time)
        if !pointer.isTouching { stopTicker() }
    }

    func touchCancel() {
        pointer.cancel()
        stopTicker()
    }

    private func tick() { pointer.tick(at: ProcessInfo.processInfo.systemUptime) }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    // MARK: Connection (DESK-1 to DESK-10)

    /// Opening the screen takes control from any other viewer.
    func open() { connect(take: true) }

    func foregrounded() { if !closed { connect(take: true) } }

    func backgrounded() { disconnect() }

    func close() {
        closed = true
        disconnect()
    }

    private func connect(take: Bool) {
        disconnect()
        let epoch = self.epoch
        status = "Connecting to your Mac…"
        Task {
            do {
                try await client.startDesktop()
                guard epoch == self.epoch else { return }
                openSocket(take: take, epoch: epoch)
            } catch {
                if epoch == self.epoch { fail(error.localizedDescription) }
            }
        }
    }

    private func openSocket(take: Bool, epoch: Int) {
        let socket = DesktopSocket(
            onMessage: { [weak self] data in self?.receive(data, epoch: epoch) },
            onClose: { [weak self] code, errored in
                guard let self, epoch == self.epoch else { return }
                if code == 4001 { fail("Control moved to another viewer. Leave Desktop and open it again to take control back.", retry: false) }
                else { fail(errored ? "Desktop connection failed. Check the Mac bridge log." : "Desktop disconnected.") }
            })
        self.socket = socket
        socket.open(client.desktopSocketRequest(take: take), configuration: client.sessionConfiguration)
    }

    private func receive(_ data: Data, epoch: Int) {
        guard epoch == self.epoch else { return }
        do {
            switch try DesktopWire.parse(data) {
            case .cursor: return
            case .frame(let frame): try accept(frame, epoch: epoch)
            case .controlReady, .inputResponse, .clipboard: throw DesktopError("Unexpected desktop message")
            }
        } catch { fail(error.localizedDescription) }
    }

    private func accept(_ frame: DesktopFrame, epoch: Int) throws {
        if generation == 0 {
            guard frame.keyframe, frame.sequence == 1 else { throw DesktopError("Desktop stream did not start with a keyframe") }
            generation = frame.generation
        }
        guard frame.generation == generation, frame.sequence == sequence + 1, pending.count < 360, bytesInFlight + frame.picture.count <= DesktopWire.maxBytesInFlight else {
            throw DesktopError("Desktop stream lost frame order")
        }
        sequence = frame.sequence
        bytesInFlight += frame.picture.count
        pending[frame.timestamp] = Pending(generation: frame.generation, sequence: frame.sequence, size: frame.picture.count, arrived: ProcessInfo.processInfo.systemUptime)
        if decoder == nil {
            canvasSize = CGSize(width: frame.width, height: frame.height)
            layoutStage(stageSize)
            decoder = DesktopDecoder(
                onPicture: { [weak self] buffer, stamp in
                    guard let self, epoch == self.epoch else { return }
                    draw(buffer, stamp: stamp)
                },
                onError: { [weak self] message in
                    guard let self, epoch == self.epoch else { return }
                    fail(message)
                })
        }
        try decoder?.decode(frame)
    }

    private func draw(_ buffer: CVPixelBuffer, stamp: UInt64) {
        guard let frame = pending.removeValue(forKey: stamp) else { return fail("Desktop frame has no matching timestamp") }
        guard let surface = CVPixelBufferGetIOSurface(buffer)?.takeUnretainedValue() else { return fail("Desktop frame has no picture") }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        canvas.contents = surface
        CATransaction.commit()
        bytesInFlight -= frame.size
        socket?.send(DesktopWire.ack(generation: frame.generation, sequence: frame.sequence, waitMilliseconds: (ProcessInfo.processInfo.systemUptime - frame.arrived) * 1000))
        if !ready {
            ready = true
            attempt = 0
            status = ""
            onReadyChange?(true)
        }
    }

    /// A failure shows its message and, unless `retry` is false, tries again after 0.5 s, doubling to 5 s (DESK-9).
    private func fail(_ message: String, retry: Bool = true) {
        disconnect()
        guard retry else { status = message; return }
        status = Self.retryStatus(message)
        let delay = Self.retryDelay(attempt: attempt)
        attempt += 1
        retryTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            self?.connect(take: false)
        }
    }

    private func disconnect() {
        retryTask?.cancel()
        retryTask = nil
        pointer.cancel()
        stopTicker()
        epoch += 1
        let wasReady = ready
        ready = false
        socket?.close()
        socket = nil
        decoder?.invalidate()
        decoder = nil
        generation = 0; sequence = 0; bytesInFlight = 0
        pending.removeAll()
        if wasReady { onReadyChange?(false) }
    }

    // MARK: Input (DESK-11)

    /// Pointer events go out at once, or are dropped while the screen is not ready.
    private func emitPointer(_ input: DesktopInput) {
        do { try emit(input) } catch { fail(error.localizedDescription) }
    }

    @discardableResult
    private func emit(_ input: DesktopInput) throws -> Bool {
        guard ready, generation != 0, let socket, socket.isOpen else { return false }
        socket.send(try DesktopWire.encode(input, generation: generation))
        return true
    }

    func send(_ input: TerminalSession.Input) {
        Task { _ = await deliver([input]) }
    }

    /// Each delivery waits for the one before it, and a failure shows its message without stopping the ones after it.
    func deliver(_ inputs: [TerminalSession.Input]) async -> Bool {
        let before = tail
        let delivery = Task { [weak self] () -> Bool in
            _ = await before.value
            guard let self else { return false }
            return await deliverNow(inputs)
        }
        tail = delivery
        return await delivery.value
    }

    private func deliverNow(_ inputs: [TerminalSession.Input]) async -> Bool {
        let epoch = self.epoch
        do {
            for input in inputs {
                guard ready, epoch == self.epoch else { throw DesktopError("Desktop is not connected") }
                switch input {
                case .key(let name):
                    for event in try DesktopWire.chord(Self.chord(name)) { try emit(event) }
                    onKeyDelivered?(name)
                case .text(let text):
                    for event in try DesktopWire.text(text) { try emit(event) }
                case .paste(let text):
                    try await client.setDesktopClipboard(text)
                    guard ready, epoch == self.epoch else { return false }
                    for event in try DesktopWire.chord("Meta+v") { try emit(event) }
                case .image, .scroll, .mouse:
                    throw DesktopError("This action is unavailable in Desktop view")
                }
            }
            return true
        } catch {
            status = error.localizedDescription
            return false
        }
    }

    /// The message, its trailing periods and ellipsis made one period, then " Reconnecting…" (DESK-9).
    static func retryStatus(_ message: String) -> String {
        String(message.reversed().drop { $0 == "." || $0 == "…" }.reversed()) + ". Reconnecting…"
    }

    /// 0.5 s after the first failure, doubling to 5 s (DESK-9).
    static func retryDelay(attempt: Int) -> Double { min(longestRetryDelay, firstRetryDelay * pow(2, Double(attempt))) }

    private static let chordPattern = try! NSRegularExpression(pattern: #"^((?:(?:Ctrl|Alt|Shift|Meta|Cmd|Super)[+-])+)(.+)$"#, options: .caseInsensitive)

    /// A strip key's name as a chord the relay takes: `Ctrl-C` is `Ctrl+c` (a single capital after modifiers is the plain letter).
    static func chord(_ name: String) -> String {
        let range = NSRange(name.startIndex..., in: name)
        guard let match = chordPattern.firstMatch(in: name, range: range), let held = Range(match.range(at: 1), in: name), let key = Range(match.range(at: 2), in: name) else { return name }
        let base = String(name[key])
        let single = base.count == 1 && base.first!.isASCII && base.first!.isUppercase
        return name[held].replacingOccurrences(of: "-", with: "+") + (single ? base.lowercased() : base)
    }
}
