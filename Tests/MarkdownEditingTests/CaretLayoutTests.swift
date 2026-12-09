import AppKit
import XCTest
@testable import MarkdownEditing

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

    func testCaretInsideAWordPointsAtTheNextInsertion() {
        let harness = MultiCursorHarness("ab")
        harness.textView.layoutSubtreeIfNeeded()
        let layout = harness.textView.caretLayout(at: 0)
        XCTAssertNotNil(layout?.nextInsertionX)
        XCTAssertGreaterThan(layout?.nextInsertionX ?? 0, layout?.insertionX ?? 0)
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
