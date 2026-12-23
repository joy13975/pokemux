import XCTest
@testable import Pokemux

final class CompletionTests: XCTestCase {
    func testFileChoiceInMultilineDraftPreservesSuffixAndAgentSyntax() throws {
        let before = "日本語🎯\nReview @Foo"
        for agent in ["Claude", "Codex"] {
            let source = CompletionCatalog(agent: agent, commands: [], files: ["src/Foo.swift"])
            let draft = before + "x please"
            let choice = try XCTUnwrap(source.matches(draft, caret: NSRange(location: before.utf16.count, length: 0)).first)
            let edited = (draft as NSString).replacingCharacters(in: choice.range, with: choice.insert)
            XCTAssertEqual(edited, agent == "Claude" ? "日本語🎯\nReview @src/Foo.swift please" : "日本語🎯\nReview src/Foo.swift please")
        }
    }

    func testSkillsAndShellArguments() throws {
        let codex = CompletionCatalog(agent: "Codex", commands: [.init(name: "$ship-it", description: "Ship")], files: [])
        XCTAssertEqual(codex.matches("use $sh", caret: NSRange(location: 7, length: 0)).first?.insert, "$ship-it ")
        XCTAssertTrue(codex.matches("use $sh", caret: NSRange(location: 4, length: 3)).isEmpty)
        let shell = CompletionCatalog(agent: "Shell", commands: [.init(name: "git checkout", description: "")], files: ["two words.txt"])
        for (draft, expected) in [("git chec", "git checkout "), ("cat tw", "cat 'two words.txt' ")] {
            let choice = try XCTUnwrap(shell.matches(draft, caret: NSRange(location: draft.utf16.count, length: 0)).first)
            XCTAssertEqual((draft as NSString).replacingCharacters(in: choice.range, with: choice.insert), expected)
        }
    }
}
