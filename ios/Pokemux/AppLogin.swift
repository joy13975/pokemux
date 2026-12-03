import AuthenticationServices
import CryptoKit
import SwiftUI
import WebKit

/// Signs in through Safari because a free Apple ID cannot give the web view passkey (Associated Domains) access.
/// Safari authenticates with the passkey, returns a one-use code to `pokemux://auth`, and the code is redeemed
/// with a secret that never leaves the app.
@MainActor
final class AppLogin: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    @Published var failure: String?
    @Published var signedInGeneration = 0
    private let origin: URL
    private var running = false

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
            do { try await signIn(); signedInGeneration += 1 }
            catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin { failure = "Sign-in cancelled" }
            catch { failure = error.localizedDescription }
        }
    }

    private func signIn() async throws {
        let verifier = Self.random(32), state = Self.random(24)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        var page = URLComponents(url: origin.appendingPathComponent("setup"), resolvingAgainstBaseURL: false)!
        page.queryItems = [URLQueryItem(name: "app_challenge", value: challenge), URLQueryItem(name: "app_state", value: state)]

        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: page.url!, callbackURLScheme: "pokemux") { url, error in
                if let url { continuation.resume(returning: url) } else { continuation.resume(throwing: error ?? LoginError.noCallback) }
            }
            session.presentationContextProvider = self
            if !session.start() { continuation.resume(throwing: LoginError.cannotStart) }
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
        for cookie in cookies { await WKWebsiteDataStore.default().httpCookieStore.setCookie(cookie) }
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

private extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
