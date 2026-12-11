import AppKit
import XCTest
@testable import MarkdownEditing

final class MarkTaskDoneTests: XCTestCase {
    func testCaretOnAnOpenTaskMarksItDone() {
        let text = "- [ ] buy milk"
        let edit = TaskLists.markDone(in: context(text, location: 8, length: 0))
        XCTAssertEqual(edit?.replacement, "- [x] buy milk")
        XCTAssertEqual(edit?.selectedRange, NSRange(location: 8, length: 0))
    }

    func testCaretOnAFinishedTaskClearsIt() {
        let text = "- [x] buy milk"
        let edit = TaskLists.markDone(in: context(text, location: 8, length: 0))
        XCTAssertEqual(edit?.replacement, "- [ ] buy milk")
    }

    func testAllOpenTasksInTheSelectionAreChecked() {
        let text = "- [ ] one\n- [ ] two\n"
        let edit = TaskLists.markDone(in: context(text, location: 0, length: (text as NSString).length))
        XCTAssertEqual(edit?.replacement, "- [x] one\n- [x] two\n")
    }

    func testAllFinishedTasksInTheSelectionAreCleared() {
        let text = "- [x] one\n- [x] two\n"
        let edit = TaskLists.markDone(in: context(text, location: 0, length: (text as NSString).length))
        XCTAssertEqual(edit?.replacement, "- [ ] one\n- [ ] two\n")
    }

    func testAMixedSelectionChecksEveryTask() {
        let text = "- [x] one\n- [ ] two\n- [X] three\n"
        let edit = TaskLists.markDone(in: context(text, location: 0, length: (text as NSString).length))
        XCTAssertEqual(edit?.replacement, "- [x] one\n- [x] two\n- [X] three\n")
    }

    func testASecondPressOnAMixedSelectionClearsEveryTask() {
        let text = "- [x] one\n- [ ] two\n"
        let first = TaskLists.markDone(in: context(text, location: 0, length: (text as NSString).length))
        let checked = first?.replacement ?? ""
        let second = TaskLists.markDone(in: context(checked, location: 0, length: (checked as NSString).length))
        XCTAssertEqual(second?.replacement, "- [ ] one\n- [ ] two\n")
    }

    func testPlainLinesInTheSelectionStayPut() {
        let text = "- [ ] one\nplain\n- [ ] two\n"
        let edit = TaskLists.markDone(in: context(text, location: 0, length: (text as NSString).length))
        XCTAssertEqual(edit?.replacement, "- [x] one\nplain\n- [x] two\n")
    }

    func testAPlainLineDoesNothing() {
        XCTAssertNil(TaskLists.markDone(in: context("just text", location: 2, length: 0)))
    }

    func testATaskInsideAFenceIsLeftAlone() {
        let text = "```\n- [ ] inside\n```\n"
        let inside = (text as NSString).range(of: "inside").location
        XCTAssertNil(TaskLists.markDone(in: context(text, location: inside, length: 0)))
    }

    private func context(_ text: String, location: Int, length: Int) -> EditingContext {
        EditingContext(text: text, selectedRange: NSRange(location: location, length: length))
    }
}

@MainActor
final class MarkTaskDoneKeyTests: XCTestCase {
    func testCommandDMarksTheTaskAndConsumesTheKey() {
        let harness = ShortcutHarness("- [ ] buy milk")
        harness.textView.setSelectedRange(NSRange(location: 8, length: 0))
        XCTAssertTrue(harness.textView.markdownController.handleKeyDown(key("d", flags: .command)))
        XCTAssertEqual(harness.textView.string, "- [x] buy milk")
    }

    func testTurningMarkTaskDoneOffLeavesTheKeyAlone() {
        let harness = ShortcutHarness("- [ ] buy milk")
        harness.textView.setSelectedRange(NSRange(location: 8, length: 0))
        harness.textView.markdownConfiguration.set(.markTaskDone, enabled: false)
        XCTAssertFalse(harness.textView.markdownController.handleKeyDown(key("d", flags: .command)))
        XCTAssertEqual(harness.textView.string, "- [ ] buy milk")
    }

    private func key(_ characters: String, flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: flags,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: 0
        )!
    }
}
