import XCTest
@testable import Pokemux

/// input.md INPUT-40, INPUT-43, INPUT-67, INPUT-74.
final class ShortcutKeysTests: XCTestCase {
    func testAShortcutKeyIsAPanelKeyOrModifiersThenOneCharacterOrANamedKey() {
        for key in ["Esc", "Enter", "←", "F12", "Ctrl-C", "|", "`", "Ctrl-x", "Alt-Shift-9", "Cmd-日", "Ctrl-Enter", "Alt-Esc", "Shift-F5", "Cmd-PgUp"] {
            XCTAssertTrue(ShortcutKeys.isValid(key), key)
        }
        for key in ["", "ab", "Ctrl+C", "Ctrl-", "Ctrl-ab", "Cmd-Left", "Hyper-x", "f1", "Ctrl-Ctrl-x ", "Alt- "] {
            XCTAssertFalse(ShortcutKeys.isValid(key), "'\(key)'")
        }
    }

    func testAChordShowsItsModifierSymbolsThenItsBaseKeyUppercasedWhenOneCharacter() {
        XCTAssertEqual(ShortcutKeys.parts(of: "Ctrl-a"), .chord(modifiers: [.ctrl], base: "A"))
        XCTAssertEqual(ShortcutKeys.parts(of: "Ctrl-Shift-Enter"), .chord(modifiers: [.ctrl, .shift], base: "Enter"))
        XCTAssertEqual(ShortcutKeys.parts(of: "Esc"), .plain("Esc"))
    }

    func testSavedGroupOrderOnlyOrdersTheThreeDefaultGroups() {
        XCTAssertEqual(ShortcutKeys.order(saved: nil), [0, 1, 2])
        XCTAssertEqual(ShortcutKeys.order(saved: [["Cmd", "`"], ["Esc", "Tab"], ["Ctrl-C", "Ctrl-A"]]), [2, 0, 1])
        XCTAssertEqual(ShortcutKeys.order(saved: [["Ctrl-C"]]), [1, 0, 2], "unmentioned defaults follow in default order")
        XCTAssertEqual(ShortcutKeys.order(saved: [["Esc"], ["Tab", "Ctrl"], ["x", "y"]]), [0, 1, 2], "the first saved group for each default wins; an unknown group is dropped")
    }

    /// An older record keeps the strip it showed: the default groups in saved order, then the key shortcuts; its snippets become text
    /// shortcuts with the same ids, which floating slots refer to (INPUT-72, INPUT-74).
    func testAnOlderRecordKeepsItsStripAndItsSnippetsBecomeTextShortcuts() throws {
        let json = #"{"shortcuts":[{"id":"1","name":"Undo","key":"Ctrl-Z"}],"snippets":[{"id":"2","name":"Hi","text":"echo hi"}],"groupOrder":[["Cmd","`"]]}"#
        let record = try JSONDecoder().decode(Customizations.self, from: Data(json.utf8))
        XCTAssertEqual(record.customShortcuts.map(\.id), ["1", "2"])
        XCTAssertEqual(record.customShortcuts.map(\.content), [.key("Ctrl-Z"), .text("echo hi", pressEnter: false)])
        XCTAssertEqual(ShortcutKeys.strip(record).map(\.label),
                       ["Cmd", "`", "Esc", "Tab", "Ctrl", "Alt", "Shift", "Del", "Ctrl-C", "Ctrl-A", "Ctrl-E", "Ctrl-W", "Ctrl-U", "Ctrl-K", "Undo"])
        XCTAssertEqual(ShortcutKeys.library(record).filter(\.custom).map(\.label), ["Undo", "Hi"], "the library holds every shortcut")
    }
}

/// The strip is an ordered list of library keys the user arranges (INPUT-109).
final class StripArrangementTests: XCTestCase {
    private func labels(_ record: Customizations) -> [String] { ShortcutKeys.strip(record).map(\.label) }

