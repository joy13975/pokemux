import AuthenticationServices
import CryptoKit
import SwiftUI

/// Signs in through Safari because a free Apple ID cannot give the app passkey (Associated Domains) access.
/// Safari authenticates with the passkey, returns a one-use code to `pokemux://auth`, and the code is redeemed
/// with a secret that never leaves the app.
@MainActor
final class AppLogin: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    @Published var failure: String?
    /// Runs once the session cookie is stored, and is waited for, so the sign-in screen shows progress until the terminals open.
    var onSignedIn: (() async -> Void)?
    private let origin: URL
    /// A sign-in is in progress, from the Safari sheet to the session cookie.
    @Published private(set) var running = false

    init(origin: URL) { self.origin = origin }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }

    func start() {
        guard !running else { return }
        running = true
        failure = nil
        Task {
            defer { running = false }
            do { try await signIn(); await onSignedIn?() }
            catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin { failure = "Sign-in cancelled" }
            catch { failure = error.localizedDescription }
        }
    }

    private func signIn() async throws {
        let verifier = Self.random(32), state = Self.random(24)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        var page = URLComponents(url: origin.appendingPathComponent("setup"), resolvingAgainstBaseURL: false)!
        page.queryItems = [URLQueryItem(name: "app_challenge", value: challenge), URLQueryItem(name: "app_state", value: state)]

        let callback = try await Self.authenticate { completion in
            let session = ASWebAuthenticationSession(url: page.url!, callbackURLScheme: "pokemux", completionHandler: completion)
            session.presentationContextProvider = self
            return session.start()
        }
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard items.first(where: { $0.name == "state" })?.value == state else { throw LoginError.stateMismatch }
        guard let code = items.first(where: { $0.name == "code" })?.value else { throw LoginError.noCode }

        var request = URLRequest(url: origin.appendingPathComponent("api/app/exchange"))
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue(origin.absoluteString, forHTTPHeaderField: "Origin")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["code": code, "verifier": verifier])
        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw LoginError.exchangeRejected }
        let fields = http.allHeaderFields.reduce(into: [String: String]()) { if let key = $1.key as? String, let value = $1.value as? String { $0[key] = value } }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: fields, for: origin)
        guard !cookies.isEmpty else { throw LoginError.noSession }
        cookies.forEach(HTTPCookieStorage.shared.setCookie)
    }

    /// Runs a web authentication session and returns its callback URL. `begin` starts the session with the given completion handler and returns
    /// whether it started. A session that cannot start may call the handler first, so the first of the two to finish decides and the other is dropped.
    static func authenticate(begin: (@escaping (URL?, Error?) -> Void) -> Bool) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let finish = Once<Result<URL, Error>> { continuation.resume(with: $0) }
            let started = begin { url, error in
                if let url { finish(.success(url)) } else { finish(.failure(error ?? LoginError.noCallback)) }
            }
            if !started { finish(.failure(LoginError.cannotStart)) }
        }
    }

    private static func random(_ count: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: count)
        precondition(SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess, "No secure random bytes")
        return Data(bytes).base64URL
    }

    enum LoginError: LocalizedError {
        case noCallback, cannotStart, stateMismatch, noCode, exchangeRejected, noSession
        var errorDescription: String? {
            switch self {
            case .noCallback: "Sign-in returned nothing"
            case .cannotStart: "Could not open the sign-in page"
            case .stateMismatch: "Sign-in response did not match this request"
            case .noCode: "Sign-in returned no code"
            case .exchangeRejected: "Pokemux rejected the sign-in code"
            case .noSession: "Pokemux returned no session"
            }
        }
    }
}

/// Passes only the first value it is called with on to `action`.
private final class Once<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    private let action: (Value) -> Void
    init(_ action: @escaping (Value) -> Void) { self.action = action }
    func callAsFunction(_ value: Value) {
        lock.lock(); defer { lock.unlock() }
        guard !done else { return }
        done = true
        action(value)
    }
}

private extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
