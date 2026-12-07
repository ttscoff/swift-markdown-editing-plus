import XCTest
@testable import MarkdownEditing

final class NewlineBehaviorTests: XCTestCase {
    func testFencePairing() {
        let text = "```swift"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: text.utf16.count, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.replacement, "\n\n```")
        XCTAssertEqual(edit?.selectedRange.location, text.utf16.count + 1)
    }

    func testListContinuation() {
        let text = "- item"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: text.utf16.count, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.replacement, "\n- ")
    }

    func testOrderedListIncrements() {
        let text = "1. one"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: text.utf16.count, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.replacement, "\n2. ")
    }

    func testEmptyListItemCleanup() {
        let text = "- "
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 2, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.replacement, "\n")
        XCTAssertEqual(edit?.range.location, 0)
    }

    func testBlockquoteContinuation() {
        let text = "> quote"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: text.utf16.count, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.replacement, "\n> ")
    }

    func testItalicsNotTreatedAsList() {
        let text = "*italics*"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: text.utf16.count, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        // Should not continue as list — may be nil (default newline) or header/table miss
        if let replacement = edit?.replacement {
            XCTAssertFalse(replacement.hasPrefix("\n* "))
        }
    }

    func testTaskContinuation() {
        let text = "- [x] done"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: text.utf16.count, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.replacement, "\n- [ ] ")
    }
}
