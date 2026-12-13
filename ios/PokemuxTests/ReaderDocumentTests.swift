import SwiftUI
import XCTest
@testable import Pokemux

final class ReaderDocumentTests: XCTestCase {
    @MainActor
    func testClosingToolSearchKeepsTheResultAndRestoresBackToItsGroup() async throws {
        let output = "Tool output"
        let messages = [
            ReaderMessage(id: "start", role: "user", text: "Run the tools", images: nil),
            ReaderMessage(id: "shell", role: "tool", text: "Shell", images: nil),
            ReaderMessage(id: "file", role: "tool", text: output, images: nil),
            ReaderMessage(id: "end", role: "assistant", text: String(repeating: "Result. ", count: 180), images: nil),
        ]
        let model = AppModel(defaults: .empty(#function))

        for savedAsBack in [false, true] {
            var position = ReaderPosition(searching: true)
            position.progress.query = "output"
            func document() -> ReaderDocument {
                ReaderDocument(model: model, messages: messages, position: Binding(get: { position }, set: { position = $0 }),
                               quote: { _ in }, openReference: { _ in }, loadOlder: nil)
            }
            let table = ReaderTable(document())
            table.frame.size = CGSize(width: 393, height: 240)
            let search = document()
            XCTAssertEqual(search.matches.count, 1)
            table.show(search, matches: search.matches)
            await withCheckedContinuation { (painted: CheckedContinuation<Void, Never>) in
                DispatchQueue.main.async { painted.resume() }
            }

            table.layoutIfNeeded()
            let toolGroup = IndexPath(row: 2, section: 0)
            let groupTop = table.rectForRow(at: toolGroup).minY
            let resultTop = table.contentOffset.y
            XCTAssertGreaterThan(resultTop, groupTop)

            if savedAsBack { table.jump() }
            position.searching = false
            table.show(document(), matches: [])
            table.layoutIfNeeded()

            if savedAsBack {
                table.jump()
                XCTAssertEqual(table.contentOffset.y, groupTop, accuracy: 0.5)
            } else {
                XCTAssertTrue(table.visibleCells.contains(where: { readerText(in: $0)?.text == output }))
                XCTAssertEqual(table.contentOffset.y, resultTop, accuracy: 0.5)
            }
        }
    }

    @MainActor
    func testPrependingToolCallsPreservesTheOpenGroupAndBackPosition() async {
        let output = "Saved tool output"
        let tool = ReaderMessage(id: "saved", role: "tool", text: output, images: nil)
        let latest = ReaderMessage(id: "latest", role: "assistant", text: String(repeating: "Result. ", count: 180), images: nil)
        let earlier = [
            ReaderMessage(id: "earlier", role: "assistant", text: "Earlier results", images: nil),
            ReaderMessage(id: "previous", role: "tool", text: "Previous tool", images: nil),
        ]
        let model = AppModel(defaults: .empty(#function))
        for savedAsBack in [false, true] {
            var position = ReaderPosition(searching: true)
            var messages = [tool, latest]
            position.progress.query = output
            func document() -> ReaderDocument {
                ReaderDocument(model: model, messages: messages, position: Binding(get: { position }, set: { position = $0 }),
                               quote: { _ in }, openReference: { _ in }, loadOlder: {})
            }
            let table = ReaderTable(document())
            table.frame.size = CGSize(width: 393, height: 240)
            func show() {
                let value = document()
                table.show(value, matches: value.matches)
                table.layoutIfNeeded()
            }
            show()
            await withCheckedContinuation { (painted: CheckedContinuation<Void, Never>) in
                DispatchQueue.main.async { painted.resume() }
            }
            if savedAsBack { table.jump() }
            position.searching = false
            show()
            if savedAsBack {
                position.searching = true
                position.progress.query = "No match"
                show()
            }

            messages = earlier + messages
            show()
            if savedAsBack { table.jump() }

            XCTAssertTrue(table.visibleCells.contains(where: { readerText(in: $0)?.text == output }),
                          savedAsBack ? "Back returns to the saved tool" : "The tool stays expanded and in view")
        }
    }

    @MainActor
    func testSearchMarksEachSelectedOccurrenceInRenderedText() throws {
        let passage = "Decoding takes more than half the time. Decoding is the bottleneck."
        let stage = "Decoding stage"
        let messages = [
            ReaderMessage(id: "answer", role: "assistant", text: "\(passage)\n\n\(stage)", images: nil),
        ]
        let position = ReaderPosition(searching: true)
        position.progress.query = "Decoding"
        let document = ReaderDocument(model: AppModel(defaults: .empty(#function)), messages: messages, position: .constant(position),
                                      quote: { _ in }, openReference: { _ in }, loadOlder: nil)
        let table = ReaderTable(document)
        table.frame.size = CGSize(width: 393, height: 240)
        let first = (passage as NSString).range(of: "Decoding")
        let second = (passage as NSString).range(of: "Decoding", options: .backwards)
        let third = (stage as NSString).range(of: "Decoding")
        let matches = document.matches
        XCTAssertEqual(matches.count, 3)

        func highlight(at row: Int, range: NSRange) throws -> UIColor {
            let cell = try XCTUnwrap(table.cellForRow(at: IndexPath(row: row, section: 0)))
            let text = try XCTUnwrap(readerText(in: cell))
            var markedRange = NSRange()
            let color = try XCTUnwrap(text.textStorage.attribute(.backgroundColor, at: range.location, effectiveRange: &markedRange) as? UIColor)
            XCTAssertEqual(markedRange, range)
            return color
        }

        for selected in matches.indices {
            position.progress.match = selected
            table.show(document, matches: matches)
            table.layoutIfNeeded()
            let highlights = try [highlight(at: 1, range: first), highlight(at: 1, range: second), highlight(at: 2, range: third)]
            let inactive = highlights.indices.filter { $0 != selected }
            XCTAssertEqual(highlights[inactive[0]], highlights[inactive[1]])
            XCTAssertNotEqual(highlights[selected], highlights[inactive[0]])
        }
    }

    @MainActor
    private func readerText(in cell: UITableViewCell) -> UITextView? {
        cell.contentView.subviews.flatMap(\.subviews).compactMap { $0 as? UITextView }.first
    }

    func testCodeAndTableStayIndependentOfParagraphWrapping() throws {
        let parts = try ReaderPart.parse("""
        See [source](/tmp/集計.swift)

        | Item | Cost |
        | ---- | ---- |
        | 小計 | 19 |

        ```swift
        if ok {
            output()
        }
        ```
        """)
        XCTAssertEqual(parts.count, 3)
        XCTAssertEqual(parts.first?.body.runs.first(where: { $0.link != nil })?.link?.path, "/tmp/集計.swift")
        let table = try XCTUnwrap(parts.first { $0.kind == .table })
        XCTAssertEqual(String(table.body.characters), "Item\tCost\n小計\t19")
        let code = try XCTUnwrap(parts.first { $0.kind == .code })
        XCTAssertEqual(String(code.body.characters), "if ok {\n    output()\n}")
    }

    func testOrderedListsPreserveNumberingAndBlankCellsKeepTheirColumn() throws {
        let parts = try ReaderPart.parse("""
        7. Prepare
        8. Execute

        | Left | Right |
        | ---- | ----- |
        |      | Ready |
        """)
        XCTAssertEqual(parts.map { String($0.body.characters) }, ["7. Prepare", "8. Execute", "Left\tRight\n\tReady"])
    }
}
