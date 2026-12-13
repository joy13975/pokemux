import XCTest

final class ReaderFlowTests: XCTestCase {
    private func shot(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(try Fixture.env("PMX_SHOT_DIR"))/\(name).png"))
    }

    func testReadQuoteCaptureAndReturn() throws {
        continueAfterFailure = false
        let app = try Fixture.launch(surfaceKey: "PMX_SHELL_SURFACE")
        func menu(_ title: String) {
            let window = app.windows.firstMatch
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.3)).press(forDuration: 0.05,
                thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)))
            XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 3))
            app.buttons[title].tap()
        }
        try shot("terminal")
        menu("Read conversation")
        let passage = app.textViews.matching(NSPredicate(format: "value CONTAINS %@", "Overlap decoding")).firstMatch
        XCTAssertTrue(passage.waitForExistence(timeout: 5))
        try shot("reader")
        let search = app.buttons["Search conversation"]
        let find = app.textFields["Find in conversation"]
        search.tap()
        XCTAssertTrue(find.waitForExistence(timeout: 3))
        find.typeText("Command")
        XCTAssertTrue(app.staticTexts["1/1"].waitForExistence(timeout: 3))
        app.buttons["Close search"].tap()
        let tool = app.textViews.matching(NSPredicate(format: "value == %@", "Command")).firstMatch
        XCTAssertTrue(tool.waitForExistence(timeout: 3))
        XCTAssertTrue(tool.isHittable)
        try shot("tool-result")

        search.tap()
        XCTAssertTrue(find.waitForExistence(timeout: 3))
        find.typeText("Overlap")
        XCTAssertTrue(app.staticTexts["1/1"].waitForExistence(timeout: 3))
        find.tap()
        find.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Overlap".count) + "Decoding")
        XCTAssertTrue(app.staticTexts["1/4"].waitForExistence(timeout: 3))
        try shot("search-1")
        app.buttons["Next result"].tap()
        XCTAssertTrue(app.staticTexts["2/4"].waitForExistence(timeout: 3))
        try shot("search-2")
        app.buttons["Next result"].tap()
        XCTAssertTrue(app.staticTexts["3/4"].waitForExistence(timeout: 3))
        try shot("search-3")
        app.buttons["Next result"].tap()
        XCTAssertTrue(app.staticTexts["4/4"].waitForExistence(timeout: 3))
        try shot("search")
        app.buttons["Close search"].tap()
        passage.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.3)).press(forDuration: 0.7)
        let quote = app.descendants(matching: .any)["Quote"].firstMatch
        XCTAssertTrue(quote.waitForExistence(timeout: 3))
        quote.tap()
        let here = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'This tab'")).firstMatch
        XCTAssertTrue(here.waitForExistence(timeout: 3))
        try shot("destinations")
        here.tap()
        let draft = app.textViews["scratch-text"]
        XCTAssertTrue(draft.waitForExistence(timeout: 3))
        XCTAssertTrue((draft.value as? String)?.contains("> Overlap") == true)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        draft.typeText("Why?")
        try shot("quote")
        menu("Capture idea")
        let idea = app.textViews["Idea"]
        XCTAssertTrue(idea.waitForExistence(timeout: 3))
        idea.typeText("Preserve quality")
        try shot("idea")
        app.buttons["Choose tab"].tap()
        here.tap()
        XCTAssertTrue(draft.waitForExistence(timeout: 3))
        let result = try XCTUnwrap(draft.value as? String)
        XCTAssertTrue(result.contains("> Overlap") && result.hasSuffix("Preserve quality"))
        app.buttons["Return to terminal"].tap()
        XCTAssertTrue(app.buttons["Scratchpad"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.tables["reader-document"].exists)
    }
}
