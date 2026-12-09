import AppKit
import XCTest
@testable import MarkdownEditing

@MainActor
final class MultiCursorHarness {
    let window: NSWindow
    let textView: MarkdownTextView
    var controller: MarkdownEditingController { textView.markdownController }

    init(_ text: String) {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        textView = MarkdownTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 320))
        textView.string = text
        textView.allowsUndo = true
        window.contentView = textView
    }
}

@MainActor
final class MultiCursorControllerTests: XCTestCase {
    func testSplitThenInsertEditsEveryLine() {
        let harness = MultiCursorHarness("alpha\nbeta")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        XCTAssertTrue(harness.controller.splitSelectionIntoLines())
        XCTAssertEqual(harness.controller.multiCursorRanges.map(\.location), [5, 10])
        XCTAssertTrue(harness.controller.handleMultiCursorInsert("-"))
        XCTAssertEqual(harness.textView.string, "alpha-\nbeta-")
        // After both dashes the primary caret is at the end of the string (12).
        // The engine shifts the second caret by the first insert as well.
        XCTAssertEqual(harness.textView.selectedRange().location, 12)
    }

    func testUndoRestoresTextAndCarets() {
        let harness = MultiCursorHarness("alpha\nbeta")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        XCTAssertTrue(harness.controller.splitSelectionIntoLines())
        XCTAssertTrue(harness.controller.handleMultiCursorInsert("-"))
        harness.textView.undoManager?.undo()
        XCTAssertEqual(harness.textView.string, "alpha\nbeta")
        XCTAssertEqual(harness.controller.multiCursorRanges.map(\.location), [5, 10])
    }

    func testSecondInsertCoalescesIntoOneUndo() {
        let harness = MultiCursorHarness("alpha\nbeta")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        _ = harness.controller.splitSelectionIntoLines()
        _ = harness.controller.handleMultiCursorInsert("X")
        _ = harness.controller.handleMultiCursorInsert("Y")
        harness.textView.undoManager?.undo()
        XCTAssertEqual(harness.textView.string, "alpha\nbeta")
    }

    func testFlagOffRefusesSplit() {
        let harness = MultiCursorHarness("alpha\nbeta")
        harness.controller.configuration.set(.multipleCursors, enabled: false)
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        XCTAssertFalse(harness.controller.splitSelectionIntoLines())
        XCTAssertTrue(harness.controller.multiCursorRanges.isEmpty)
    }

    func testReturnInsertsAPlainNewlineAtEveryCaret() {
        let harness = MultiCursorHarness("alpha\nbeta")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        _ = harness.controller.splitSelectionIntoLines()
        harness.textView.insertNewline(nil)
        XCTAssertEqual(harness.textView.string, "alpha\n\nbeta\n")
    }

    func testBoldClearsExtraCaretsThenRunsOnThePrimary() {
        let harness = MultiCursorHarness("alpha\nbeta")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        _ = harness.controller.splitSelectionIntoLines()
        harness.textView.markdownToggleBold(nil)
        XCTAssertTrue(harness.controller.multiCursorRanges.isEmpty)
        XCTAssertTrue(harness.textView.string.contains("**"))
    }

    func testPasteReplacesEveryRange() {
        let harness = MultiCursorHarness("alpha\nbeta")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        _ = harness.controller.splitSelectionIntoLines()
        XCTAssertTrue(harness.controller.handleMultiCursorPaste("!"))
        XCTAssertEqual(harness.textView.string, "alpha!\nbeta!")
    }

    func testTabDropsExtraCaretsThenEditsThePrimaryOnly() {
        let harness = MultiCursorHarness("alpha\nbeta")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        XCTAssertTrue(harness.controller.splitSelectionIntoLines())
        XCTAssertEqual(harness.controller.multiCursorRanges.map(\.location), [5, 10])
        _ = harness.controller.handleTab(backtab: false)
        XCTAssertTrue(harness.controller.multiCursorRanges.isEmpty)
        // Primary caret is the end of "beta". A session tab would mark both lines.
        XCTAssertEqual(harness.textView.string, "alpha\nbeta\t")
    }

    func testCommandRightBracketDropsExtraCarets() throws {
        let harness = MultiCursorHarness("alpha\nbeta")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        XCTAssertTrue(harness.controller.splitSelectionIntoLines())
        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: .command,
                timestamp: 0,
                windowNumber: harness.window.windowNumber,
                context: nil,
                characters: "]",
                charactersIgnoringModifiers: "]",
                isARepeat: false,
                keyCode: 30
            )
        )
        XCTAssertTrue(harness.controller.handleKeyDown(event))
        XCTAssertTrue(harness.controller.multiCursorRanges.isEmpty)
        XCTAssertEqual(harness.textView.string, "alpha\nbeta\t")
    }

    func testSetSelectedRangesClearsCaretsAndKeepsCallerRange() {
        let harness = MultiCursorHarness("alpha\nbeta")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        XCTAssertTrue(harness.controller.splitSelectionIntoLines())
        let caller = NSRange(location: 0, length: 0)
        harness.textView.setSelectedRanges(
            [NSValue(range: caller)],
            affinity: .downstream,
            stillSelecting: false
        )
        XCTAssertTrue(harness.controller.multiCursorRanges.isEmpty)
        XCTAssertEqual(harness.textView.selectedRange(), caller)
    }

    func testDisablingMultipleCursorsDropsStoredCarets() {
        let harness = MultiCursorHarness("alpha\nbeta")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        XCTAssertTrue(harness.controller.splitSelectionIntoLines())
        let primary = harness.textView.selectedRange()
        harness.controller.configuration.set(.multipleCursors, enabled: false)
        XCTAssertTrue(harness.controller.multiCursorRanges.isEmpty)
        XCTAssertFalse(harness.controller.multiCursorIsActive())
        XCTAssertEqual(harness.textView.selectedRange(), primary)
    }
}
