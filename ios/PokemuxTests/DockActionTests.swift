import XCTest
@testable import Pokemux

/// The dock's action button does what the moment calls for: send what is written, else put the keyboard away, else bring it up.
final class DockActionTests: XCTestCase {
    func testWrittenInputInAnOpenScratchpadSendsWhateverTheKeyboardDoes() {
        XCTAssertEqual(DockAction.current(hasInput: true, scratchpadOpen: true, keyboardActive: false), .send)
        XCTAssertEqual(DockAction.current(hasInput: true, scratchpadOpen: true, keyboardActive: true), .send)
    }

    func testWithoutInputTheKeyboardIsTheAction() {
        XCTAssertEqual(DockAction.current(hasInput: false, scratchpadOpen: true, keyboardActive: true), .hideKeyboard)
        XCTAssertEqual(DockAction.current(hasInput: false, scratchpadOpen: true, keyboardActive: false), .showKeyboard)
        XCTAssertEqual(DockAction.current(hasInput: false, scratchpadOpen: false, keyboardActive: true), .hideKeyboard)
        XCTAssertEqual(DockAction.current(hasInput: false, scratchpadOpen: false, keyboardActive: false), .showKeyboard)
    }

    func testADraftInAStowedScratchpadCannotBeSentFromTheButton() {
        XCTAssertEqual(DockAction.current(hasInput: true, scratchpadOpen: false, keyboardActive: false), .showKeyboard)
        XCTAssertEqual(DockAction.current(hasInput: true, scratchpadOpen: false, keyboardActive: true), .hideKeyboard)
    }
}
