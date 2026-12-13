import SwiftUI

/// One terminal tab: the grid kept for the life of the app, and, while the tab is on screen, its event stream, its phone-size lease
/// and ordered input delivery (terminal.md "Event stream", "Connection state", "Phone-size viewport lease").
@MainActor
final class TerminalSession: ObservableObject {
    enum Input: Equatable { case text(String), key(String), paste(String), image(Data, type: String), scroll(lines: Int, col: Int, row: Int), mouse(col: Int, row: Int) }

    /// What is painted. It follows `live` except while a fit is active and the frame is not phone sized (TERM-135).
    private(set) var grid = GridModel()
    private let live = GridModel()
    @Published private(set) var revision = 0
    /// The stream is open and input is accepted.
    @Published private(set) var connected = false
    /// The pane shows "Output paused · connection lost" (TERM-32).
    @Published private(set) var lost = false
    @Published private(set) var fitActive = false
    let workspace: String
    let surface: String
    private let client: PokemuxClient
    let sizing: PhoneSizing
    private let onTree: (Tree) -> Void
    private let onSignedOut: () -> Void
    /// The shell watches the tab on screen: its connection (modifiers clear when it drops) and the fit toggle.
    var onConnection: ((Bool) -> Void)?
    private var streamTask: Task<Void, Never>?
    private var leaseTask: Task<Void, Never>?
    private var active = false, foreground = true
    private var wanted: StreamFit?
    private var fitted: StreamFit? { didSet { fitActive = fitted != nil; if fitted != oldValue { fittedAt = Date(); announcedMismatch = false } } }
    /// The grace of TERM-135 runs from the later of the fit becoming known and the phone asking for another size.
    private var fittedAt = Date(), wantedAt = Date(), announcedMismatch = false
    private var fitPendingOnStream = false
    private var paused = false
    private var menuStartedFit = false
    let reader = ReaderState()
    var reading = false
    var viewport: (offset: CGPoint, zoom: CGFloat?, following: Bool)?
    private var queuedBinding: String?
    private enum InputBinding: Equatable {
        case terminal, reader(String), unavailable

        var session: String? { if case .reader(let session) = self { session } else { nil } }
    }
    private var inputBinding: InputBinding {
        guard reading else { return .terminal }
        return reader.binding.map(InputBinding.reader) ?? .unavailable
    }

    func readerPage(_ fields: [String: String]) async throws -> ReaderPage {
        try await client.action("reader", workspace: workspace, surface: surface, fields, as: ReaderPage.self)
    }

    private var queue = [Input]()
    private var draining = false
    /// Inputs ever queued and ever finished (delivered or dropped), and the last finished input that failed; `deliver` waits on them.
    private var queued = 0, finished = 0, lastFailure = 0
    private var scrollsInFlight = 0, lastScrollStart = ContinuousClock.now
    private struct ScrollRun: Equatable { var sign: Int, col: Int, row: Int }
    private var lastScroll: ScrollRun?
    private var awaitingFrame = true
    @Published private var holdingFrame = false
    var updating: Bool { awaitingFrame || holdingFrame }
    private var liveStamp = 0, paintedStamp = 0
    /// The painted grid is the latest frame (a selection needs the screen as the terminal last drew it, TERM-107).
    var paintedIsCurrent: Bool { paintedStamp == liveStamp }
    private var waiters = [(after: Int, through: Int, resume: (Bool) -> Void)]()

    init(client: PokemuxClient, sizing: PhoneSizing, workspace: String, surface: String, onTree: @escaping (Tree) -> Void, onSignedOut: @escaping () -> Void) {
        self.client = client; self.sizing = sizing; self.workspace = workspace; self.surface = surface
        self.onTree = onTree; self.onSignedOut = onSignedOut
    }

    var hasWantedSize: Bool { wanted != nil }

    /// The Mac's update status, pushed when the stream opens and whenever it changes (NAV-105).
    var onUpdateStatus: ((UpdateStatus?) -> Void)?

    /// Shown in the app's one toast.
    var onToast: ((String) -> Void)?
    /// Called after a frame is painted.
    var onPaint: (() -> Void)?

    func toast(_ text: String) { onToast?(text) }

    /// Opens a held selection: a web address in the default browser app, a Mac file in Quick Look. A refusal shows as a toast (TERM-97).
    func open(_ reference: TerminalReference) {
        switch reference {
        case .url(let url): UIApplication.shared.open(url)
        case .path(let path): showFile(path, notAFile: nil)
        }
    }

