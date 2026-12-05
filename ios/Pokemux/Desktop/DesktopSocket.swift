import Foundation

/// One WebSocket to the desktop stream. A callback fires on the main queue, never after `close()`. A close reports its code, and
/// `errored` tells a connection that failed or dropped from one the server closed cleanly (desktop.md DESK-8, DESK-9).
final class DesktopSocket: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    private let onMessage: @MainActor (Data) -> Void
    private let onClose: @MainActor (_ code: Int?, _ errored: Bool) -> Void
    private var task: URLSessionWebSocketTask?
    private var session: URLSession?
    private var finished = false

    init(onMessage: @escaping @MainActor (Data) -> Void, onClose: @escaping @MainActor (_ code: Int?, _ errored: Bool) -> Void) {
        self.onMessage = onMessage
        self.onClose = onClose
    }

    var isOpen: Bool { !finished && task?.state == .running }

    func open(_ request: URLRequest, configuration: URLSessionConfiguration) {
        // The session keeps its delegate until it is invalidated, which `close` does.
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        let task = session.webSocketTask(with: request)
        self.session = session
        self.task = task
        task.resume()
        receive(task)
    }

    private func receive(_ task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self, !finished else { return }
            switch result {
            case .success(.data(let data)):
                Task { @MainActor in if !self.finished { self.onMessage(data) } }
                receive(task)
            case .success:
                finish(code: nil, errored: true)
            case .failure:
                break   // the delegate reports how the connection ended
            }
        }
    }

    func send(_ data: Data) {
        task?.send(.data(data)) { [weak self] error in if error != nil { self?.finish(code: nil, errored: true) } }
    }

    func close() {
        finished = true
        task?.cancel(with: .normalClosure, reason: nil)
        session?.invalidateAndCancel()
        task = nil
        session = nil
    }

    private func finish(code: Int?, errored: Bool) {
        Task { @MainActor in
            guard !self.finished else { return }
            self.finished = true
            self.onClose(code, errored)
        }
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        finish(code: closeCode.rawValue, errored: false)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if error != nil { finish(code: nil, errored: true) }
    }
}
