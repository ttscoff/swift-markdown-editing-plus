import XCTest
@testable import MarkdownEditing

final class HTMLCommentTests: XCTestCase {
    func testWrapsSelectionInHTMLComment() {
        let ctx = EditingContext(text: "say hello", selectedRange: NSRange(location: 4, length: 5))
        let edit = HTMLComment.insert(in: ctx)
        XCTAssertEqual(edit.range, NSRange(location: 4, length: 5))
        XCTAssertEqual(edit.replacement, "<!--hello-->")
        XCTAssertEqual(edit.selectedRange, NSRange(location: 8, length: 5))
    }

    func testInsertsHTMLCommentPairWithCaretInside() {
        let ctx = EditingContext(text: "ab", selectedRange: NSRange(location: 1, length: 0))
        let edit = HTMLComment.insert(in: ctx)
        XCTAssertEqual(edit.replacement, "<!--  -->")
        XCTAssertEqual(edit.range, NSRange(location: 1, length: 0))
        XCTAssertEqual(edit.selectedRange, NSRange(location: 6, length: 0))
    }
}