    /// A tap on text that looks like a path (TERM-98a): the file opens when the Mac has it, and otherwise `notAFile` runs, the tap's ordinary effect.
    func openTapped(path: String, notAFile: @escaping () -> Void) {
        guard !showingFile else { return }
        showFile(path, notAFile: notAFile)
    }

    private var showingFile = false

    private func showFile(_ path: String, notAFile: (() -> Void)?) {
        showingFile = true
        Task { @MainActor in
            defer { showingFile = false }
            do {
                let data = try await client.file(workspace: workspace, surface: surface, path: path)
                try FilePreview.show(data, named: URL(fileURLWithPath: path).lastPathComponent, onPresent: { [weak self] in self?.view?.suspendSelection() }, onDismiss: { [weak self] in self?.view?.resumeSelection() })
            } catch PokemuxError.server(let status, _) where notAFile != nil && (status == 400 || status == 404) {
                notAFile?()
            } catch {
                toast(error.localizedDescription)
            }
        }
    }

    /// The lowercase text of the painted screen rows, scrollback excluded, with gaps as spaces, for sidebar search (TERM-27).
    var screenText: String { grid.plainScreenText }

    // MARK: Showing and hiding the tab

    /// The tab is on screen: its kept grid is already there, and a stream opens carrying the phone size (TERM-145).
    func activate() {
        guard !active else { return }
        active = true; paused = false
        guard streamTask == nil else { return }
        // The first stream of a launch waits for the layout's first measurement, so the request carries the phone size and the first frame
        // is already phone sized instead of the Mac's.
        if (sizing.known ?? wanted) == nil { awaitingSize = true } else { openStream() }
    }

    /// The tab left the screen: its stream closes and its fit is released; the grid stays (TERM-137).
    func deactivate() {
        guard active else { return }
        active = false
        awaitingSize = false
        streamTask?.cancel(); streamTask = nil
        leaseTask?.cancel(); leaseTask = nil
        setConnected(false)
        dropQueue()
        Task { await releaseFit() }
    }

    /// The app came back: reopen a stream that is gone, closed or reconnecting, and claim the phone size again (TERM-36, TERM-140).
    func foregrounded() {
        foreground = true
        guard active else { return }
        paused = false
        if streamTask == nil || !connected { openStream() } else { restartLease(claim: true) }
    }

    func backgrounded() {
        foreground = false
        leaseTask?.cancel(); leaseTask = nil
    }

    // MARK: Stream

    private struct FrameFailure: Error { let message: String }
    private struct StreamEnded: Error {}
    private var badFrameShown = false

    /// The tab is on screen but has not opened its stream: the layout has not measured the phone size yet.
    private var awaitingSize = false
    var hasStream: Bool { streamTask != nil }

    private func openStream() {
        awaitingSize = false
        streamTask?.cancel()
        fitted = nil
        fitPendingOnStream = false
        var query = [URLQueryItem]()
        if let known = sizing.known ?? wanted, !paused {
            query = known.query(clientId: sizing.clientId, generation: sizing.next())
            fitPendingOnStream = true
        }
        streamTask = Task { [weak self] in await self?.runStream(fit: query) }
    }

    private func runStream(fit: [URLQueryItem]) async {
        var lastEventId: String?
        var delay = 0.5
        while !Task.isCancelled {
            do {
                for try await event in client.events(workspace: workspace, surface: surface, fit: fit, lastEventId: lastEventId) {
                    if let id = event.id { lastEventId = id }
                    delay = 0.5; badFrameShown = false
                    do { try handle(event) } catch let ended as StreamEnded { throw ended } catch { throw FrameFailure(message: error.localizedDescription) }
                }
                throw StreamEnded()
            } catch let failure as FrameFailure {
                // The web reopens on the next tab render (TERM-37). Native has none, and a lost tab disables the inputs that would reopen it
                // (TERM-39), so a bad frame retries like a transport error, with its message shown once until a frame applies.
                guard !Task.isCancelled else { return }
                setConnected(false, lost: true); dropQueue()
                if !badFrameShown { toast(failure.message); badFrameShown = true }
            } catch PokemuxError.unauthorized {
                onSignedOut(); return
            } catch PokemuxError.server(let status, _) where status == 404 {
                // The Mac no longer has this tab. Only the tree says where the selection goes next, and applying it ends this session (NAV-68).
                guard !Task.isCancelled else { return }
                setConnected(false, lost: true); dropQueue()
                do { onTree(try await client.get("api/tree")) } catch PokemuxError.unauthorized { onSignedOut(); return } catch { toast(error.localizedDescription) }
            } catch {
                guard !Task.isCancelled else { return }
                setConnected(false, lost: true); dropQueue()
                if foreground { toast("Stream interrupted. Reconnecting…") }
                do { if try await !client.authenticated() { onSignedOut(); return } } catch { toast(error.localizedDescription) }
            }
            // The server sets no retry time; native waits 0.5 s, doubling to 5 s (terminal.md TERM-34).
            try? await Task.sleep(for: .seconds(delay))
            delay = min(delay * 2, 5)
        }
    }

