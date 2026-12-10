import AppKit
import XCTest
@testable import MarkdownEditing

/// Records dirty rects so a wide caret must clear both the old span and the new one.
private final class CaretDisplaySpy: MarkdownTextView {
    var displayRects: [NSRect] = []

    override func setNeedsDisplay(_ invalidRect: NSRect) {
        displayRects.append(invalidRect)
        super.setNeedsDisplay(invalidRect)
    }
}

@MainActor
final class CaretLayoutTests: XCTestCase {
    func testCaretBeforeNewlineHasNoNextInsertion() {
        let harness = MultiCursorHarness("ab\ncd")
        harness.textView.layoutSubtreeIfNeeded()
        let layout = harness.textView.caretLayout(at: 2)
        XCTAssertNotNil(layout)
        XCTAssertNil(layout?.nextInsertionX)
        XCTAssertGreaterThan(layout?.spaceWidth ?? 0, 0)
    }

    func testCaretAtEndOfDocumentHasNoNextInsertion() {
        let harness = MultiCursorHarness("ab")
        harness.textView.layoutSubtreeIfNeeded()
        let end = (harness.textView.string as NSString).length
        XCTAssertNil(harness.textView.caretLayout(at: end)?.nextInsertionX)
    }

    func testThinCaretInvalidationCoversTheCharacter() {
        let spy = CaretDisplaySpy(frame: NSRect(x: 0, y: 0, width: 480, height: 320))
        let harness = MultiCursorHarness("Waffle", textView: spy)
        harness.textView.font = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        harness.controller.configuration.setCaretStyle(CaretStyle(shape: .block, motion: .steady))
        harness.textView.setSelectedRange(NSRange(location: 0, length: 0))
        harness.textView.layoutSubtreeIfNeeded()
        harness.textView.draw(harness.textView.bounds)
        let layout = harness.textView.caretLayout(at: 0)
        let span = (layout?.nextInsertionX ?? 0) - (layout?.insertionX ?? 0)
        XCTAssertGreaterThan(span, 2)
        let origin = harness.textView.textContainerOrigin
        let thin = NSRect(
            x: (layout?.insertionX ?? 0) + origin.x,
            y: (layout?.fragment.minY ?? 0) + origin.y,
            width: 1,
            height: layout?.fragment.height ?? 0
        )
        let expanded = harness.textView.expandedCaretDirtyRect(thin)
        XCTAssertGreaterThanOrEqual(expanded.width, span)
        spy.displayRects.removeAll()
        harness.textView.draw(thin)
        XCTAssertTrue(spy.displayRects.contains { $0.width >= span })
    }

    func testSystemCaretInvalidationStaysNarrow() {
        let harness = MultiCursorHarness("Waffle")
        harness.textView.font = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        harness.textView.layoutSubtreeIfNeeded()
        harness.textView.draw(harness.textView.bounds)
        let thin = NSRect(x: 5, y: 0, width: 1, height: 17)
        XCTAssertEqual(harness.textView.expandedCaretDirtyRect(thin), thin)
    }

    func testCaretInsideAWordPointsAtTheNextInsertion() {
        let harness = MultiCursorHarness("ab")
        harness.textView.layoutSubtreeIfNeeded()
        let layout = harness.textView.caretLayout(at: 0)
        XCTAssertNotNil(layout?.nextInsertionX)
        XCTAssertGreaterThan(layout?.nextInsertionX ?? 0, layout?.insertionX ?? 0)
    }

    func testCaretBeforeAnEmojiSpansTheWholeCharacter() {
        let text = "a👍b"
        let harness = MultiCursorHarness(text)
        harness.textView.layoutSubtreeIfNeeded()
        let caret = (text as NSString).range(of: "👍").location
        let layout = harness.textView.caretLayout(at: caret)
        let insertionX = layout?.insertionX ?? 0
        let next = layout?.nextInsertionX ?? insertionX
        XCTAssertGreaterThan(next - insertionX, 1)
    }

    func testMovingABlockCaretInvalidatesBothSpans() {
        let spy = CaretDisplaySpy(frame: NSRect(x: 0, y: 0, width: 480, height: 320))
        let harness = MultiCursorHarness("abcd", textView: spy)
        harness.controller.configuration.setCaretStyle(CaretStyle(shape: .block, motion: .steady))
        harness.textView.layoutSubtreeIfNeeded()
        spy.displayRects.removeAll()
        harness.textView.setSelectedRange(NSRange(location: 0, length: 0))
        spy.displayRects.removeAll()
        harness.textView.setSelectedRange(NSRange(location: 2, length: 0))
        let wide = spy.displayRects.filter { $0.width > 2 }
        XCTAssertGreaterThanOrEqual(wide.count, 2)
    }

    func testBlinkTimerFollowsABoundStyleOnDraw() {
        let harness = MultiCursorHarness("ab")
        harness.textView.layoutSubtreeIfNeeded()
        harness.textView.setSelectedRange(NSRange(location: 0, length: 0))
        harness.controller.configuration.bindCaretStyle {
            CaretStyle(shape: .block, motion: .blink)
        }
        harness.textView.draw(harness.textView.bounds)
        XCTAssertTrue(harness.textView.isCaretBlinkRunning)
        XCTAssertTrue(harness.textView.isCustomCaretBlinkOn)
        harness.textView.toggleCustomCaretBlink()
        XCTAssertFalse(harness.textView.isCustomCaretBlinkOn)
        harness.controller.configuration.bindCaretStyle {
            CaretStyle(shape: .block, motion: .steady)
        }
        harness.textView.draw(harness.textView.bounds)
        XCTAssertFalse(harness.textView.isCaretBlinkRunning)
        XCTAssertTrue(harness.textView.isCustomCaretBlinkOn)
    }

    func testPulseTimerFollowsABoundStyleOnDraw() {
        let harness = MultiCursorHarness("ab")
        harness.textView.layoutSubtreeIfNeeded()
        harness.controller.configuration.bindCaretStyle {
            CaretStyle(shape: .block, motion: .pulse)
        }
        harness.textView.draw(harness.textView.bounds)
        XCTAssertTrue(harness.textView.isCaretPulseRunning)
        harness.controller.configuration.bindCaretStyle {
            CaretStyle()
        }
        harness.textView.draw(harness.textView.bounds)
        XCTAssertFalse(harness.textView.isCaretPulseRunning)
    }

    func testSetCaretStyleRedrawsThroughTheController() async {
        let harness = MultiCursorHarness("ab")
        var redraws = 0
        harness.textView.caretRedrawHandler = { redraws += 1 }
        harness.controller.configuration.setCaretStyle(CaretStyle(shape: .block, motion: .steady))
        XCTAssertEqual(harness.controller.configuration.resolvedCaretStyle().shape, .block)
        for _ in 0..<8 {
            if redraws > 0 { break }
            await Task.yield()
        }
        XCTAssertGreaterThan(redraws, 0)
    }

    func testReplacingConfigurationRedrawsTheCaret() {
        let harness = MultiCursorHarness("ab")
        var redraws = 0
        harness.textView.caretRedrawHandler = { redraws += 1 }
        harness.textView.markdownConfiguration = MarkdownEditingConfiguration()
        XCTAssertGreaterThan(redraws, 0)
    }
}
