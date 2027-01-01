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

    func testCaretCyclesOnlyTheLineItSitsOn() {
        let text = "one\ntwo"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 1, length: 0))
        let edit = ListMarkerCycle.cycle(in: ctx)
        XCTAssertEqual(edit?.replacement, "* one\n")
        XCTAssertEqual(edit?.range, NSRange(location: 0, length: 4))
    }

    func testCycleConvertsEverySelectedParagraph() {
        let text = "one\ntwo\nthree"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length))
        let edit = ListMarkerCycle.cycle(in: ctx)
        XCTAssertEqual(edit?.replacement, "* one\n* two\n* three")
        XCTAssertEqual(edit?.selectedRange, NSRange(location: 0, length: ("* one\n* two\n* three" as NSString).length))
    }

    func testCycleConvertsEverySelectedBulletToOrdered() {
        let text = "* one\n* two\n* three"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length))
        let edit = ListMarkerCycle.cycle(in: ctx)
        XCTAssertEqual(edit?.replacement, "1. one\n2. two\n3. three")
    }

    func testCycleStripsEverySelectedOrderedItem() {
        let text = "1. one\n2. two\n3. three"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length))
        let edit = ListMarkerCycle.cycle(in: ctx)
        XCTAssertEqual(edit?.replacement, "one\ntwo\nthree")
    }

    func testCycleNumbersFromTheItemAboveTheSelection() {
        let text = "3. keep\n* more\n* also"
        let start = (text as NSString).range(of: "* more").location
        let ctx = EditingContext(
            text: text,
            selectedRange: NSRange(location: start, length: (text as NSString).length - start)
        )
        let edit = ListMarkerCycle.cycle(in: ctx)
        XCTAssertEqual(edit?.replacement, "4. more\n5. also")
        XCTAssertEqual(edit?.range.location, start)
    }

    func testCycleNumbersEachIndentSeparately() {
        let text = "* a\n  * b\n* c"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length))
        let edit = ListMarkerCycle.cycle(in: ctx)
        XCTAssertEqual(edit?.replacement, "1. a\n  1. b\n2. c")
    }

    func testCycleUsesConfiguredBulletOnEveryLine() {
        let text = "one\ntwo"
        let style = MarkdownEditingStyle(unorderedBullet: .dash)
        let ctx = EditingContext(
            text: text,
            selectedRange: NSRange(location: 0, length: (text as NSString).length),
            style: style
        )
        let edit = ListMarkerCycle.cycle(in: ctx)
        XCTAssertEqual(edit?.replacement, "- one\n- two")
    }

    func testPartialSelectionDoesNotConvertTheLineAfterIt() {
        let text = "one\ntwo\nthree"
        let throughTwo = (text as NSString).range(of: "two")
        let length = NSMaxRange(throughTwo)
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: length))
        let edit = ListMarkerCycle.cycle(in: ctx)
        XCTAssertEqual(edit?.replacement, "* one\n* two\n")
        XCTAssertEqual(edit?.range, NSRange(location: 0, length: ( "one\ntwo\n" as NSString).length))
    }

    func testCycleLeavesIndentedParagraphsUnderAList() {
        let text = "1. List item\n\n   list paragraph\n2. liste item 2"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length))
        let edit = ListMarkerCycle.cycle(in: ctx)
        XCTAssertEqual(edit?.replacement, "List item\n\n   list paragraph\nliste item 2")
    }

    func testCycleNumbersItemsAndKeepsTheIndentedParagraph() {
        let text = "* List item\n\n   list paragraph\n* liste item 2"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length))
        let edit = ListMarkerCycle.cycle(in: ctx)
        XCTAssertEqual(edit?.replacement, "1. List item\n\n   list paragraph\n2. liste item 2")
    }

    func testCycleRestoresBulletsWithoutMarkingTheIndentedParagraph() {
        let text = "List item\n\n   list paragraph\nliste item 2"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length))
        let edit = ListMarkerCycle.cycle(in: ctx)
        XCTAssertEqual(edit?.replacement, "* List item\n\n   list paragraph\n* liste item 2")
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

    func testURLPasteAcceptsAnyScheme() {
        let ctx = EditingContext(text: "", selectedRange: NSRange(location: 0, length: 0))
        let url = "hook://email/1a264e57820.341e08ce16854.1031728017187041744%40pizazoo.com"
        let edit = PasteBehavior.urlPaste(url: url, in: ctx)
        XCTAssertEqual(edit?.replacement, "<\(url)>")
    }

    func testURLPasteRejectsASchemeWithNothingAfterIt() {
        let ctx = EditingContext(text: "", selectedRange: NSRange(location: 0, length: 0))
        XCTAssertNil(PasteBehavior.urlPaste(url: "http:", in: ctx))
        XCTAssertNil(PasteBehavior.urlPaste(url: "not a url", in: ctx))
    }

    func testURLPasteAfterDefinitionMarkerIsBare() {
        let text = "[1]: "
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 5, length: 0))
        let edit = PasteBehavior.urlPaste(url: "https://example.com", in: ctx)
        XCTAssertEqual(edit?.replacement, "https://example.com")
    }

    func testURLPasteAfterDefinitionMarkerWithoutSpace() {
        let text = "[ref]:"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 6, length: 0))
        let edit = PasteBehavior.urlPaste(url: "https://example.com", in: ctx)
        XCTAssertEqual(edit?.replacement, "https://example.com")
    }

    func testURLPasteAfterFootnoteDefinitionIsBare() {
        let text = "[^1]: "
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 6, length: 0))
        let edit = PasteBehavior.urlPaste(url: "https://example.com", in: ctx)
        XCTAssertEqual(edit?.replacement, "https://example.com")
    }

    func testURLPasteInsideParenthesesIsBare() {
        let text = "[label]()"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 8, length: 0))
        let edit = PasteBehavior.urlPaste(url: "https://example.com", in: ctx)
        XCTAssertEqual(edit?.replacement, "https://example.com")
    }

    func testURLPasteAfterLinkOpenerWithoutCloserIsBare() {
        let text = "[label]("
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 8, length: 0))
        let edit = PasteBehavior.urlPaste(url: "https://example.com", in: ctx)
        XCTAssertEqual(edit?.replacement, "https://example.com")
    }

    func testURLPasteAfterImageLinkOpenerWithoutCloserIsBare() {
        let text = "![alt]("
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 7, length: 0))
        let edit = PasteBehavior.urlPaste(url: "https://example.com", in: ctx)
        XCTAssertEqual(edit?.replacement, "https://example.com")
    }

    func testURLPasteAfterALoneOpeningParenthesisStillWraps() {
        let text = "("
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 1, length: 0))
        let edit = PasteBehavior.urlPaste(url: "https://example.com", in: ctx)
        XCTAssertEqual(edit?.replacement, "<https://example.com>")
    }

    func testURLPasteInsideParenthesesAroundEmojiIsBare() {
        let text = "(🌴)"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 1, length: 0))
        let edit = PasteBehavior.urlPaste(url: "https://example.com", in: ctx)
        XCTAssertEqual(edit?.replacement, "https://example.com")
    }

    func testURLPasteInsideParenthesesWithExistingContentIsBare() {
        let text = "see ( )"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 5, length: 0))
        let edit = PasteBehavior.urlPaste(url: "https://example.com", in: ctx)
        XCTAssertEqual(edit?.replacement, "https://example.com")
    }

    func testMarkdownLinkPutsCaretInTheDestination() {
        let selected = EditingContext(text: "docs", selectedRange: NSRange(location: 0, length: 4))
        let edit = EmphasisBehavior.insertMarkdownLink(in: selected)
        XCTAssertEqual(edit.replacement, "[docs]()")
        XCTAssertEqual(edit.selectedRange, NSRange(location: 7, length: 0))

        let caret = EditingContext(text: "docs", selectedRange: NSRange(location: 4, length: 0))
        let inserted = EmphasisBehavior.insertMarkdownLink(in: caret)
        XCTAssertEqual(inserted.replacement, "[]()")
        XCTAssertEqual(inserted.selectedRange, NSRange(location: 5, length: 0))
    }

    func testImageLinkIncludesBangAndKeepsTheCaret() {
        let selected = EditingContext(text: "docs", selectedRange: NSRange(location: 0, length: 4))
        let edit = EmphasisBehavior.insertMarkdownLink(in: selected, image: true)
        XCTAssertEqual(edit.replacement, "![docs]()")
        XCTAssertEqual(edit.selectedRange, NSRange(location: 8, length: 0))

        let caret = EditingContext(text: "", selectedRange: NSRange(location: 0, length: 0))
        let inserted = EmphasisBehavior.insertMarkdownLink(in: caret, image: true)
        XCTAssertEqual(inserted.replacement, "![]()")
        XCTAssertEqual(inserted.selectedRange, NSRange(location: 2, length: 0))
    }

    func testEmphasisToggle() {
        let ctx = EditingContext(text: "word", selectedRange: NSRange(location: 0, length: 4))
        let edit = EmphasisBehavior.toggleBold(in: ctx)
        XCTAssertEqual(edit.replacement, "**word**")
        let wrapped = EditingContext(text: "**word**", selectedRange: NSRange(location: 0, length: 8))
        let unwrapped = EmphasisBehavior.toggleBold(in: wrapped)
        XCTAssertEqual(unwrapped.replacement, "word")
    }

    func testEmphasisToggleUnwrapsSurroundingMarkers() {
        // Select the word inside **word**, not the markers.
        let ctx = EditingContext(text: "**word**", selectedRange: NSRange(location: 2, length: 4))
        let edit = EmphasisBehavior.toggleBold(in: ctx)
        XCTAssertEqual(edit.range, NSRange(location: 0, length: 8))
        XCTAssertEqual(edit.replacement, "word")
        XCTAssertEqual(edit.selectedRange, NSRange(location: 0, length: 4))
    }

    func testEmphasisToggleItalicSurrounding() {
        let ctx = EditingContext(text: "_word_", selectedRange: NSRange(location: 1, length: 4))
        let edit = EmphasisBehavior.toggleItalic(in: ctx)
        XCTAssertEqual(edit.replacement, "word")
    }

    func testEmphasisToggleDoesNotStack() {
        var ctx = EditingContext(text: "word", selectedRange: NSRange(location: 0, length: 4))
        let once = EmphasisBehavior.toggleBold(in: ctx)
        XCTAssertEqual(once.replacement, "**word**")
        ctx = EditingContext(text: "**word**", selectedRange: NSRange(location: 2, length: 4))
        let twice = EmphasisBehavior.toggleBold(in: ctx)
        XCTAssertEqual(twice.replacement, "word")
        XCTAssertFalse(twice.replacement.contains("****"))
    }

    func testEmphasisToggleWordAtCaret() {
        let ctx = EditingContext(text: "**hello**", selectedRange: NSRange(location: 4, length: 0))
        let edit = EmphasisBehavior.toggleBold(in: ctx)
        XCTAssertEqual(edit.replacement, "hello")
    }

    func testItalicDoesNotStripBoldStars() {
        let ctx = EditingContext(text: "**word**", selectedRange: NSRange(location: 2, length: 4))
        let edit = EmphasisBehavior.toggleItalic(in: ctx)
        // Should wrap with italic, not strip bold
        XCTAssertEqual(edit.replacement, "_word_")
        XCTAssertEqual(edit.range, NSRange(location: 2, length: 4))
    }

    func testIndent() {
        let ctx = EditingContext(
            text: "line",
            selectedRange: NSRange(location: 0, length: 0),
            style: MarkdownEditingStyle(indentMode: .spaces(2))
        )
        let edit = IndentBehavior.indent(in: ctx, outdent: false)
        XCTAssertEqual(edit?.replacement.trimmingCharacters(in: .newlines), "  line")
        XCTAssertEqual(edit?.selectedRange.location, 2)
    }

    func testInsertUnitOnBlankLine() {
        let ctx = EditingContext(
            text: "a\n\nb",
            selectedRange: NSRange(location: 2, length: 0),
            style: MarkdownEditingStyle(indentMode: .tabs)
        )
        let edit = IndentBehavior.insertUnit(in: ctx)
        XCTAssertEqual(edit.replacement, "\t")
        XCTAssertEqual(edit.range, NSRange(location: 2, length: 0))
        XCTAssertEqual(edit.selectedRange.location, 3)
    }

    func testInsertUnitEmptyDocument() {
        let ctx = EditingContext(
            text: "",
            selectedRange: NSRange(location: 0, length: 0),
            style: MarkdownEditingStyle(indentMode: .spaces(4))
        )
        let edit = IndentBehavior.insertUnit(in: ctx)
        XCTAssertEqual(edit.replacement, "    ")
        XCTAssertEqual(edit.selectedRange.location, 4)
    }

    func testInsertUnitBeginningOfLine() {
        let ctx = EditingContext(
            text: "hello",
            selectedRange: NSRange(location: 0, length: 0),
            style: MarkdownEditingStyle(indentMode: .tabs)
        )
        let edit = IndentBehavior.insertUnit(in: ctx)
        XCTAssertEqual(edit.replacement, "\t")
        XCTAssertEqual(edit.range.location, 0)
        XCTAssertEqual(edit.selectedRange.location, 1)
    }

    func testTabInListItemIndentsRatherThanInserts() {
        let text = "- hello world"
        // Caret in the middle of the item text
        let ctx = EditingContext(
            text: text,
            selectedRange: NSRange(location: 8, length: 0),
            style: MarkdownEditingStyle(indentMode: .spaces(2))
        )
        let edit = IndentBehavior.tabEdit(in: ctx, outdent: false)
        XCTAssertEqual(edit?.replacement, "  - hello world")
        XCTAssertTrue(IndentBehavior.isInListItem(ctx))
    }

    func testShiftTabInListItemOutdents() {
        let text = "  - hello"
        let ctx = EditingContext(
            text: text,
            selectedRange: NSRange(location: 6, length: 0),
            style: MarkdownEditingStyle(indentMode: .spaces(2))
        )
        let edit = IndentBehavior.tabEdit(in: ctx, outdent: true)
        XCTAssertEqual(edit?.replacement, "- hello")
    }

    func testTabOutsideListStillInsertsUnit() {
        let text = "paragraph"
        let ctx = EditingContext(
            text: text,
            selectedRange: NSRange(location: 0, length: 0),
            style: MarkdownEditingStyle(indentMode: .tabs)
        )
        let edit = IndentBehavior.tabEdit(in: ctx, outdent: false)
        XCTAssertEqual(edit?.replacement, "\t")
        XCTAssertEqual(edit?.range.length, 0)
    }

    func testTabOnListContinuationIndents() {
        let text = "- item\n  continued"
        let loc = (text as NSString).range(of: "continued").location
        let ctx = EditingContext(
            text: text,
            selectedRange: NSRange(location: loc, length: 0),
            style: MarkdownEditingStyle(indentMode: .spaces(2))
        )
        XCTAssertTrue(IndentBehavior.isInListItem(ctx))
        let edit = IndentBehavior.tabEdit(in: ctx, outdent: false)
        XCTAssertEqual(edit?.replacement, "    continued")
    }

    func testTabInListItemInsertsWhenFlagOff() {
        let text = "- hello world"
        let ctx = EditingContext(
            text: text,
            selectedRange: NSRange(location: 8, length: 0),
            style: MarkdownEditingStyle(indentMode: .tabs)
        )
        let edit = IndentBehavior.tabEdit(in: ctx, outdent: false, listItemTabIndent: false)
        XCTAssertEqual(edit?.replacement, "\t")
        XCTAssertEqual(edit?.range, NSRange(location: 8, length: 0))
    }
}