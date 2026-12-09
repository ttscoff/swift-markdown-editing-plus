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

    func testCommandClickAddsACaret() {
        let harness = MultiCursorHarness("hello")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertTrue(harness.controller.toggleMultiCursor(at: 5))
        XCTAssertEqual(harness.controller.multiCursorRanges.map(\.location), [0, 5])
    }

    func testCommandClickOnACaretRemovesIt() {
        let harness = MultiCursorHarness("hello")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 0))
        _ = harness.controller.toggleMultiCursor(at: 5)
        _ = harness.controller.toggleMultiCursor(at: 5)
        XCTAssertTrue(harness.controller.multiCursorRanges.isEmpty)
        XCTAssertEqual(harness.textView.selectedRange().location, 0)
    }

    func testOptionDragBuildsRangesFromFragments() {
        let fragments = [
            MultiCursorFragment(usedRect: CGRect(x: 0, y: 0, width: 40, height: 14), contentRange: NSRange(location: 0, length: 4)),
            MultiCursorFragment(usedRect: CGRect(x: 0, y: 14, width: 20, height: 14), contentRange: NSRange(location: 5, length: 2))
        ]
        let ranges = MultiCursorEngine.rangesInBox(
            CGRect(x: 30, y: 0, width: 20, height: 28),
            fragments: fragments
        ) { x, fragment in
            min(fragment.contentRange.location + Int(x / 10), NSMaxRange(fragment.contentRange))
        }
        let harness = MultiCursorHarness("abcd\nef")
        harness.controller.setRectangularRanges(ranges, primaryIndex: ranges.count - 1)
        XCTAssertEqual(harness.controller.multiCursorRanges.count, 2)
        XCTAssertEqual(harness.controller.multiCursorRanges[1].length, 0)
    }

    func testOptionDownDragStaysRectangularAfterOptionIsReleased() throws {
        let harness = MultiCursorHarness("alpha\nbeta\ngamma")
        let start = try windowPoint(in: harness.textView, line: 0, atEnd: false)
        let end = try windowPoint(in: harness.textView, line: 2, atEnd: true)
        harness.textView.mouseDown(with: try mouseEvent(.leftMouseDown, at: start, flags: .option, window: harness.window))
        harness.textView.mouseDragged(with: try mouseEvent(.leftMouseDragged, at: end, flags: [], window: harness.window))
        XCTAssertGreaterThanOrEqual(harness.controller.multiCursorRanges.count, 2)
        harness.textView.mouseUp(with: try mouseEvent(.leftMouseUp, at: end, flags: [], window: harness.window))
        XCTAssertGreaterThanOrEqual(harness.controller.multiCursorRanges.count, 2)
    }

    func testCommandClickDoesNotStartARectangle() throws {
        let harness = MultiCursorHarness("hello")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 0))
        let point = try windowPoint(in: harness.textView, line: 0, atEnd: true)
        harness.textView.mouseDown(with: try mouseEvent(
            .leftMouseDown,
            at: point,
            flags: [.command, .option],
            window: harness.window
        ))
        harness.textView.mouseDragged(with: try mouseEvent(
            .leftMouseDragged,
            at: NSPoint(x: point.x, y: point.y + 40),
            flags: [.command, .option],
            window: harness.window
        ))
        harness.textView.mouseUp(with: try mouseEvent(
            .leftMouseUp,
            at: point,
            flags: [.command, .option],
            window: harness.window
        ))
        XCTAssertEqual(harness.controller.multiCursorRanges.map(\.location), [0, 5])
    }

    func testOptionClickWithoutMovementPlacesOneCaret() throws {
        let harness = MultiCursorHarness("hello")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 4))
        let point = try windowPoint(in: harness.textView, line: 0, atEnd: true)
        harness.textView.mouseDown(with: try mouseEvent(.leftMouseDown, at: point, flags: .option, window: harness.window))
        harness.textView.mouseUp(with: try mouseEvent(.leftMouseUp, at: point, flags: [], window: harness.window))
        XCTAssertTrue(harness.controller.multiCursorRanges.isEmpty)
        XCTAssertEqual(harness.textView.selectedRange(), NSRange(location: 5, length: 0))
    }

    private func windowPoint(in textView: MarkdownTextView, line: Int, atEnd: Bool) throws -> NSPoint {
        let layout = try XCTUnwrap(textView.layoutManager)
        let container = try XCTUnwrap(textView.textContainer)
        layout.ensureLayout(for: container)
        var rects: [NSRect] = []
        layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) { _, used, _, _, _ in
            rects.append(used)
        }
        let used = try XCTUnwrap(rects.dropFirst(line).first)
        var point = NSPoint(
            x: (atEnd ? used.maxX + 30 : used.minX + 1) + textView.textContainerOrigin.x,
            y: used.midY + textView.textContainerOrigin.y
        )
        point = textView.convert(point, to: nil)
        return point
    }

    private func mouseEvent(
        _ type: NSEvent.EventType,
        at point: NSPoint,
        flags: NSEvent.ModifierFlags,
        window: NSWindow
    ) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type,
            location: point,
            modifierFlags: flags,
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        ))
    }
}
