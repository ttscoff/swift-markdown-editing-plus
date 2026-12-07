import XCTest
@testable import MarkdownEditing

final class ListAndPasteTests: XCTestCase {
    func testCycleParagraphToUnordered() {
        let text = "**Some test** text"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: 0))
        let edit = ListMarkerCycle.cycle(in: ctx)
        XCTAssertEqual(edit?.replacement.trimmingCharacters(in: .newlines), "* **Some test** text")
    }

    func testCycleUnorderedToOrdered() {
        let text = "* item"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 2, length: 0))
        let edit = ListMarkerCycle.cycle(in: ctx)
        XCTAssertTrue(edit?.replacement.hasPrefix("1. ") == true)
    }

    func testCycleOrderedToEmpty() {
        let text = "1. item"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 3, length: 0))
        let edit = ListMarkerCycle.cycle(in: ctx)
        XCTAssertEqual(edit?.replacement.trimmingCharacters(in: .newlines), "item")
    }

    func testRenumber() {
        let text = "1. a\n3. b\n7. c"
        let edit = ListRenumber.renumber(in: text)
        XCTAssertEqual(edit?.replacement, "1. a\n2. b\n3. c")
    }

    func testURLPasteWithSelection() {
        let ctx = EditingContext(text: "Click here", selectedRange: NSRange(location: 0, length: 10))
        let edit = PasteBehavior.urlPaste(url: "https://example.com", in: ctx)
        XCTAssertEqual(edit?.replacement, "[Click here](https://example.com)")
    }

    func testURLPasteWithoutSelection() {
        let ctx = EditingContext(text: "", selectedRange: NSRange(location: 0, length: 0))
        let edit = PasteBehavior.urlPaste(url: "https://example.com", in: ctx)
        XCTAssertEqual(edit?.replacement, "<https://example.com>")
    }

    func testEmphasisToggle() {
        let ctx = EditingContext(text: "word", selectedRange: NSRange(location: 0, length: 4))
        let edit = EmphasisBehavior.toggleBold(in: ctx)
        XCTAssertEqual(edit.replacement, "**word**")
        let wrapped = EditingContext(text: "**word**", selectedRange: NSRange(location: 0, length: 8))
        let unwrapped = EmphasisBehavior.toggleBold(in: wrapped)
        XCTAssertEqual(unwrapped.replacement, "word")
    }

    func testIndent() {
        let ctx = EditingContext(
            text: "line",
            selectedRange: NSRange(location: 0, length: 0),
            style: MarkdownEditingStyle(indentMode: .spaces(2))
        )
        let edit = IndentBehavior.indent(in: ctx, outdent: false)
        XCTAssertEqual(edit?.replacement.trimmingCharacters(in: .newlines), "  line")
    }
}
