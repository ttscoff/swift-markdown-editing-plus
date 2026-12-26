import XCTest
@testable import MarkdownEditing

final class CharacterPairingTests: XCTestCase {
    private let options = CharacterPairing.Options()

    func testWrapSelectionKeepsSelection() {
        let ctx = EditingContext(text: "hello", selectedRange: NSRange(location: 0, length: 5))
        let edit = CharacterPairing.edit(inserting: "[", in: ctx, options: options)
        XCTAssertEqual(edit?.replacement, "[hello]")
        XCTAssertEqual(edit?.selectedRange, NSRange(location: 1, length: 5))
    }

    func testInsertPairPlacesCursorBetween() {
        let ctx = EditingContext(text: "", selectedRange: NSRange(location: 0, length: 0))
        let edit = CharacterPairing.edit(inserting: "(", in: ctx, options: options)
        XCTAssertEqual(edit?.replacement, "()")
        XCTAssertEqual(edit?.selectedRange.location, 1)
    }

    func testTypeOverClosing() {
        let ctx = EditingContext(text: "()", selectedRange: NSRange(location: 1, length: 0))
        let edit = CharacterPairing.edit(inserting: ")", in: ctx, options: options)
        XCTAssertEqual(edit?.replacement, "")
        XCTAssertEqual(edit?.selectedRange.location, 2)
    }

    func testSpaceInEmptyPair() {
        let ctx = EditingContext(text: "()", selectedRange: NSRange(location: 1, length: 0))
        let edit = CharacterPairing.edit(inserting: " ", in: ctx, options: options)
        XCTAssertEqual(edit?.range, NSRange(location: 1, length: 1))
        XCTAssertEqual(edit?.replacement, " ")
        XCTAssertEqual(edit?.selectedRange.location, 2)
    }

    func testThirdBacktickDoesNotPair() {
        let ctx = EditingContext(text: "``", selectedRange: NSRange(location: 2, length: 0))
        let edit = CharacterPairing.edit(inserting: "`", in: ctx, options: options)
        XCTAssertNil(edit)
    }

    func testDeleteEmptyPair() {
        let ctx = EditingContext(text: "()", selectedRange: NSRange(location: 1, length: 0))
        let edit = CharacterPairing.deleteBackward(in: ctx, options: options)
        XCTAssertEqual(edit?.range, NSRange(location: 0, length: 2))
        XCTAssertEqual(edit?.replacement, "")
    }

    func testHighlightWrapOptional() {
        let ctx = EditingContext(text: "hi", selectedRange: NSRange(location: 0, length: 2))
        let off = CharacterPairing.Options(enableHighlightWrap: false)
        XCTAssertNil(CharacterPairing.edit(inserting: "=", in: ctx, options: off))
        let on = CharacterPairing.Options(enableHighlightWrap: true)
        XCTAssertEqual(
            CharacterPairing.edit(inserting: "=", in: ctx, options: on)?.replacement,
            "==hi=="
        )
    }

    func testApostropheDoesNotPairInContraction() {
        let ctx = EditingContext(text: "don", selectedRange: NSRange(location: 3, length: 0))
        let edit = CharacterPairing.edit(inserting: "'", in: ctx, options: options)
        XCTAssertNil(edit, "mid-word apostrophe must insert normally, not don''")
    }

    func testApostrophePairsAfterWhitespace() {
        let ctx = EditingContext(text: "say ", selectedRange: NSRange(location: 4, length: 0))
        let edit = CharacterPairing.edit(inserting: "'", in: ctx, options: options)
        XCTAssertEqual(edit?.replacement, "''")
        XCTAssertEqual(edit?.selectedRange.location, 5)
    }

    func testPairAfterNewline() {
        let ctx = EditingContext(text: "a\n", selectedRange: NSRange(location: 2, length: 0))
        let edit = CharacterPairing.edit(inserting: "(", in: ctx, options: options)
        XCTAssertEqual(edit?.replacement, "()")
    }

