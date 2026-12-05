import XCTest
@testable import Pokemux

/// terminal.md TERM-94: what a selection holds, as a link or a Mac file path.
final class TerminalReferenceTests: XCTestCase {
    private func parse(_ text: String) -> TerminalReference? { TerminalReference.parse(text) }

    func testAnHttpAddressIsAURL() {
        XCTAssertEqual(parse("https://history.test/a?b=1"), .url(URL(string: "https://history.test/a?b=1")!))
        XCTAssertEqual(parse("  HTTP://Example.com  "), .url(URL(string: "HTTP://Example.com")!))
    }

    func testAnAddressWithWhitespaceInsideOrNoHostIsNothing() {
        XCTAssertNil(parse("https://a b.test"))
        XCTAssertNil(parse("https://"))
        XCTAssertNil(parse("ftp://host/file"))
    }

    func testLineBreaksInsideAnAddressAreRemovedButWhitespaceIsNot() {
        XCTAssertEqual(parse("https://history.test/long\npath"), .url(URL(string: "https://history.test/longpath")!))
        XCTAssertNil(parse("https://history.test/long \npath"))
    }

    func testAMarkdownLinkGivesItsTarget() {
        XCTAssertEqual(parse("[the docs](https://docs.test/x)"), .url(URL(string: "https://docs.test/x")!))
        XCTAssertEqual(parse("[file](/Users/me/a.png)"), .path("/Users/me/a.png"))
    }

    func testAngleBracketsAndMatchingQuotesAreRemoved() {
        XCTAssertEqual(parse("<https://a.test>"), .url(URL(string: "https://a.test")!))
        XCTAssertEqual(parse("'/tmp/it'\\''s.txt'"), .path("/tmp/it's.txt"))
        XCTAssertEqual(parse("\"/tmp/a b.txt\""), .path("/tmp/a b.txt"))
    }

    func testAFileURLGivesItsDecodedPathOnlyWithNoHostOrLocalhost() {
        XCTAssertEqual(parse("file:///Users/me/a%20b.png"), .path("/Users/me/a b.png"))
        XCTAssertEqual(parse("file://localhost/tmp/x"), .path("/tmp/x"))
        XCTAssertNil(parse("file://other-host/tmp/x"))
    }

    func testShellEscapesAreRemovedFromAPath() {
        XCTAssertEqual(parse("/Users/me/my\\ file\\ \\(1\\).png"), .path("/Users/me/my file (1).png"))
        XCTAssertEqual(parse("~/notes.txt"), .path("~/notes.txt"))
    }

    func testAPathMustBeAbsoluteOrHomeRelativeAndFreeOfControlCharacters() {
        XCTAssertNil(parse("notes.txt"))
        XCTAssertNil(parse("./notes.txt"))
        XCTAssertNil(parse("/tmp/a\u{0}b"))
        XCTAssertNil(parse("/tmp/a\nb"))
        XCTAssertNil(parse(""))
    }
}
