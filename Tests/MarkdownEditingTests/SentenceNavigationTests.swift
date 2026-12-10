import AppKit
import XCTest
@testable import MarkdownEditing

final class SentenceNavigationTests: XCTestCase {
    private let prose = "Hello world. Next one. Last."

    func testRightJumpsToTheNextSentence() {
        let edit = SentenceNavigation.moveForward(in: context(prose, caret: 6))
        XCTAssertEqual(edit?.selectedRange, NSRange(location: 13, length: 0))
    }

    func testRightFromASentenceStartSkipsToTheOneAfter() {
        let edit = SentenceNavigation.moveForward(in: context(prose, caret: 13))
        XCTAssertEqual(edit?.selectedRange.location, 23)
    }

    func testRightOnTheLastSentenceDoesNotMove() {
        let last = (prose as NSString).range(of: "Last").location
        XCTAssertNil(SentenceNavigation.moveForward(in: context(prose, caret: last)))
    }

    func testLeftFromTheMiddleGoesToThisSentence() {
        let edit = SentenceNavigation.moveBackward(in: context(prose, caret: 16))
        XCTAssertEqual(edit?.selectedRange.location, 13)
    }

    func testLeftAtTheStartGoesToThePreviousSentence() {
        let edit = SentenceNavigation.moveBackward(in: context(prose, caret: 13))
        XCTAssertEqual(edit?.selectedRange.location, 0)
    }

    func testLeftAtTheFirstSentenceDoesNotMove() {
        XCTAssertNil(SentenceNavigation.moveBackward(in: context(prose, caret: 0)))
    }

    func testABlankLineIsNotASentenceStop() {
        let text = "One.\n\nTwo."
        let two = (text as NSString).range(of: "Two").location
        XCTAssertEqual(
            SentenceNavigation.moveForward(in: context(text, caret: 1))?.selectedRange.location,
            two
        )
        XCTAssertEqual(
            SentenceNavigation.moveBackward(in: context(text, caret: two))?.selectedRange.location,
            0
        )
    }

    func testAnAbbreviationStaysInsideTheSentence() {
        let text = "Mr. Smith went home. Then he left."
        let then = (text as NSString).range(of: "Then").location
        XCTAssertEqual(
            SentenceNavigation.moveForward(in: context(text, caret: 0))?.selectedRange.location,
            then
        )
    }

    func testLeadingSpaceIsNotTheStartOfTheSentence() {
        let text = "  Hello. There."
        XCTAssertNil(SentenceNavigation.moveBackward(in: context(text, caret: 0)))
        XCTAssertEqual(
            SentenceNavigation.moveBackward(in: context(text, caret: 4))?.selectedRange.location,
            2
        )
        // The spaces before "Hello" are before the sentence, so → lands on "H".
        XCTAssertEqual(
            SentenceNavigation.moveForward(in: context(text, caret: 0))?.selectedRange.location,
            2
        )
        XCTAssertEqual(
            SentenceNavigation.moveForward(in: context(text, caret: 4))?.selectedRange.location,
            (text as NSString).range(of: "There").location
        )
    }

    func testASelectionUsesItsFarEdge() {
        let text = prose
        let world = (text as NSString).range(of: "world")
        let forward = SentenceNavigation.moveForward(
            in: EditingContext(text: text, selectedRange: world)
        )
        XCTAssertEqual(forward?.selectedRange.location, 13)
        let backward = SentenceNavigation.moveBackward(
            in: EditingContext(text: text, selectedRange: world)
        )
        XCTAssertEqual(backward?.selectedRange.location, 0)
    }

    private func context(_ text: String, caret: Int) -> EditingContext {
        EditingContext(text: text, selectedRange: NSRange(location: caret, length: 0))
    }
}

@MainActor
final class SentenceNavigationKeyTests: XCTestCase {
    func testOptionCommandRightMovesAndConsumesTheKey() {
        let harness = ShortcutHarness("Hello world. Next one.")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertTrue(harness.textView.markdownController.handleKeyDown(arrow(keyCode: 124, flags: [.option, .command])))
        XCTAssertEqual(harness.textView.selectedRange().location, 13)
    }

    func testOptionCommandLeftFromTheMiddleReturnsToTheSentenceStart() {
        let harness = ShortcutHarness("Hello world. Next one.")
        harness.textView.setSelectedRange(NSRange(location: 16, length: 0))
        XCTAssertTrue(harness.textView.markdownController.handleKeyDown(arrow(keyCode: 123, flags: [.option, .command])))
        XCTAssertEqual(harness.textView.selectedRange().location, 13)
    }

    func testTurningSentenceNavigationOffLeavesTheKeyAlone() {
        let harness = ShortcutHarness("Hello world. Next one.")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 0))
        harness.textView.markdownConfiguration.set(.sentenceNavigation, enabled: false)
        XCTAssertFalse(harness.textView.markdownController.handleKeyDown(arrow(keyCode: 124, flags: [.option, .command])))
        XCTAssertEqual(harness.textView.selectedRange().location, 0)
    }

    private func arrow(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: flags,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "",
            charactersIgnoringModifiers: "",
            isARepeat: false,
            keyCode: keyCode
        )!
    }
}
