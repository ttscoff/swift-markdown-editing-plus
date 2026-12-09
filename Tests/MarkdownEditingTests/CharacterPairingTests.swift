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
}

