import SwiftUI
import WebKit

/// Loads the Pokemux page; passkey sign-in happens in Safari (see AppLogin).
struct ContentView: View {
    @StateObject private var login = AppLogin(origin: Self.origin)

    var body: some View {
        ZStack {
            WebView(origin: Self.origin, signedInGeneration: login.signedInGeneration, onSignInNeeded: login.start)
            if let failure = login.failure {
                VStack(spacing: 12) {
                    Text(failure).font(.footnote.monospaced()).foregroundColor(.white)
                    Button("Sign in", action: login.start).buttonStyle(.borderedProminent)
                }
                .padding()
                .background(Color.red.opacity(0.85))
            }
        }
    }

    private static var origin: URL {
        guard let host = Bundle.main.object(forInfoDictionaryKey: "PokemuxHost") as? String,
              !host.isEmpty,
              let url = URL(string: "https://\(host)")
        else { fatalError("PokemuxHost missing from Info.plist; run scripts/configure.sh") }
        return url
    }
}

struct WebView: UIViewRepresentable {
    let origin: URL
    let signedInGeneration: Int
    let onSignInNeeded: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(origin: origin, onSignInNeeded: onSignInNeeded) }

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.load(URLRequest(url: origin))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.onSignInNeeded = onSignInNeeded
        if context.coordinator.loadedGeneration != signedInGeneration {
            context.coordinator.loadedGeneration = signedInGeneration
            view.load(URLRequest(url: origin))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let origin: URL
        var onSignInNeeded: () -> Void
        var loadedGeneration = 0
        init(origin: URL, onSignInNeeded: @escaping () -> Void) { self.origin = origin; self.onSignInNeeded = onSignInNeeded }

        // The server sends signed-out visitors to /setup, whose passkey button cannot work in this web view.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.request.url?.path == "/setup" {
                decisionHandler(.cancel)
                onSignInNeeded()
            } else {
                decisionHandler(.allow)
            }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }
    }
}
