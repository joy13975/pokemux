import Foundation

/// How the newest iOS test run went, from `GET /api/test-status` (navigation.md NAV-9a), or `null` before the first run.
struct TestStatus: Decodable, Equatable {
    enum State: String, Decodable { case running, passed, failed }

    var state: State
    var commit: String
    var total: Int
    var failed: [String]
    var scope: String?
    var startedAt: String?
    var finishedAt: String?

    var summary: String {
        switch state {
        case .running: "Testing \(commit)"
        case .passed: "Tests passed: \(total) on \(commit)"
        case .failed: "Tests failed on \(commit): \(failed.joined(separator: ", "))"
        }
    }
}

extension TestStatus {
    /// What the sidebar logo's dialog says about the run (navigation.md NAV-9b): its outcome, whether it tested the installed build, its scope,
    /// its age, and each failure. `installed` is the commit this build was made from, with `-dirty` after it when the tree had changes.
    func report(installed: String?, now: Date = .now) -> [String] {
        let outcome: String = switch state {
        case .running: "Running on \(commit)"
        case .passed: "Passed: \(total) tests on \(commit)"
        case .failed: "Failed: \(failed.count) failure\(failed.count == 1 ? "" : "s") in \(total) tests on \(commit)"
        }
        var lines = [outcome]
        switch installed {
        case nil: lines.append("This build's commit is not recorded.")
        case let installed?:
            if installed == commit { lines.append("The installed build is the tested commit.") }
            else if installed == commit + "-dirty" { lines.append("The installed build is the tested commit, with changes the test did not see.") }
            else { lines.append("The installed build is \(installed), not the tested commit.") }
        }
        if let scope { lines.append("Scope: \(scope)") }
        if let moment = finishedAt ?? startedAt {
            let verb = finishedAt == nil ? "Started" : "Finished"
            if let date = ISO8601DateFormatter().date(from: moment) {
                let age = RelativeDateTimeFormatter()
                age.unitsStyle = .full; age.locale = Locale(identifier: "en_US")
                lines.append("\(verb) \(age.localizedString(for: date, relativeTo: now))")
            } else {
                lines.append("\(verb) \(moment)")
            }
        }
        if state == .failed { lines += failed }
        return lines
    }
}
