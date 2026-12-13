import Foundation

enum PokemuxError: LocalizedError {
    case unauthorized
    case server(status: Int, message: String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .unauthorized: "Session expired"
        case .server(_, let message): message
        case .badResponse: "Pokemux sent an unreadable response"
        }
    }
}

/// HTTP and event-stream access to a Pokemux server. Sessions live in the shared cookie store.
final class PokemuxClient: @unchecked Sendable {
    let origin: URL
    /// Any 401 sends the app to sign-in, whichever request met it (navigation.md NAV-122).
    var onUnauthorized: (@Sendable () -> Void)?
    private let session: URLSession
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    init(origin: URL, protocolClasses: [AnyClass] = []) {
        self.origin = origin
        let configuration = URLSessionConfiguration.default
        if !protocolClasses.isEmpty { configuration.protocolClasses = protocolClasses }
        configuration.httpCookieStorage = .shared
        configuration.timeoutIntervalForRequest = 60
        session = URLSession(configuration: configuration)
    }

    private func request(_ path: String, method: String = "GET", json: [String: Any]? = nil) throws -> URLRequest {
        var request = URLRequest(url: origin.appendingPathComponent(path))
        request.httpMethod = method
        if method == "POST" {
            request.setValue(origin.absoluteString, forHTTPHeaderField: "Origin")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: json ?? [:])
        }
        return request
    }

    private func check(_ data: Data, _ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw PokemuxError.badResponse }
        guard http.statusCode == 200 else {
            if http.statusCode == 401 { onUnauthorized?(); throw PokemuxError.unauthorized }
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw PokemuxError.server(status: http.statusCode, message: message ?? "Pokemux request failed (HTTP \(http.statusCode))")
        }
    }

    func get<T: Decodable>(_ path: String, as type: T.Type = T.self) async throws -> T {
        let (data, response) = try await session.data(for: request(path))
        try check(data, response)
        return try decoder.decode(T.self, from: data)
    }

    /// A plain-text resource such as `/REVIEW.md`.
    func text(_ path: String) async throws -> String {
        let (data, response) = try await session.data(for: request(path))
        try check(data, response)
        return String(decoding: data, as: UTF8.self)
    }

    /// A file on the Mac, by full path or `~/` path, through `/api/file`.
    func file(workspace: String, surface: String, path: String) async throws -> Data {
        var components = URLComponents(url: origin.appendingPathComponent("api/file"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "workspace", value: workspace), URLQueryItem(name: "surface", value: surface), URLQueryItem(name: "path", value: path)]
        let (data, response) = try await session.data(from: components.url!)
        try check(data, response)
        return data
    }

    @discardableResult
    func post<T: Decodable>(_ path: String, _ json: [String: Any] = [:], as type: T.Type = T.self) async throws -> T {
        let (data, response) = try await session.data(for: request(path, method: "POST", json: json))
        try check(data, response)
        return try decoder.decode(T.self, from: data)
    }

    struct Empty: Decodable {}

    /// Starts the Mac's desktop engine; its failure message is the Remote Desktop status (desktop.md DESK-1).
    func startDesktop() async throws { try await post("api/desktop", as: Empty.self) }

    /// Puts text on the Mac's clipboard so Cmd+V can paste it (input.md INPUT-105).
    func setDesktopClipboard(_ text: String) async throws { try await post("api/desktop/clipboard", ["text": text], as: Empty.self) }

    /// The request that opens the desktop stream (`nsl1`): the server checks the session cookie and this server's origin (DESK-2).
    func desktopSocketRequest(take: Bool) -> URLRequest {
        var components = URLComponents(url: origin.appendingPathComponent("api/desktop/stream"), resolvingAgainstBaseURL: false)!
        if take { components.queryItems = [URLQueryItem(name: "take", value: "1")] }
        var request = URLRequest(url: components.url!)
        request.setValue(origin.absoluteString, forHTTPHeaderField: "Origin")
        request.setValue("nsl1", forHTTPHeaderField: "Sec-WebSocket-Protocol")
        return request
    }

    var sessionConfiguration: URLSessionConfiguration { session.configuration }

    /// Runs a terminal action (`input`, `key`, `viewport`, …) against one tab.
    @discardableResult
    func action<T: Decodable>(_ name: String, workspace: String, surface: String, _ fields: [String: Any] = [:], as type: T.Type) async throws -> T {
        try await post("api/action", fields.merging(["action": name, "workspace_id": workspace, "surface_id": surface]) { $1 }, as: T.self)
    }

    /// Uploads an image; the server saves it on the Mac and types its path into the terminal.
    func uploadImage(_ data: Data, contentType: String, workspace: String, surface: String, readerSession: String? = nil) async throws {
        var components = URLComponents(url: origin.appendingPathComponent("api/image"), resolvingAgainstBaseURL: false)!
        components.queryItems = [.init(name: "workspace", value: workspace), .init(name: "surface", value: surface)]
        if let readerSession { components.queryItems?.append(.init(name: "reader_session", value: readerSession)) }
        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.setValue(origin.absoluteString, forHTTPHeaderField: "Origin")
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        let (body, response) = try await session.data(for: request)
        try check(body, response)
    }

    /// The stream asks for Brotli, as Safari does for the web client; URLSession decodes it and the server falls back to gzip without it.
    func eventsRequest(workspace: String, surface: String, fit: [URLQueryItem], lastEventId: String?) -> URLRequest {
        var components = URLComponents(url: origin.appendingPathComponent("api/events"), resolvingAgainstBaseURL: false)!
        components.queryItems = [.init(name: "workspace", value: workspace), .init(name: "surface", value: surface), .init(name: "grid", value: "columns-v1")] + fit
        var request = URLRequest(url: components.url!)
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("gzip, deflate, br", forHTTPHeaderField: "Accept-Encoding")
        if let lastEventId { request.setValue(lastEventId, forHTTPHeaderField: "Last-Event-ID") }
        request.timeoutInterval = 60
        return request
    }

    /// The server pushes full terminal frames and tree updates on one stream per tab.
    /// An `open` event is yielded once the server has accepted the stream, before any server event. A reconnect repeats `lastEventId`,
    /// which tells the server not to claim the phone size again.
    func events(workspace: String, surface: String, fit: [URLQueryItem] = [], lastEventId: String? = nil) -> AsyncThrowingStream<SSEEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let request = eventsRequest(workspace: workspace, surface: surface, fit: fit, lastEventId: lastEventId)
                    let (bytes, response) = try await session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else { throw PokemuxError.badResponse }
                    if http.statusCode != 200 {
                        var body = Data()
                        for try await byte in bytes { body.append(byte) }
                        try check(body, response)
                    }
                    continuation.yield(SSEEvent(name: "open", data: ""))
                    var splitter = SSELineSplitter(), parser = SSEParser()
                    for try await byte in bytes {
                        if let line = splitter.feed(byte), let event = parser.feed(line: line) { continuation.yield(event) }
                    }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private struct AuthStatus: Decodable { var authenticated: Bool }

    func authenticated() async throws -> Bool { try await get("api/auth", as: AuthStatus.self).authenticated }

    private struct ConnectionStatus: Decodable { var connected: Bool }

    /// Whether the Mac's cmux is connected; a session that is not asks for sign-in, which connects it (NAV-114).
    func connected() async throws -> Bool { try await get("api/status", as: ConnectionStatus.self).connected }

    func decode<T: Decodable>(_ type: T.Type, from json: String) throws -> T {
        try decoder.decode(T.self, from: Data(json.utf8))
    }
}
