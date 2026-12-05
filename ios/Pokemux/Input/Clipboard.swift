import UIKit
import UniformTypeIdentifiers

/// What a paste sends: each clipboard item in order, as its image (PNG when offered, otherwise the first image type iOS can read) or its text.
enum Clipboard {
    /// What each clipboard item contributes, in order. An item with a readable image is its image, and the text that accompanies it (such as
    /// the address of the picture) is not sent; any other item with text is its text.
    static func inputs(from board: UIPasteboard) -> [TerminalSession.Input] {
        (0..<board.numberOfItems).compactMap { index in
            let set = IndexSet(integer: index), types = board.types(forItemSet: set)?.first ?? []
            if let image = imageTypes(in: types).lazy.compactMap({ type in (board.data(forPasteboardType: type, inItemSet: set)?.first as? Data).flatMap { image($0, type: type) } }).first {
                return image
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

    /// The image types among an item's types, PNG first. An item often offers several, and not every one is readable.
    private static func imageTypes(in types: [String]) -> [String] {
        let images = types.filter { UTType($0)?.conforms(to: .image) == true }
        return images.filter { $0 == UTType.png.identifier } + images.filter { $0 != UTType.png.identifier }
    }

    /// The bytes as an image input, nil when iOS cannot read them as an image.
    private static func image(_ data: Data, type: String) -> TerminalSession.Input? {
        UIImage(data: data) == nil ? nil : .image(data, type: UTType(type)?.preferredMIMEType ?? "application/octet-stream")
    }

    /// An image held by a paste control's item provider, nil when it holds none that can be read.
    static func image(from provider: NSItemProvider) async -> TerminalSession.Input? {
        for type in imageTypes(in: provider.registeredTypeIdentifiers) {
            let data = await withCheckedContinuation { continuation in
                provider.loadDataRepresentation(forTypeIdentifier: type) { data, _ in continuation.resume(returning: data) }
            }
            if let image = data.flatMap({ image($0, type: type) }) { return image }
        }
        return nil
    }
}

extension Clipboard {
    /// Reads the clipboard off the main thread: another app's content can make iOS ask for permission, and that wait must not freeze the app.
    static func read() async -> [TerminalSession.Input] {
        await Task.detached { inputs(from: .general) }.value
    }
}
