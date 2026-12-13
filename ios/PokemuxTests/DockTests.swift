import UniformTypeIdentifiers
import XCTest
@testable import Pokemux

final class ClipboardTests: XCTestCase {
    private static func encoded(_ type: UTType) -> Data {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image.cgImage!, nil)
        precondition(CGImageDestinationFinalize(destination))
        return data as Data
    }
    private let png = ClipboardTests.encoded(.png), jpeg = ClipboardTests.encoded(.jpeg), gif = ClipboardTests.encoded(.gif)
    private let unreadable = Data([0x00, 0x01, 0x02, 0x03])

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

    func testAnImageTypeThatCannotBeReadGivesWayToOneThatCanBe() {
        let board = UIPasteboard.withUniqueName()
        board.items = [[UTType.png.identifier: unreadable, UTType.jpeg.identifier: jpeg]]
        XCTAssertEqual(Clipboard.inputs(from: board), [.image(jpeg, type: "image/jpeg")])
    }

    func testAnItemWhoseImagesCannotBeReadPastesItsText() {
        let board = UIPasteboard.withUniqueName()
        board.items = [[UTType.png.identifier: unreadable, UTType.utf8PlainText.identifier: "the words"]]
        XCTAssertEqual(Clipboard.inputs(from: board), [.paste("the words")])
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

    /// A grid laid out before its width is measured asks for a 0 wide key; an infinite one crashed SwiftUI's layout.
    func testAnUnmeasuredWidthGivesZeroWideKeys() {
        XCTAssertEqual(DockMetrics.keyWidth(dockWidth: 8, gutter: 0), 0)
    }
}