    private func setConnected(_ value: Bool, lost isLost: Bool = false) {
        awaitingFrame = true
        connected = value
        lost = value ? false : (isLost || lost)
        onConnection?(value)
    }

    private struct PhoneFitEvent: Decodable { var columns: Int?, rows: Int?, error: String? }

    func handle(_ event: SSEEvent) throws {
        switch event.name {
        case "open":
            setConnected(true)
            restartLease(claim: !fitPendingOnStream)
        case "terminal.render_grid":
            let frame = try client.decode(RenderFrame.self, from: event.data)
            let changed = try live.apply(frame)
            guard changed || (awaitingFrame && live.matches(frame)) else { return }
            awaitingFrame = false
            if changed { liveStamp += 1 }
            paintIfPhoneSized()
        case "phone.fit":
            let answer = try client.decode(PhoneFitEvent.self, from: event.data)
            fitPendingOnStream = false
            if let message = answer.error { pause(); toast(message); return }
            if let columns = answer.columns, let rows = answer.rows { adopt(fit: StreamFit(columns: columns, rows: rows)) } else { paintIfPhoneSized() }
            restartLease(claim: false)
        case "workspace.updated":
            onTree(try client.decode(Tree.self, from: event.data))
        case "update.status":
            // A status that fails to read is shown and does not disconnect (TERM-38).
            do { onUpdateStatus?(try client.decode(UpdateStatus?.self, from: event.data)) } catch { toast(error.localizedDescription) }
        case "disconnected":
            throw StreamEnded()
        default:
            break
        }
    }

    /// The fit the lease or the stream settled on. A frame held back for not matching the old size is painted now: on an idle terminal no
    /// other frame comes to do it (TERM-135).
    func adopt(fit: StreamFit?) {
        let changed = fitted != fit
        fitted = fit
        if changed { paintIfPhoneSized() }
    }

    /// While a fit is active, a frame of another size is not painted: the last phone-sized frame stays until one matches (TERM-135).
    private func paintIfPhoneSized() {
        if let fitted, live.columns != fitted.columns || live.rows != fitted.rows {
            if FrameHold.holds(columns: live.columns, rows: live.rows, fitted: fitted, fittedFor: Date().timeIntervalSince(max(fittedAt, wantedAt))) {
                if !holdingFrame { holdingFrame = true }
                return
            }
            if !announcedMismatch { announcedMismatch = true; toast("cmux has not resized the terminal to the phone fit (\(live.columns) × \(live.rows), not \(fitted.columns) × \(fitted.rows))") }
        }
        if holdingFrame { holdingFrame = false }
        grid = live.snapshot()
        paintedStamp = liveStamp
        revision += 1
        onPaint?()
        if leaseTask == nil { restartLease(claim: fitted == nil) }
    }

    // MARK: Phone-size lease

    /// The size the layout asks for; a new size asks again (TERM-125).
    func setViewport(columns: Int, rows: Int) {
        let fit = StreamFit(columns: columns, rows: rows)
        sizing.known = fit
        guard wanted != fit else { return }
        wanted = fit
        wantedAt = Date()
        if awaitingSize { openStream(); return }
        restartLease(claim: true)
    }

    /// Fitting runs only while the tab is on screen, connected and visible, after a row has painted, not paused and not already pending
    /// on the stream (TERM-124).
    private func restartLease(claim: Bool) {
        leaseTask?.cancel(); leaseTask = nil
        guard active, connected, foreground, !paused, !fitPendingOnStream, live.rows > 0, let wanted else { return }
        leaseTask = Task { [weak self] in await self?.runLease(fit: wanted, claim: claim) }
    }

    private func pause() {
        paused = true; leaseTask?.cancel(); leaseTask = nil
        fitted = nil; paintIfPhoneSized()
    }

