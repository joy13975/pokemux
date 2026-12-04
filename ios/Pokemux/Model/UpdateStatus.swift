import Foundation

/// The update status the Mac pushes on the event stream and returns from `GET /api/update-status` (navigation.md NAV-104), or `null` when
/// Pokemux is not installed from a Git clone.
struct UpdateStatus: Decodable, Equatable {
    struct Origin: Decodable, Equatable {
        var state: String
        var ref: String?
        var revision: String?
        var commits: Int?
    }

    var running: String
    var local: String
    var origin: Origin
}

/// What a status means, with the exact wording of the web client (NAV-106). The native app has no page revision, so the web's "reload" result
/// never applies.
struct UpdateResult: Equatable {
    enum Kind: String { case restart, origin, diverged }

    var title: String
    var body: String
    var kind: Kind?
    var revision: String?
    var commands: String?
    var after: String?

    /// "Later" saves this and hides the notice for the same kind and revision (NAV-108).
    var dismissKey: String? { kind.flatMap { kind in revision.map { "\(kind.rawValue):\($0)" } } }

    init(title: String, body: String) { self.title = title; self.body = body }

    init(_ status: UpdateStatus?) {
        guard let status else {
            self.init(title: "Git checkout unavailable", body: "Install Pokemux from a Git clone to check for updates.")
            return
        }
        let restart = "Restart Pokemux on your Mac, then reload this page."
        let origin = status.origin
        if status.local != status.running {
            self.init(title: "Restart on the Mac", body: "Commit \(status.local.prefix(8)) is checked out. Run npm ci in the Pokemux checkout if you haven’t already. \(restart)")
            kind = .restart; revision = status.local
        } else if origin.state == "ahead" {
            let commits = origin.commits ?? 0, ref = (origin.ref ?? "").replacingOccurrences(of: "'", with: "'\\''")
            self.init(title: "Update available", body: "\(commits) new \(commits == 1 ? "commit is" : "commits are") available from origin. Run these in the Pokemux checkout on your Mac.")
            kind = .origin; revision = origin.revision; commands = "git pull --ff-only origin '\(ref)'\nnpm ci"; after = restart
        } else if origin.state == "diverged" {
            self.init(title: "Git branches differ", body: "Your Mac and origin both have commits the other is missing. Review the branches on your Mac before updating.")
            kind = .diverged; revision = origin.revision
        } else if origin.state == "unreachable" {
            self.init(title: "Couldn’t reach origin", body: "Check the Git connection on your Mac.")
        } else if origin.state == "unconfigured" {
            self.init(title: "No Git origin configured", body: "Add an origin to the Pokemux checkout on your Mac to check for updates.")
        } else {
            self.init(title: "Pokemux is up to date", body: "Running commit \(status.running.prefix(8)).")
        }
    }
}
