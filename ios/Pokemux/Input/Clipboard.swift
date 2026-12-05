import UIKit
import UniformTypeIdentifiers

/// What a paste sends: each clipboard item in order, as its image (PNG when offered, otherwise its first image type) or its text.
enum Clipboard {
    /// What each clipboard item contributes, in order. An item with an image is its image, and the text that accompanies it (such as the
    /// address of the picture) is not sent; any other item with text is its text.
    static func inputs(from board: UIPasteboard) -> [TerminalSession.Input] {
        (0..<board.numberOfItems).compactMap { index in
            let set = IndexSet(integer: index), types = board.types(forItemSet: set)?.first ?? []
            if let type = imageType(in: types), let data = board.data(forPasteboardType: type, inItemSet: set)?.first as? Data, let mime = UTType(type)?.preferredMIMEType {
                return .image(data, type: mime)
            }
            guard let type = textTypes.first(where: types.contains), let text = board.values(forPasteboardType: type, inItemSet: set)?.first.flatMap(string), !text.isEmpty else { return nil }
            return .paste(text)
        }
    }

    private static let textTypes = [UTType.utf8PlainText.identifier, UTType.plainText.identifier]

    private static func string(_ value: Any) -> String? {
        if let text = value as? String { return text }
        return (value as? Data).flatMap { String(data: $0, encoding: .utf8) }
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
}

extension Clipboard {
    /// Reads the clipboard off the main thread: another app's content can make iOS ask for permission, and that wait must not freeze the app.
    static func read() async -> [TerminalSession.Input] {
        await Task.detached { inputs(from: .general) }.value
    }
}
