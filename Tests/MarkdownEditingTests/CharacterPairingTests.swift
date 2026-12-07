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
}
