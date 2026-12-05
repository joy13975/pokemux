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

    func testTheStripGroupsAreTheDefaultsInSavedOrderThenTheCustomShortcutsLast() {
        let custom = [Customizations.Shortcut(id: "1", name: "Undo", key: "Ctrl-Z")]
        let groups = ShortcutKeys.groups(saved: [["Cmd", "`"]], custom: custom)
        XCTAssertEqual(groups.map { $0.map(\.label) }, [["Cmd", "`"], ["Esc", "Tab", "Ctrl", "Alt", "Shift", "Del"], ["Ctrl-C", "Ctrl-A", "Ctrl-E", "Ctrl-W", "Ctrl-U", "Ctrl-K"], ["Undo"]])
        XCTAssertEqual(groups.last?.first?.key, "Ctrl-Z")
    }
}

/// input.md INPUT-64, INPUT-66, INPUT-67, INPUT-69, INPUT-70.
final class CustomEditTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000.123)

    func testAShortcutNeedsANameAndAValidKeyAndTheyAreTrimmedAndCapped() throws {
        var record = Customizations()
        XCTAssertThrowsError(try record.saveShortcut(id: nil, name: "  ", key: "Ctrl-Z", now: now)) { XCTAssertEqual($0.localizedDescription, "Name and content are required.") }
        XCTAssertThrowsError(try record.saveShortcut(id: nil, name: "Undo", key: "Cmd-Left", now: now)) {
            XCTAssertEqual($0.localizedDescription, "Use a key or chord such as Enter, Ctrl-C, Alt-Enter, Cmd-Left, or a single character.")
        }
        try record.saveShortcut(id: nil, name: "  \(String(repeating: "n", count: 40))  ", key: " Ctrl-Z ", now: now)
        XCTAssertEqual(record.customShortcuts.first?.name.count, 32)
        XCTAssertEqual(record.customShortcuts.first?.key, "Ctrl-Z")
        XCTAssertEqual(record.customShortcuts.first?.id, "1700000000123", "the id is the creation time in milliseconds")
    }

    func testTheCustomGroupHoldsAtMostTenAndEditingKeepsTheId() throws {
        var record = Customizations()
        for n in 0..<10 { try record.saveShortcut(id: nil, name: "k\(n)", key: "F1", now: now.addingTimeInterval(Double(n))) }
        XCTAssertThrowsError(try record.saveShortcut(id: nil, name: "eleventh", key: "F2", now: now)) { XCTAssertEqual($0.localizedDescription, "The custom group allows up to 10 shortcuts.") }
        let id = record.customShortcuts[3].id
        try record.saveShortcut(id: id, name: "renamed", key: "Esc", now: now)
        XCTAssertEqual(record.customShortcuts[3], .init(id: id, name: "renamed", key: "Esc"))
        XCTAssertEqual(record.customShortcuts.count, 10)
        record.deleteShortcut(id: id)
        XCTAssertEqual(record.customShortcuts.count, 9)
    }

    func testASnippetKeepsItsTextExactlyAsTypedButNeedsSomeContent() throws {
        var record = Customizations()
        XCTAssertThrowsError(try record.saveSnippet(id: nil, name: "x", text: " \n ", now: now))
        try record.saveSnippet(id: nil, name: " hello ", text: "  line 1\nline 2 \n", now: now)
        XCTAssertEqual(record.customSnippets.first?.name, "hello")
        XCTAssertEqual(record.customSnippets.first?.text, "  line 1\nline 2 \n")
    }

    func testMovingAGroupReordersTheStripAndSavesEveryGroupsKeys() {
        var record = Customizations()
        record.moveGroup(at: 0, by: 1)
        XCTAssertEqual(record.groupOrder, [ShortcutKeys.defaults[1], ShortcutKeys.defaults[0], ShortcutKeys.defaults[2]])
        record.moveGroup(at: 2, by: -1)
        XCTAssertEqual(record.groupOrder, [ShortcutKeys.defaults[1], ShortcutKeys.defaults[2], ShortcutKeys.defaults[0]])
        record.moveGroup(at: 0, by: -1)
        XCTAssertEqual(record.groupOrder?.first, ShortcutKeys.defaults[1], "the first group cannot move up")
    }
}
