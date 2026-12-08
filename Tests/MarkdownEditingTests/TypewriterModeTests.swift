import XCTest
@testable import MarkdownEditing

final class TypewriterModeTests: XCTestCase {
    func testViewportFractions() {
        XCTAssertEqual(MarkdownTypewriterMode.top.viewportFraction, 0.20)
        XCTAssertEqual(MarkdownTypewriterMode.middle.viewportFraction, 0.50)
        XCTAssertEqual(MarkdownTypewriterMode.bottom.viewportFraction, 0.80)
        XCTAssertNil(MarkdownTypewriterMode.off.viewportFraction)
    }

    func testContentInsetsForMiddle() {
        let insets = TypewriterScrolling.contentInsets(
            for: .middle,
            visibleHeight: 400,
            base: NSEdgeInsets(top: 1, left: 2, bottom: 3, right: 4)
        )
        XCTAssertEqual(insets.top, 1 + 200, accuracy: 0.01)
        XCTAssertEqual(insets.bottom, 3 + 200, accuracy: 0.01)
        XCTAssertEqual(insets.left, 2, accuracy: 0.01)
        XCTAssertEqual(insets.right, 4, accuracy: 0.01)
    }

    func testContentInsetsForTop() {
        let insets = TypewriterScrolling.contentInsets(for: .top, visibleHeight: 400)
        XCTAssertEqual(insets.top, 80, accuracy: 0.01)   // 20%
        XCTAssertEqual(insets.bottom, 320, accuracy: 0.01) // 80%
    }

    func testVerticalPaddingStaysInsideTheTextView() {
        XCTAssertEqual(TypewriterScrolling.verticalPadding(for: .middle, visibleHeight: 400), 200, accuracy: 0.01)
        XCTAssertEqual(TypewriterScrolling.verticalPadding(for: .top, visibleHeight: 400), 320, accuracy: 0.01)
        XCTAssertEqual(TypewriterScrolling.verticalPadding(for: .off, visibleHeight: 400), 0, accuracy: 0.01)
    }

    func testContentInsetsOffRestoresBase() {
        let base = NSEdgeInsets(top: 5, left: 0, bottom: 5, right: 0)
        let insets = TypewriterScrolling.contentInsets(for: .off, visibleHeight: 400, base: base)
        XCTAssertEqual(insets.top, 5, accuracy: 0.01)
        XCTAssertEqual(insets.bottom, 5, accuracy: 0.01)
    }
}
