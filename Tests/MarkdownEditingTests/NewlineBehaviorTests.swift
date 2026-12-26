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

    func testReturnOnAClosedBareOpenerMovesPastTheCloser() {
        let text = "```\nalpha\n```\nnext"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 3, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.replacement, "")
        XCTAssertEqual(edit?.selectedRange, NSRange(location: 14, length: 0))
    }

    func testReturnOnAClosedLanguageOpenerMovesPastTheCloser() {
        let text = "```swift\nalpha\n```\nnext"
        let caret = ("```swift" as NSString).length
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: caret, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.replacement, "")
        XCTAssertEqual(edit?.selectedRange, NSRange(location: (text as NSString).range(of: "next").location, length: 0))
    }

    func testReturnOnAClosedOpenerAtTheEndOfTheDocumentSitsAfterTheCloser() {
        let text = "```\nalpha\n```"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 3, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.replacement, "")
        XCTAssertEqual(edit?.selectedRange, NSRange(location: (text as NSString).length, length: 0))
    }

    func testReturnOnAFenceIsLeftAloneWhenPairingIsOff() {
        let text = "```swift\nalpha\n```\n"
        let caret = ("```swift" as NSString).length
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: caret, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init(codeFencePairing: false))
        XCTAssertNil(edit)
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

    func testReturnAtStartOfHeadingDoesNotJumpToEnd() {
        let text = "# Title"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        // Default newline at the caret — do not rewrite to end-of-line.
        XCTAssertNil(edit)
    }

    func testReturnAtEndOfHeadingBreaksOut() {
        let text = "# Title"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: text.utf16.count, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        // nil is fine (default newline); if handled, must insert at end, not move content.
        if let edit {
            XCTAssertEqual(edit.replacement, "\n")
            XCTAssertEqual(edit.range.location, text.utf16.count)
        }
    }

    func testEmptyHeadingCleanup() {
        let text = "## "
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 3, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.replacement, "\n")
        XCTAssertEqual(edit?.range.location, 0)
    }

    func testCommandReturnContinuesListFromEndOfLine() {
        let text = "- item still here\nnext"
        // Caret in the middle — ⌘↩ is Return at the end of this line, so the list continues.
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 4, length: 0))
        let edit = NewlineBehavior.commandReturn(in: ctx)
        XCTAssertEqual(edit.replacement, "\n- ")
        XCTAssertEqual(edit.range.location, 17) // after "here", before "\nnext"
        XCTAssertEqual(edit.selectedRange.location, 20) // after "\n- "
    }

    func testCommandReturnUsesTheMarkerOnThatLine() {
        let text = "1. one\n* two"
        let star = (text as NSString).range(of: "*").location
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: star + 2, length: 0))
        let edit = NewlineBehavior.commandReturn(in: ctx)
        XCTAssertEqual(edit.replacement, "\n* ")
        XCTAssertEqual(edit.range.location, (text as NSString).length)
    }

    func testCommandReturnOnPlainLineInsertsNewlineAtEnd() {
        let text = "hello world\nnext"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 2, length: 0))
        let edit = NewlineBehavior.commandReturn(in: ctx)
        XCTAssertEqual(edit.replacement, "\n")
        XCTAssertEqual(edit.range.location, 11)
        XCTAssertEqual(edit.selectedRange.location, 12)
    }

    func testCommandShiftReturnInsertsBlankLineAbove() {
        let text = "above\n# Title"
        let titleStart = (text as NSString).range(of: "#").location
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: titleStart + 2, length: 0))
        let edit = NewlineBehavior.commandShiftReturn(in: ctx)
        XCTAssertEqual(edit.replacement, "\n")
        XCTAssertEqual(edit.range.location, titleStart - 1) // on the separator before the heading
        XCTAssertEqual(edit.selectedRange.location, titleStart)
    }

    func testReturnMidListItemSplitsAtCaret() {
        let text = "- hello world"
        // Caret between "hello" and " world"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 7, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.range.location, 7)
        XCTAssertEqual(edit?.replacement, "\n-  world")
        XCTAssertEqual(edit?.selectedRange.location, 10) // after "\n- "
    }

    func testReturnAtStartOfListItemDoesNotJumpToEnd() {
        let text = "- item"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertNil(edit)
    }

    func testReturnMidBlockquoteSplitsAtCaret() {
        let text = "> hello world"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 7, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.range.location, 7)
        XCTAssertEqual(edit?.replacement, "\n>  world")
    }

    func testReturnOnIndentedListContinuationKeepsIndent() {
        let text = "- item\n  continued"
        let end = (text as NSString).length
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: end, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.replacement, "\n  ")
    }

    func testReturnMidIndentedListContinuationSplitsWithIndent() {
        let text = "- item\n  hello world"
        let world = (text as NSString).range(of: " world")
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: world.location, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.replacement, "\n   world")
    }

    func testReturnOnIndentedWhitespaceClearsItAndStays() {
        let text = "- item\n  continued\n  "
        let end = (text as NSString).length
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: end, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.range, NSRange(location: end - 2, length: 2))
        XCTAssertEqual(edit?.replacement, "")
        XCTAssertEqual(edit?.selectedRange, NSRange(location: end - 2, length: 0))
        let applied = (text as NSString).replacingCharacters(in: edit!.range, with: edit!.replacement)
        XCTAssertEqual(applied, "- item\n  continued\n")
    }

    func testReturnOnIndentedWhitespaceBeforeMoreTextLeavesOneBlankLine() {
        let text = "  continued\n  \nnext"
        let spaces = (text as NSString).range(of: "\n  \n")
        let caret = spaces.location + 1
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: caret, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        let applied = (text as NSString).replacingCharacters(in: edit!.range, with: edit!.replacement)
        XCTAssertEqual(applied, "  continued\n\nnext")
        XCTAssertEqual(edit?.selectedRange.location, caret)
    }

    func testReturnOnIndentedWhitespaceIsLeftAloneWhenContinuationIsOff() {
        let text = "  continued\n  "
        let ctx = EditingContext(
            text: text,
            selectedRange: NSRange(location: (text as NSString).length, length: 0)
        )
        let off = NewlineBehavior.Options(listContinuation: false)
        XCTAssertNil(NewlineBehavior.edit(in: ctx, options: off))
    }

    func testReturnOnBlankLineDoesNotInheritIndent() {
        let text = "- item\n"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: text.utf16.count, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        // Blank line → default newline at column 0 (no stacked / inherited indent).
        XCTAssertNil(edit)
    }

    func testReturnInPipeSentenceDoesNotAddTableRow() {
        let text = "Pick one: red | green | blue"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: (text as NSString).length, length: 0))
        XCTAssertNil(NewlineBehavior.edit(in: ctx, options: .init()))
    }

    func testReturnOnTableRowBuildsEmptyRowFromCellCount() {
        let text = """
        | red | green | blue |
        | --- | --- | --- |
        | one | two | three |
        """
        let end = (text as NSString).length
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: end, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        // Cells on the last row are " one ", " two ", " three " — spaces, not the words.
        XCTAssertEqual(edit?.replacement, "\n|     |     |       |")
        XCTAssertEqual(edit?.selectedRange.location, end + 2)
    }

    func testReturnOnTableWithoutOuterPipesDoesNotCopyOuterCells() {
        let text = """
        red | green | blue
        --- | --- | ---
        one | two | three
        """
        let end = (text as NSString).length
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: end, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.replacement, "\n    |     |      ")
        XCTAssertFalse(edit?.replacement.contains("one") ?? false)
        XCTAssertFalse(edit?.replacement.contains("three") ?? false)
        XCTAssertEqual(edit?.selectedRange.location, end + 1)
    }

    func testReturnOnTwoColumnTableWithoutOuterPipesContinues() {
        let text = """
        name | color
        --- | ---
        red | blue
        """
        let end = (text as NSString).length
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: end, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.replacement, "\n    |     ")
        XCTAssertEqual(edit?.selectedRange.location, end + 1)
    }

    func testReturnUnderAlignedSeparatorContinues() {
        let text = """
        | left | right |
        | :--- | ---: |
        | a | b |
        """
        let end = (text as NSString).length
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: end, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.replacement, "\n|   |   |")
    }

    func testReturnOnSeparatorRowDoesNotInsertAnotherRow() {
        let text = """
        | a | b |
        | --- | --- |
        """
        let end = (text as NSString).length
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: end, length: 0))
        XCTAssertNil(NewlineBehavior.edit(in: ctx, options: .init()))
    }

    func testReturnOnWhitespaceOnlyLineClearsTheIndent() {
        let text = "- item\n  "
        let end = (text as NSString).length
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: end, length: 0))
        let edit = NewlineBehavior.edit(in: ctx, options: .init())
        XCTAssertEqual(edit?.range, NSRange(location: end - 2, length: 2))
        XCTAssertEqual(edit?.replacement, "")
        XCTAssertEqual(edit?.selectedRange, NSRange(location: end - 2, length: 0))
    }
}