    func testBracketBeforeEmojiDoesNotCrash() {
        let ctx = EditingContext(text: "🌴", selectedRange: NSRange(location: 0, length: 0))
        let edit = CharacterPairing.edit(inserting: "[", in: ctx, options: options)
        XCTAssertNil(edit)
    }

    func testBracketAfterEmojiDoesNotCrash() {
        let text = "🌴"
        let ctx = EditingContext(
            text: text,
            selectedRange: NSRange(location: (text as NSString).length, length: 0)
        )
        XCTAssertNil(CharacterPairing.edit(inserting: "[", in: ctx, options: options))
        XCTAssertNil(CharacterPairing.deleteBackward(in: ctx, options: options))
    }

    func testNoPairAfterLetterEvenForBracket() {
        let ctx = EditingContext(text: "foo", selectedRange: NSRange(location: 3, length: 0))
        XCTAssertNil(CharacterPairing.edit(inserting: "(", in: ctx, options: options))
        XCTAssertNil(CharacterPairing.edit(inserting: "*", in: ctx, options: options))
    }

    func testBracketPairsAfterClosingBracket() {
        // [label]| → [label][|] for reference links
        let ctx = EditingContext(text: "[label]", selectedRange: NSRange(location: 7, length: 0))
        let edit = CharacterPairing.edit(inserting: "[", in: ctx, options: options)
        XCTAssertEqual(edit?.replacement, "[]")
        XCTAssertEqual(edit?.selectedRange.location, 8)
    }

    func testParenPairsAfterClosingBracket() {
        // [label]| → [label](|) for inline links
        let ctx = EditingContext(text: "[label]", selectedRange: NSRange(location: 7, length: 0))
        let edit = CharacterPairing.edit(inserting: "(", in: ctx, options: options)
        XCTAssertEqual(edit?.replacement, "()")
        XCTAssertEqual(edit?.selectedRange.location, 8)
    }

    func testApostropheStillDoesNotPairAfterBracket() {
        let ctx = EditingContext(text: "[label]", selectedRange: NSRange(location: 7, length: 0))
        XCTAssertNil(CharacterPairing.edit(inserting: "'", in: ctx, options: options))
    }

    func testNoPairWhenCharacterTouchesCaretOnRight() {
        // |testing + [ must not become []|testing
        let ctx = EditingContext(text: "testing", selectedRange: NSRange(location: 0, length: 0))
        XCTAssertNil(CharacterPairing.edit(inserting: "[", in: ctx, options: options))
        XCTAssertNil(CharacterPairing.edit(inserting: "(", in: ctx, options: options))
        XCTAssertNil(CharacterPairing.edit(inserting: "*", in: ctx, options: options))
    }

    func testNoPairBeforeWordAfterWhitespace() {
        // "say |hi" + ' must not wrap into the word
        let ctx = EditingContext(text: "say hi", selectedRange: NSRange(location: 4, length: 0))
        XCTAssertNil(CharacterPairing.edit(inserting: "'", in: ctx, options: options))
        XCTAssertNil(CharacterPairing.edit(inserting: "[", in: ctx, options: options))
    }

    func testStillPairsBeforeWhitespaceOrEOF() {
        let beforeSpace = EditingContext(text: "hi there", selectedRange: NSRange(location: 2, length: 0))
        // "hi| there" — left is letter, so still blocked by left-side rule
        XCTAssertNil(CharacterPairing.edit(inserting: "[", in: beforeSpace, options: options))

        let afterSpaceBeforeSpace = EditingContext(
            text: "a  b",
            selectedRange: NSRange(location: 2, length: 0)
        )
        // "a | b" — both sides whitespace → pair
        XCTAssertEqual(
            CharacterPairing.edit(inserting: "[", in: afterSpaceBeforeSpace, options: options)?.replacement,
            "[]"
        )
    }

