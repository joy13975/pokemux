import SwiftUI

/// One open tab: its event stream, the grid it draws, the phone-size lease, and ordered input delivery.
@MainActor
final class TerminalSession: ObservableObject {
    enum Input: Equatable { case text(String), key(String), paste(String), scroll(lines: Int, col: Int, row: Int), mouse(col: Int, row: Int) }

    let grid = GridModel()
    @Published private(set) var revision = 0
    @Published private(set) var status: String?
    let workspace: String
    let surface: String
    private let client: PokemuxClient
    private let onTree: (Tree) -> Void
    private let onSignedOut: () -> Void
    private var streamTask: Task<Void, Never>?
    private var leaseTask: Task<Void, Never>?
    private var size: (columns: Int, rows: Int)?
    private let clientId = UUID().uuidString
    private var generation = 0
    private var queue = [Input]()
    private var draining = false

    init(client: PokemuxClient, workspace: String, surface: String, onTree: @escaping (Tree) -> Void, onSignedOut: @escaping () -> Void) {
        self.client = client; self.workspace = workspace; self.surface = surface
        self.onTree = onTree; self.onSignedOut = onSignedOut
    }

    func start() {
        guard streamTask == nil else { return }
        streamTask = Task { [weak self] in await self?.runStream() }
    }

    func stop() {
        streamTask?.cancel(); streamTask = nil
        leaseTask?.cancel(); leaseTask = nil
        let (client, workspace, surface, clientId, generation) = (client, workspace, surface, clientId, generation + 1)
        Task { _ = try? await client.action("viewport", workspace: workspace, surface: surface, ["client_id": clientId, "viewport_generation": generation, "clear": true], as: PokemuxClient.Empty.self) }
    }

    // MARK: Stream

    private func runStream() async {
        var delay = 0.5
        while !Task.isCancelled {
            do {
                for try await event in client.events(workspace: workspace, surface: surface) {
                    delay = 0.5
                    try handle(event)
                }
                status = "Stream ended"
            } catch PokemuxError.unauthorized {
                onSignedOut(); return
            } catch is CancellationError {
                return
            } catch {
                status = error.localizedDescription
            }
            if Task.isCancelled { return }
            try? await Task.sleep(for: .seconds(delay))
            delay = min(delay * 2, 5)
        }
    }

    private func handle(_ event: SSEEvent) throws {
        switch event.name {
        case "terminal.render_grid":
            let frame = try client.decode(RenderFrame.self, from: event.data)
            if try grid.apply(frame) { revision += 1; status = nil }
        case "workspace.updated":
            onTree(try client.decode(Tree.self, from: event.data))
        default:
            break
        }
    }

    // MARK: Phone-size lease

    private struct ViewportResult: Decodable {
        var columns: Int?, rows: Int?, viewportGeneration: Int?
        var pending: Bool?, claimed: Bool?, released: Bool?
    }

    /// Asks cmux to resize the terminal to the phone, and keeps renewing that request as the server expects.
    func setViewport(columns: Int, rows: Int) {
        guard columns > 0, rows > 0, size?.columns != columns || size?.rows != rows else { return }
        size = (columns, rows)
        leaseTask?.cancel()
        leaseTask = Task { [weak self] in await self?.runLease(columns: columns, rows: rows) }
    }

    private func runLease(columns: Int, rows: Int) async {
        var claim = true
        while !Task.isCancelled {
            generation += 1
            do {
                let result = try await client.action("viewport", workspace: workspace, surface: surface,
                    ["client_id": clientId, "viewport_generation": generation, "viewport_columns": columns, "viewport_rows": rows, "claim": claim], as: ViewportResult.self)
                generation = max(generation, result.viewportGeneration ?? 0)
                if result.claimed == true || result.pending != true { claim = false }
                if result.released == true { status = "cmux took back terminal sizing"; return }
                try? await Task.sleep(for: .milliseconds(result.pending == true ? 200 : 2000))
            } catch PokemuxError.server(let code, let message) where ![502, 503, 504].contains(code) {
                status = message; return
            } catch is CancellationError {
                return
            } catch {
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    // MARK: Input

    func send(_ input: Input) {
        queue.append(input)
        guard !draining else { return }
        draining = true
        Task { await drain() }
    }

    /// Pastes the clipboard: an image is uploaded to the Mac and its path typed in; text goes in as a bracketed paste.
    func pasteFromClipboard() {
        let board = UIPasteboard.general
        if let image = board.image, let png = image.pngData() {
            Task { [client, workspace, surface] in
                do { try await client.uploadImage(png, contentType: "image/png", workspace: workspace, surface: surface) }
                catch { self.status = error.localizedDescription }
            }
        } else if let text = board.string, !text.isEmpty {
            send(.paste(text))
        } else {
            status = "Clipboard is empty"
        }
    }

    private func drain() async {
        while !queue.isEmpty {
            let next = InputQueue.takeNext(from: &queue)
            do {
                switch next {
                case .text(let text): try await client.action("input", workspace: workspace, surface: surface, ["text": text], as: PokemuxClient.Empty.self)
                case .key(let key): try await client.action("key", workspace: workspace, surface: surface, ["key": key], as: PokemuxClient.Empty.self)
                case .paste(let text): try await client.action("paste", workspace: workspace, surface: surface, ["text": text], as: PokemuxClient.Empty.self)
                case .scroll(let lines, let col, let row): try await client.action("scroll", workspace: workspace, surface: surface, ["delta_lines": lines, "col": col, "row": row], as: PokemuxClient.Empty.self)
                case .mouse(let col, let row): try await client.action("mouse", workspace: workspace, surface: surface, ["col": col, "row": row], as: PokemuxClient.Empty.self)
                }
            } catch PokemuxError.unauthorized {
                onSignedOut(); queue.removeAll()
            } catch {
                status = error.localizedDescription
            }
        }
        draining = false
    }
}
