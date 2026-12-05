import XCTest
@testable import Pokemux

/// scratchpad.md SCRATCH-14a: a vertical swipe in the Scratchpad's text scrolls the text until its edge, and resizes the Scratchpad from there.
final class EditorSwipeTests: XCTestCase {
    private func resizes(_ dy: CGFloat, offset: CGFloat, content: CGFloat, view: CGFloat = 100) -> Bool {
        EditorSwipe.resizes(dy: dy, offsetY: offset, contentHeight: content, viewHeight: view)
    }

    func testTextThatFitsResizesInBothDirections() {
        XCTAssertTrue(resizes(-30, offset: 0, content: 60), "up grows it")
        XCTAssertTrue(resizes(30, offset: 0, content: 60), "down shrinks it")
    }

    func testTextScrolledToItsTopOnlyResizesOnADownSwipe() {
        XCTAssertTrue(resizes(30, offset: 0, content: 400), "down at the top has nothing to scroll")
        XCTAssertFalse(resizes(-30, offset: 0, content: 400), "up scrolls the text")
    }

    func testTextScrolledToItsBottomOnlyResizesOnAnUpSwipe() {
        XCTAssertTrue(resizes(-30, offset: 300, content: 400), "up at the bottom has nothing to scroll")
        XCTAssertFalse(resizes(30, offset: 300, content: 400), "down scrolls the text back")
    }

    func testTextScrolledInTheMiddleAlwaysScrolls() {
        XCTAssertFalse(resizes(-30, offset: 150, content: 400))
        XCTAssertFalse(resizes(30, offset: 150, content: 400))
    }

    func testAnEdgeWithinHalfAPointCounts() {
        XCTAssertTrue(resizes(30, offset: 0.4, content: 400))
        XCTAssertTrue(resizes(-30, offset: 299.6, content: 400))
        XCTAssertFalse(resizes(30, offset: 2, content: 400))
    }

    func testNoMovementResizesNothing() {
        XCTAssertFalse(resizes(0, offset: 0, content: 60))
    }
}
