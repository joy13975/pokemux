import UniformTypeIdentifiers
import XCTest
@testable import Pokemux

final class ClipboardTests: XCTestCase {
    private let png = Data([0x89, 0x50, 0x4E, 0x47]), jpeg = Data([0xFF, 0xD8, 0xFF]), gif = Data([0x47, 0x49, 0x46])

    func testAnImagePastesInsteadOfTheTextBesideItAndPNGIsPreferred() {
        let board = UIPasteboard.withUniqueName()
        board.items = [[UTType.jpeg.identifier: jpeg, UTType.png.identifier: png, UTType.utf8PlainText.identifier: "https://example.com/a.png"]]
        XCTAssertEqual(Clipboard.inputs(from: board), [.image(png, type: "image/png")])
    }

    func testEveryImageItemIsPastedInOrder() {
        let board = UIPasteboard.withUniqueName()
        board.items = [[UTType.jpeg.identifier: jpeg], [UTType.gif.identifier: gif]]
        XCTAssertEqual(Clipboard.inputs(from: board), [.image(jpeg, type: "image/jpeg"), .image(gif, type: "image/gif")])
    }

    func testTextItemsBesideImageItemsArePastedToo() {
        let board = UIPasteboard.withUniqueName()
        board.items = [
            [UTType.png.identifier: png, UTType.utf8PlainText.identifier: "https://example.com/a.png"],
            [UTType.utf8PlainText.identifier: "first words"],
            [UTType.gif.identifier: gif],
            [UTType.utf8PlainText.identifier: "last words"],
        ]
        XCTAssertEqual(Clipboard.inputs(from: board), [.image(png, type: "image/png"), .paste("first words"), .image(gif, type: "image/gif"), .paste("last words")],
                       "each item is pasted in order, and the text that accompanies an image item is not")
    }

    func testTextPastesUnchangedAndAnEmptyClipboardSendsNothing() {
        let board = UIPasteboard.withUniqueName()
        board.string = "echo 日本\nls"
        XCTAssertEqual(Clipboard.inputs(from: board), [.paste("echo 日本\nls")])
        board.items = []
        XCTAssertEqual(Clipboard.inputs(from: board), [])
    }
}

final class DockMetricsTests: XCTestCase {
    func testKeysStretchSoWholeColumnsFillTheDock() {
        XCTAssertEqual(DockMetrics.keyWidth(dockWidth: 402, gutter: 0), 47.5)
        XCTAssertEqual(DockMetrics.keyWidth(dockWidth: 874, gutter: 54), (758 - 14 * 2) / 15)
    }
}
