import Foundation

/// A held key: sent at once, then again after `first` and every `then` after each delivery is acknowledged, until the task is cancelled
/// or a delivery is refused (floating.md FLOAT-88, FLOAT-89). The first send never depends on the task still being live, because a quick
/// tap cancels it before its first turn.
enum KeyRepeat {
    static func run(first: Duration = .milliseconds(350), then: Duration = .milliseconds(170), deliver: () async -> Bool) async {
        var wait = first
        repeat {
            guard await deliver() else { return }
            try? await Task.sleep(for: wait)
            wait = then
        } while !Task.isCancelled
    }
}