    func testPlacingAKeyInsertsItOrMovesItAndRemovingTakesItOffTheStripOnly() {
        var record = Customizations()
        record.place("default-F1", at: 1)
        XCTAssertEqual(Array(labels(record).prefix(3)), ["Esc", "F1", "Tab"], "a library key lands where it was dropped")
        record.place("default-Esc", at: 3)
        XCTAssertEqual(Array(labels(record).prefix(4)), ["F1", "Tab", "Esc", "Ctrl"], "a strip key moves to where it was dropped, not twice")
        record.place("default-Tab", at: 99)
        XCTAssertEqual(labels(record).last, "Tab", "past the end it goes last")
        record.unplace("default-Tab")
        XCTAssertFalse(labels(record).contains("Tab"))
        XCTAssertTrue(ShortcutKeys.library(record).contains { $0.id == "default-Tab" }, "the key stays in the library")
    }

    func testANewShortcutJoinsTheEndOfTheStripAndDeletingItRemovesItFromBoth() throws {
        var record = Customizations()
        record.unplace("default-Esc")
        try record.saveShortcut(id: nil, name: "Hi", content: .text("echo hi", pressEnter: true), now: Date(timeIntervalSince1970: 1))
        XCTAssertEqual(labels(record).last, "Hi")
        XCTAssertFalse(labels(record).contains("Esc"), "the arrangement survives adding")
        record.deleteShortcut(id: "1000")
        XCTAssertFalse(labels(record).contains("Hi"))
        XCTAssertFalse(ShortcutKeys.library(record).contains { $0.label == "Hi" })
    }

    @MainActor
    func testATextShortcutPastesItsTextThenEnterOnlyWhenAskedAndDropsOneShotModifiers() {
        let keyboard = KeyboardState()
        keyboard.modifiers.tap(.ctrl)
        let enter = Customizations.Shortcut(id: "1", name: "List", content: .text("ls", pressEnter: true))
        XCTAssertEqual(keyboard.press(ShortcutKeys.Key(shortcut: enter)), [.paste("ls"), .key("Enter")])
        XCTAssertNil(keyboard.modifiers.mode(.ctrl), "a text shortcut uses up the one-shot modifier")
        let plain = Customizations.Shortcut(id: "2", name: "List", content: .text("ls", pressEnter: false))
        XCTAssertEqual(keyboard.press(ShortcutKeys.Key(shortcut: plain)), [.paste("ls")])
    }
}

/// input.md INPUT-66, INPUT-67, INPUT-70.
final class CustomEditTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000.123)

    func testAShortcutNeedsANameAndAValidKeyAndTheyAreTrimmedAndCapped() throws {
        var record = Customizations()
        XCTAssertThrowsError(try record.saveShortcut(id: nil, name: "  ", content: .key("Ctrl-Z"), now: now)) { XCTAssertEqual($0.localizedDescription, "Name and content are required.") }
        XCTAssertThrowsError(try record.saveShortcut(id: nil, name: "Undo", content: .key("Cmd-Left"), now: now)) {
            XCTAssertEqual($0.localizedDescription, "Use a key or chord such as Enter, Ctrl-C, Alt-Enter, Cmd-Left, or a single character.")
        }
        try record.saveShortcut(id: nil, name: "  \(String(repeating: "n", count: 40))  ", content: .key(" Ctrl-Z "), now: now)
        XCTAssertEqual(record.customShortcuts.first?.name.count, 32)
        XCTAssertEqual(record.customShortcuts.first?.content, .key("Ctrl-Z"))
        XCTAssertEqual(record.customShortcuts.first?.id, "1700000000123", "the id is the creation time in milliseconds")
    }

    func testEditingKeepsTheIdAndCanTurnAKeyIntoText() throws {
        var record = Customizations()
        try record.saveShortcut(id: nil, name: "k", content: .key("F1"), now: now)
        let id = record.customShortcuts[0].id
        try record.saveShortcut(id: id, name: "renamed", content: .text("ls", pressEnter: true), now: now)
        XCTAssertEqual(record.customShortcuts, [.init(id: id, name: "renamed", content: .text("ls", pressEnter: true))])
    }

    func testATextShortcutKeepsItsTextExactlyAsTypedButNeedsSomeContent() throws {
        var record = Customizations()
        XCTAssertThrowsError(try record.saveShortcut(id: nil, name: "x", content: .text(" \n ", pressEnter: false), now: now))
        try record.saveShortcut(id: nil, name: " hello ", content: .text("  line 1\nline 2 \n", pressEnter: false), now: now)
        XCTAssertEqual(record.customShortcuts.first?.name, "hello")
        XCTAssertEqual(record.customShortcuts.first?.content, .text("  line 1\nline 2 \n", pressEnter: false))
    }
}
