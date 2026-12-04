import UIKit
import UniformTypeIdentifiers

/// What a paste sends: every image on the clipboard, each as PNG when offered and otherwise its first image type, and the text only
/// when there is no image.
enum Clipboard {
    static func images(from board: UIPasteboard) -> [TerminalSession.Input] {
        (0..<board.numberOfItems).compactMap { index in
            let set = IndexSet(integer: index)
            let types = (board.types(forItemSet: set)?.first ?? []).filter { UTType($0)?.conforms(to: .image) == true }
            guard let type = types.first(where: { $0 == UTType.png.identifier }) ?? types.first,
                  let data = board.data(forPasteboardType: type, inItemSet: set)?.first as? Data,
                  let mime = UTType(type)?.preferredMIMEType
            else { return nil }
            return .image(data, type: mime)
        }
    }

    static func inputs(from board: UIPasteboard) -> [TerminalSession.Input] {
        let images = images(from: board)
        if !images.isEmpty { return images }
        guard let text = board.string, !text.isEmpty else { return [] }
        return [.paste(text)]
    }
}

extension Clipboard {
    /// Reads the clipboard off the main thread: another app's content can make iOS ask for permission, and that wait must not freeze the app.
    static func read() async -> [TerminalSession.Input] {
        await Task.detached { inputs(from: .general) }.value
    }
}
