import XCTest
@testable import Pokemux

final class ReaderDocumentTests: XCTestCase {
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