    func testBacktickOnMultipleLinesWrapsAFenceAndLeavesTheCaretAfterTheOpener() {
        let text = "alpha\nbeta\ngamma"
        let selection = NSRange(location: 0, length: (text as NSString).range(of: "alpha\nbeta").length)
        let ctx = EditingContext(text: text, selectedRange: selection)
        let edit = CharacterPairing.edit(inserting: "`", in: ctx, options: options)
        XCTAssertEqual(edit?.replacement, "```\nalpha\nbeta\n```")
        XCTAssertEqual(edit?.selectedRange, NSRange(location: 3, length: 0))
        let applied = (text as NSString).replacingCharacters(in: selection, with: edit?.replacement ?? "")
        XCTAssertEqual(applied, "```\nalpha\nbeta\n```\ngamma")
    }

    func testBacktickWrapLeavesTheCaretAfterTheCloserWhenTheFlagIsOff() {
        let text = "alpha\nbeta\ngamma"
        let selection = NSRange(location: 0, length: (text as NSString).range(of: "alpha\nbeta").length)
        let off = CharacterPairing.Options(enableFenceWrapCaretOnOpener: false)
        let edit = CharacterPairing.edit(
            inserting: "`",
            in: EditingContext(text: text, selectedRange: selection),
            options: off
        )
        XCTAssertEqual(edit?.replacement, "```\nalpha\nbeta\n```")
        XCTAssertEqual(edit?.selectedRange, NSRange(location: (edit?.replacement as NSString?)!.length + 1, length: 0))
    }

    func testBacktickOnPartOfALineStaysInlineCode() {
        let ctx = EditingContext(text: "alpha\nbeta", selectedRange: NSRange(location: 1, length: 4))
        let edit = CharacterPairing.edit(inserting: "`", in: ctx, options: options)
        XCTAssertEqual(edit?.replacement, "`lpha`")
        XCTAssertEqual(edit?.selectedRange, NSRange(location: 2, length: 4))
    }

    func testBacktickOnAWholeLineWrapsAFence() {
        let ctx = EditingContext(text: "alpha\nbeta", selectedRange: NSRange(location: 0, length: 5))
        let edit = CharacterPairing.edit(inserting: "`", in: ctx, options: options)
        XCTAssertEqual(edit?.replacement, "```\nalpha\n```")
        XCTAssertEqual(edit?.selectedRange, NSRange(location: 3, length: 0))

        let withNewline = EditingContext(text: "alpha\nbeta", selectedRange: NSRange(location: 0, length: 6))
        XCTAssertEqual(
            CharacterPairing.edit(inserting: "`", in: withNewline, options: options)?.replacement,
            "```\nalpha\n```\n"
        )
    }

    func testBacktickOnAWholeLineAllowsTrailingWhitespace() {
        let ctx = EditingContext(text: "alpha  \nbeta", selectedRange: NSRange(location: 0, length: 5))
        let edit = CharacterPairing.edit(inserting: "`", in: ctx, options: options)
        XCTAssertEqual(edit?.replacement, "```\nalpha\n```\n")
    }

    func testDollarWrapsAPartialSelectionInline() {
        let math = CharacterPairing.Options(enableMathWrap: true)
        let ctx = EditingContext(text: "x + y", selectedRange: NSRange(location: 0, length: 1))
        let edit = CharacterPairing.edit(inserting: "$", in: ctx, options: math)
        XCTAssertEqual(edit?.replacement, "$x$")
        XCTAssertEqual(edit?.selectedRange, NSRange(location: 1, length: 1))
    }

    func testDollarOnMultipleLinesWrapsAMathBlock() {
        let math = CharacterPairing.Options(enableMathWrap: true)
        let text = "alpha\nbeta\ngamma"
        let selection = NSRange(location: 0, length: (text as NSString).range(of: "alpha\nbeta").length)
        let edit = CharacterPairing.edit(
            inserting: "$",
            in: EditingContext(text: text, selectedRange: selection),
            options: math
        )
        XCTAssertEqual(edit?.replacement, "$$\nalpha\nbeta\n$$")
        XCTAssertEqual(edit?.selectedRange.location, selection.location + ((edit?.replacement ?? "") as NSString).length + 1)
    }

