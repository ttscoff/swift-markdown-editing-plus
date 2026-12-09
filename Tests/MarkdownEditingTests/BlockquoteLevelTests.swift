import XCTest
@testable import MarkdownEditing

final class BlockquoteLevelTests: XCTestCase {
    func testIncreaseWrapsAPlainLine() {
        let text = "hello"
        let edit = BlockquoteBehavior.adjustLevel(
            in: EditingContext(text: text, selectedRange: NSRange(location: 1, length: 0)),
            delta: 1
        )
        XCTAssertEqual(edit?.replacement, "> hello")
        XCTAssertEqual(edit?.selectedRange, NSRange(location: 3, length: 0))
    }

    func testIncreaseNestsAnExistingQuote() {
        let edit = BlockquoteBehavior.adjustLevel(
            in: EditingContext(text: "> hello", selectedRange: NSRange(location: 4, length: 0)),
            delta: 1
        )
        XCTAssertEqual(edit?.replacement, "> > hello")
        XCTAssertEqual(edit?.selectedRange, NSRange(location: 6, length: 0))
    }

    func testDecreaseRemovesOneLevel() {
        let edit = BlockquoteBehavior.adjustLevel(
            in: EditingContext(text: "> > hello", selectedRange: NSRange(location: 6, length: 0)),
            delta: -1
        )
        XCTAssertEqual(edit?.replacement, "> hello")
        XCTAssertEqual(edit?.selectedRange, NSRange(location: 4, length: 0))
    }

    func testDecreaseUnwrapsASingleQuote() {
        let edit = BlockquoteBehavior.adjustLevel(
            in: EditingContext(text: "> hello\n", selectedRange: NSRange(location: 4, length: 0)),
            delta: -1
        )
        XCTAssertEqual(edit?.replacement, "hello\n")
        XCTAssertEqual(edit?.selectedRange, NSRange(location: 2, length: 0))
    }

    func testDecreaseOnAPlainLineDoesNothing() {
        let edit = BlockquoteBehavior.adjustLevel(
            in: EditingContext(text: "hello", selectedRange: NSRange(location: 1, length: 0)),
            delta: -1
        )
        XCTAssertNil(edit)
    }

    func testIncreaseQuotesEverySelectedLine() {
        let text = "one\ntwo"
        let edit = BlockquoteBehavior.adjustLevel(
            in: EditingContext(text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length)),
            delta: 1
        )
        XCTAssertEqual(edit?.replacement, "> one\n> two")
    }

    func testIncreaseKeepsIndentAndQuotesAList() {
        let indented = BlockquoteBehavior.adjustLevel(
            in: EditingContext(text: "  hello", selectedRange: NSRange(location: 4, length: 0)),
            delta: 1
        )
        XCTAssertEqual(indented?.replacement, "  > hello")

        let list = BlockquoteBehavior.adjustLevel(
            in: EditingContext(text: "- item", selectedRange: NSRange(location: 2, length: 0)),
            delta: 1
        )
        XCTAssertEqual(list?.replacement, "> - item")
    }
}
