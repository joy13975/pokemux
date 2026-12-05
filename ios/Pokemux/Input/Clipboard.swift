import UIKit
import UniformTypeIdentifiers

/// What a paste sends: every image on the clipboard, each as PNG when offered and otherwise its first image type, and the text only
/// when there is no image.
enum Clipboard {
    static func images(from board: UIPasteboard) -> [TerminalSession.Input] {
        (0..<board.numberOfItems).compactMap { index in
            let set = IndexSet(integer: index)
            guard let type = imageType(in: board.types(forItemSet: set)?.first ?? []),
                  let data = board.data(forPasteboardType: type, inItemSet: set)?.first as? Data,
                  let mime = UTType(type)?.preferredMIMEType
            else { return nil }
            return .image(data, type: mime)
        }
    }

    /// The image type to read from an item's types: PNG when offered, else the first image type.
    private static func imageType(in types: [String]) -> String? {
        let images = types.filter { UTType($0)?.conforms(to: .image) == true }
        return images.first(where: { $0 == UTType.png.identifier }) ?? images.first
    }

    /// An image held by a paste control's item provider, nil when it holds none or cannot be read.
    static func image(from provider: NSItemProvider) async -> TerminalSession.Input? {
        guard let type = imageType(in: provider.registeredTypeIdentifiers), let mime = UTType(type)?.preferredMIMEType else { return nil }
        return await withCheckedContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: type) { data, _ in
                continuation.resume(returning: data.map { .image($0, type: mime) })
            }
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