    func testDollarOnAWholeLineWrapsAMathBlock() {
        let math = CharacterPairing.Options(enableMathWrap: true)
        let ctx = EditingContext(text: "x + y\nnext", selectedRange: NSRange(location: 0, length: 5))
        let edit = CharacterPairing.edit(inserting: "$", in: ctx, options: math)
        XCTAssertEqual(edit?.replacement, "$$\nx + y\n$$")
    }

    func testDollarWrapIsOffByDefault() {
        let ctx = EditingContext(text: "x + y", selectedRange: NSRange(location: 0, length: 1))
        XCTAssertNil(CharacterPairing.edit(inserting: "$", in: ctx, options: options))
    }

    func testBacktickFenceStartsOnItsOwnLine() {
        let text = "keep alpha\nbeta"
        let selection = (text as NSString).range(of: "alpha\nbeta")
        let ctx = EditingContext(text: text, selectedRange: selection)
        let edit = CharacterPairing.edit(inserting: "`", in: ctx, options: options)
        XCTAssertEqual(edit?.replacement, "\n```\nalpha\nbeta\n```\n")
        XCTAssertEqual(
            edit?.selectedRange,
            NSRange(location: selection.location + 4, length: 0)
        )
    }

    @MainActor
    func testHandleInsertFencesAMultiLineSelection() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 120))
        textView.string = "alpha\nbeta\ngamma"
        textView.setSelectedRange(NSRange(location: 0, length: 10))
        let controller = MarkdownEditingController()
        controller.attach(to: textView)

        XCTAssertTrue(controller.handleInsert("`"))
        XCTAssertEqual(textView.string, "```\nalpha\nbeta\n```\ngamma")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 3, length: 0))
    }

    @MainActor
    func testHandleInsertLeavesFenceWrapCaretAfterTheCloserWhenTheFlagIsOff() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 120))
        textView.string = "alpha\nbeta\ngamma"
        textView.setSelectedRange(NSRange(location: 0, length: 10))
        let controller = MarkdownEditingController()
        controller.attach(to: textView)
        controller.configuration.set(.fenceWrapCaretOnOpener, enabled: false)

        XCTAssertTrue(controller.handleInsert("`"))
        XCTAssertEqual(textView.string, "```\nalpha\nbeta\n```\ngamma")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 19, length: 0))
    }

    @MainActor
    func testHandleInsertLeavesAMultiLineBacktickInlineWhenFencePairingIsOff() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 120))
        textView.string = "alpha\nbeta"
        textView.setSelectedRange(NSRange(location: 0, length: 10))
        let controller = MarkdownEditingController()
        controller.attach(to: textView)
        controller.configuration.set(.codeFencePairing, enabled: false)

        XCTAssertTrue(controller.handleInsert("`"))
        XCTAssertEqual(textView.string, "`alpha\nbeta`")
    }

    @MainActor
    func testHandleInsertLeavesDollarAloneWhenMathWrapIsOff() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 120))
        textView.string = "x + y"
        textView.setSelectedRange(NSRange(location: 0, length: 1))
        let controller = MarkdownEditingController()
        controller.attach(to: textView)
        controller.configuration.set(.mathWrap, enabled: false)

        XCTAssertFalse(controller.handleInsert("$"))
        XCTAssertEqual(textView.string, "x + y")
    }

    @MainActor
    func testHandleInsertWrapsMathWhenTheFlagIsOn() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 120))
        textView.string = "x + y\nnext"
        textView.setSelectedRange(NSRange(location: 0, length: 5))
        let controller = MarkdownEditingController()
        controller.attach(to: textView)
        controller.configuration.set(.mathWrap, enabled: true)

        XCTAssertTrue(controller.handleInsert("$"))
        XCTAssertEqual(textView.string, "$$\nx + y\n$$\nnext")
    }

    func testBacktickFenceIsInlineWhenTheFlagIsOff() {
        let text = "alpha\nbeta"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length))
        let off = CharacterPairing.Options(enableCodeFenceWrap: false)
        let edit = CharacterPairing.edit(inserting: "`", in: ctx, options: off)
        XCTAssertEqual(edit?.replacement, "`alpha\nbeta`")
    }
}