    private func runLease(fit: StreamFit, claim initialClaim: Bool) async {
        var claim = initialClaim
        let deadline = Date()
        var announcedSlow = false, announcedWaiting = false
        while !Task.isCancelled, connected, foreground {
            do {
                let answer = try await client.action("viewport", workspace: workspace, surface: surface,
                    ["client_id": sizing.clientId, "viewport_generation": sizing.next(), "viewport_columns": fit.columns, "viewport_rows": fit.rows, "claim": claim], as: ViewportAnswer.self)
                sizing.raise(to: answer.viewportGeneration ?? 0)
                announcedWaiting = false
                switch LeaseStep(answer) {
                case .released:
                    pause(); toast("cmux took back terminal sizing"); return
                case .pending:
                    let elapsed = Date().timeIntervalSince(deadline)
                    if elapsed >= 4, !announcedSlow { announcedSlow = true; toast("Still fitting the terminal to your phone…") }
                    try await Task.sleep(for: LeaseStep.pendingDelay(sinceDeadline: elapsed))
                case .fitted(let columns, let rows):
                    claim = false
                    let first = fitted == nil
                    adopt(fit: StreamFit(columns: columns ?? fit.columns, rows: rows ?? fit.rows))
                    if first {
                        if menuStartedFit { menuStartedFit = false; toast("Phone fit · \(fitted!.columns) × \(fitted!.rows)") }
                    }
                    try await Task.sleep(for: .milliseconds(2000))
                case .waiting, .cancelled, .failed:
                    break
                }
            } catch is CancellationError {
                return
            } catch PokemuxError.unauthorized {
                onSignedOut(); return
            } catch {
                switch LeaseStep(error: error) {
                case .cancelled: return
                case .failed(let message): pause(); toast(message); return
                default:
                    if !announcedWaiting { announcedWaiting = true; toast("Waiting for cmux to refit the phone terminal…") }
                    try? await Task.sleep(for: .milliseconds(2000))
                }
            }
        }
    }

    func releaseFit() async {
        let wasFitted = fitted != nil || wanted != nil
        fitted = nil
        guard wasFitted else { return }
        do {
            try await client.action("viewport", workspace: workspace, surface: surface,
                ["client_id": sizing.clientId, "viewport_generation": sizing.next(), "clear": true], as: PokemuxClient.Empty.self)
        } catch { if foreground { toast("Phone sizing will expire. \(error.localizedDescription)") } }
    }

    /// The menu's "Release phone sizing": stop fitting on this tab and show the latest frame (TERM-138).
    func releaseSizing() {
        pause()
        Task { await releaseFit() }
    }

    /// The menu's "Fit terminal to phone": start fitting at once, clearing a pause and any local zoom.
    func fitToPhone() {
        guard active, connected, wanted != nil else { toast("Wait for the terminal to connect"); return }
        paused = false; menuStartedFit = true
        view?.resetZoom()
        restartLease(claim: true)
    }

    // MARK: Input

    /// The view this session draws on, for actions that act on it (zoom).
    weak var view: TerminalContainerView?
    /// Called with the key after the server acknowledged it; the last-used shortcut follows it (floating.md FLOAT-53).
    var onKeyDelivered: ((String) -> Void)?

    /// The view keeps the cursor row in sight after typed input and sends, until the user scrolls (terminal.md TERM-82).
    var followsCursor = false

    /// Asked before an interrupt is sent: true means it was held back for the user to confirm (INPUT-33).
    var holdsInterrupt: ((TerminalSession) -> Bool)?

    /// Input is dropped, not queued, while the connection is down (INPUT-100).
    func send(_ input: Input) { send(input, binding: inputBinding) }

    private func send(_ input: Input, binding: InputBinding) {
        let steps = InputQueue.steps(input)
        if steps.count > 1 { for step in steps { send(step, binding: binding) }; return }
        queued += 1
        guard connected else { finish(1, failed: true); return }
        guard binding != .unavailable, queue.isEmpty || queuedBinding == binding.session else {
            toast("Wait for the agent to reconnect before sending.")
            finish(1, failed: true)
            return
        }
        if case .key(let key) = input, InputRouting.isInterrupt(key), holdsInterrupt?(self) == true { finish(1, failed: true); return }
        // Input other than a scroll or click ends any selection (the terminal resumes painting) and turns cursor following on (INPUT-25, TERM-82).
        switch input { case .scroll, .mouse: break; default: followsCursor = true; view?.closeSelection() }
        queuedBinding = binding.session
        queue.append(input)
        guard !draining else { return }
        draining = true
        Task { await drain() }
    }

    /// Sends the interrupt the user confirmed, past the gate.
    func sendConfirmedInterrupt() {
        let gate = holdsInterrupt
        holdsInterrupt = nil
        send(.key("Ctrl-C"))
        holdsInterrupt = gate
    }

    /// Queues inputs behind everything already queued and reports whether all of them were delivered.
    func deliver(_ inputs: [Input]) async -> Bool {
        await deliver(inputs, binding: inputBinding)
    }

    func pinDelivery() -> @MainActor ([Input]) async -> Bool {
        let binding = inputBinding
        return { await self.deliver($0, binding: binding) }
    }

