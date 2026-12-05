import Foundation

/// How the newest iOS test run went, from `GET /api/test-status` (navigation.md NAV-9a), or `null` before the first run.
struct TestStatus: Decodable, Equatable {
    enum State: String, Decodable { case running, passed, failed }

    var state: State
    var commit: String
    var total: Int
    var failed: [String]

    var summary: String {
        switch state {
        case .running: "Testing \(commit)"
        case .passed: "Tests passed: \(total) on \(commit)"
        case .failed: "Tests failed on \(commit): \(failed.joined(separator: ", "))"
        }
    }
}
