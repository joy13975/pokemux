import Foundation

/// TEMP-DIAG: on-device trace of the arrow wings and the Scratchpad grip, read back with devicectl. Remove once those are explained.
enum Diag {
    private static let url = URL.documentsDirectory.appending(path: "diag.log")
    private static let start = Date()
    static func log(_ line: @autoclosure () -> String) {
        let text = String(format: "%7.3f ", Date().timeIntervalSince(start)) + line() + "\n"
        if let handle = try? FileHandle(forWritingTo: url) { defer { try? handle.close() }; _ = try? handle.seekToEnd(); try? handle.write(contentsOf: Data(text.utf8)) }
        else { try? Data(text.utf8).write(to: url) }
    }
}