    private func deliver(_ inputs: [Input], binding: InputBinding) async -> Bool {
        let after = queued
        for input in inputs { send(input, binding: binding) }
        let through = queued
        if finished >= through { return lastFailure <= after }   // dropped on the spot: nothing is left to wait for
        return await withCheckedContinuation { continuation in waiters.append((after, through, { continuation.resume(returning: $0) })) }
    }

    private func finish(_ count: Int, failed: Bool) {
        finished += count
        if failed { lastFailure = finished }
        let done = waiters.filter { $0.through <= finished }
        waiters.removeAll { $0.through <= finished }
        for waiter in done { waiter.resume(lastFailure <= waiter.after) }
    }

    /// Everything waiting is discarded unsent (INPUT-100).
    private func dropQueue() {
        guard !queue.isEmpty else { return }
        let dropped = queue.count
        queue.removeAll()
        finish(dropped, failed: true)
    }

    /// Waits until a wheel step may start: fewer than the allowed requests are in flight and the last step started long enough ago.
    private func waitForWheelSlot() async {
        while scrollsInFlight >= WheelPacing.maxInFlight { try? await Task.sleep(for: .milliseconds(5)) }
        let wait = WheelPacing.minGap - lastScrollStart.duration(to: .now)
        if wait > .zero { try? await Task.sleep(for: wait) }
    }

    /// A failed action marks the connection lost and opens a fresh stream; what was waiting is not sent after it (TERM-39).
    private func lostConnection(_ error: Error) {
        dropQueue()
        if case PokemuxError.unauthorized = error { onSignedOut(); return }
        setConnected(false, lost: true)
        toast(error.localizedDescription)
        if active { openStream() }
    }

    /// A new touch drops the wheel steps still waiting to be sent (GEST-59).
    func dropQueuedScrolls() {
        let before = queue.count
        queue.removeAll { if case .scroll = $0 { true } else { false } }
        finish(before - queue.count, failed: false)
    }

    private func drain() async {
        while !queue.isEmpty {
            if case .scroll(let lines, let col, let row)? = queue.first {
                let binding = queuedBinding
                queue.removeFirst()
                // A reversal or a step for another cell waits until every earlier step has been answered, so overlapping requests cannot swap them.
                if let last = lastScroll, last != ScrollRun(sign: lines.signum(), col: col, row: row) { while scrollsInFlight > 0 { try? await Task.sleep(for: .milliseconds(5)) } }
                lastScroll = ScrollRun(sign: lines.signum(), col: col, row: row)
                await waitForWheelSlot()
                scrollsInFlight += 1
                lastScrollStart = .now
                Task {
                    var fields: [String: Any] = ["delta_lines": lines, "col": col, "row": row]
                    fields["reader_session"] = binding
                    do { try await client.action("scroll", workspace: workspace, surface: surface, fields, as: PokemuxClient.Empty.self); finish(1, failed: false) }
                    catch { finish(1, failed: true); lostConnection(error) }
                    scrollsInFlight -= 1
                }
                continue
            }
            // Anything but a wheel step goes after the steps before it have been answered.
            while scrollsInFlight > 0 { try? await Task.sleep(for: .milliseconds(5)) }
            guard !queue.isEmpty else { break }
            let before = queue.count
            let binding = queuedBinding
            let next = InputQueue.takeNext(from: &queue)
            let taken = before - queue.count
            func deliverAction(_ action: String, _ fields: [String: Any]) async throws {
                var payload = fields
                payload["reader_session"] = binding
                try await client.action(action, workspace: workspace, surface: surface, payload, as: PokemuxClient.Empty.self)
            }
            do {
                switch next {
                case .text(let text): try await deliverAction("input", ["text": text])
                case .key(let key):
                    try await deliverAction("key", ["key": key])
                    onKeyDelivered?(key)
                case .paste(let text): try await deliverAction("paste", ["text": text])
                case .scroll: break
                case .mouse(let col, let row): try await deliverAction("mouse", ["col": col, "row": row])
                case .image(let data, let type): try await client.uploadImage(data, contentType: type, workspace: workspace, surface: surface, readerSession: binding)
                }
                finish(taken, failed: false)
            } catch {
                if case .image = next, case PokemuxError.server(let code, let message) = error, (400..<500).contains(code), code != 401 {
                    // The server refused this image (type or size); nothing reached the terminal, so the rest still goes (INPUT-97).
                    finish(taken, failed: true)
                    toast(message)
                    continue
                }
                finish(taken, failed: true)
                lostConnection(error)
            }
        }
        draining = false
    }
}
