import Foundation

enum PokemuxConfig {
    /// The server origin: the Info.plist host in release, or a DEBUG-only override so the simulator can reach a local fixture.
    static var origin: URL {
        #if DEBUG
        if let override = UserDefaults.standard.string(forKey: "PokemuxOrigin") {
            guard let url = URL(string: override) else { fatalError("Invalid -PokemuxOrigin \(override)") }
            return url
        }
        #endif
        guard let host = Bundle.main.object(forInfoDictionaryKey: "PokemuxHost") as? String,
              !host.isEmpty,
              let url = URL(string: "https://\(host)")
        else { fatalError("PokemuxHost missing from Info.plist; run scripts/configure.sh") }
        return url
    }

    #if DEBUG
    /// Passkeys cannot run in the simulator, so a test run supplies an already-authenticated session cookie.
    static func installDebugSession() {
        guard let value = UserDefaults.standard.string(forKey: "PokemuxSession") else { return }
        let origin = Self.origin
        guard let cookie = HTTPCookie(properties: [.name: "pokemux", .value: value, .domain: origin.host ?? "localhost", .path: "/", .originURL: origin])
        else { fatalError("Could not build the debug session cookie") }
        // A cookie set here cannot replace the HttpOnly one an earlier run's server renewed (NAV-120), so that one goes first.
        for stale in HTTPCookieStorage.shared.cookies(for: origin) ?? [] where stale.name == "pokemux" { HTTPCookieStorage.shared.deleteCookie(stale) }
        HTTPCookieStorage.shared.setCookie(cookie)
    }

    /// Opens a given workspace and tab on launch so a test run never touches the user's real tabs.
    static var debugStart: (workspace: String, surface: String)? {
        guard let workspace = UserDefaults.standard.string(forKey: "PokemuxStartWorkspace"),
              let surface = UserDefaults.standard.string(forKey: "PokemuxStartSurface") else { return nil }
        return (workspace, surface)
    }
    #endif
}
