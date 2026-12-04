import QuickLook
import UIKit

/// Shows a Mac file's bytes in the system's Quick Look viewer, which previews what it can and offers the share sheet (terminal.md TERM-97).
/// `onPresent` runs just before the viewer appears and `onDismiss` when it closes.
@MainActor
final class FilePreview: NSObject, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
    private let file: URL
    private let onDismiss: () -> Void
    private static var current: FilePreview?

    private init(file: URL, onDismiss: @escaping () -> Void) { self.file = file; self.onDismiss = onDismiss }

    /// Saves `data` under `name` in a fresh temporary folder, so Quick Look titles the preview with the file's own name, and presents it.
    static func show(_ data: Data, named name: String, onPresent: () -> Void, onDismiss: @escaping () -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(name)
        try data.write(to: file)
        let preview = FilePreview(file: file, onDismiss: onDismiss)
        let controller = QLPreviewController()
        controller.dataSource = preview
        controller.delegate = preview
        // A sheet leaves the terminal in the window; a full-screen cover takes it out and SwiftUI builds a new one, which has no selection.
        controller.modalPresentationStyle = .pageSheet
        current = preview
        guard let presenter = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow?.rootViewController }).first else {
            throw PokemuxError.badResponse
        }
        var top = presenter
        while let next = top.presentedViewController { top = next }
        onPresent()
        top.present(controller, animated: true)
    }

    func previewControllerDidDismiss(_ controller: QLPreviewController) { onDismiss() }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { file as NSURL }
}
