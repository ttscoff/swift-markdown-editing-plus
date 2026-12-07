import XCTest
@testable import MarkdownEditing

final class StructureAndCommandsTests: XCTestCase {
    func testMagicReference() {
        let ctx = EditingContext(text: "link text", selectedRange: NSRange(location: 0, length: 9))
        let edit = MagicLinks.handle(kind: .reference, in: ctx)
        XCTAssertTrue(edit?.replacement.contains("[link text][1]") == true)
        XCTAssertTrue(edit?.replacement.contains("[1]: ") == true)
    }

    func testMagicFootnote() {
        let ctx = EditingContext(text: "note", selectedRange: NSRange(location: 0, length: 4))
        let edit = MagicLinks.handle(kind: .footnote, in: ctx)
        XCTAssertTrue(edit?.replacement.contains("[^1]") == true)
        XCTAssertTrue(edit?.replacement.contains("[^1]: note") == true)
    }

    func testTaskToggle() {
        let ctx = EditingContext(text: "- item", selectedRange: NSRange(location: 2, length: 0))
        let edit = TaskLists.toggleMarker(in: ctx)
        XCTAssertTrue(edit?.replacement.contains("[ ]") == true)
    }

    func testCheckboxClick() {
        let text = "- [ ] task"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: 0))
        // Click on the space inside [ ]
        let edit = TaskLists.toggleCheckbox(at: 3, in: ctx)
        XCTAssertTrue(edit?.replacement.contains("[x]") == true)
        // Click on the bullet should not toggle
        XCTAssertNil(TaskLists.toggleCheckbox(at: 0, in: ctx))
        // Click in the task text should not toggle
        XCTAssertNil(TaskLists.toggleCheckbox(at: 7, in: ctx))
    }

    func testMoveBlockDown() {
        let text = "a\nb\n"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: 0))
        let edit = MoveBlock.move(in: ctx, down: true)
        XCTAssertEqual(edit?.replacement, "b\na\n")
    }

    func testSemanticExpand() {
        let text = "hello world"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 1, length: 0))
        let result = SemanticSelection.expand(in: ctx, from: .caret)
        XCTAssertEqual(result?.level, .word)
        XCTAssertEqual(result?.range, NSRange(location: 0, length: 5))
    }

    func testCriticAddition() {
        let ctx = EditingContext(text: "x", selectedRange: NSRange(location: 0, length: 1))
        let edit = CriticMarkup.wrap(.addition, in: ctx)
        XCTAssertEqual(edit.replacement, "{++x++}")
    }

    func testCriticAcceptDeletion() {
        let text = "keep {--gone--} end"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 7, length: 0))
        let edit = CriticMarkup.accept(in: ctx)
        XCTAssertEqual(edit?.replacement, "")
    }

    func testCleanupSmartTypography() {
        let text = "\u{201C}hello\u{201D}"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: 0))
        let edit = CleanupCommands.cleanupSmartTypography(in: ctx)
        XCTAssertEqual(edit?.replacement, "\"hello\"")
    }

    func testCleanupTables() {
        let text = "| a | bb |\n| - | - |\n| ccc | d |"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: 0))
        let edit = CleanupCommands.cleanupTables(in: ctx)
        XCTAssertNotNil(edit)
        XCTAssertTrue(edit!.replacement.contains("| a   |"))
    }

    func testConfigurationBinding() {
        let suiteName = "MarkdownEditingTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let config = MarkdownEditingConfiguration(defaults: defaults)
        config.bind(.characterPairing, key: "UseAutoPairing", default: true)
        XCTAssertTrue(config.isEnabled(.characterPairing))
        defaults.set(false, forKey: "UseAutoPairing")
        XCTAssertFalse(config.isEnabled(.characterPairing))
        config.set(.listContinuation, enabled: false)
        XCTAssertFalse(config.isEnabled(.listContinuation))
        config.bind(.blockquoteContinuation) { false }
        XCTAssertFalse(config.isEnabled(.blockquoteContinuation))
    }

    func testUnorderedBulletBinding() {
        let suiteName = "MarkdownEditingTests.bullet.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let config = MarkdownEditingConfiguration(defaults: defaults)
        XCTAssertEqual(config.resolvedStyle().unorderedBullet, .asterisk)
        config.bindUnorderedBullet(key: "MarkdownListMarker", default: .dash)
        XCTAssertEqual(config.resolvedStyle().unorderedBullet, .dash)
        defaults.set("-", forKey: "MarkdownListMarker")
        XCTAssertEqual(config.resolvedStyle().unorderedBullet, .dash)
        defaults.set("+", forKey: "MarkdownListMarker")
        XCTAssertEqual(config.resolvedStyle().unorderedBullet, .plus)
        config.setUnorderedBullet(.asterisk)
        XCTAssertEqual(config.resolvedStyle().unorderedBullet, .asterisk)
        config.bindUnorderedBullet { .plus }
        XCTAssertEqual(config.resolvedStyle().unorderedBullet, .plus)
    }

    func testListCycleUsesConfiguredBullet() {
        let style = MarkdownEditingStyle(unorderedBullet: .dash)
        let ctx = EditingContext(
            text: "paragraph",
            selectedRange: NSRange(location: 0, length: 0),
            style: style
        )
        let edit = ListMarkerCycle.cycle(in: ctx)
        XCTAssertEqual(edit?.replacement.trimmingCharacters(in: .newlines), "- paragraph")
    }

    func testTabMagicLink() {
        let text = "[label]"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 7, length: 0))
        let edit = MagicLinks.tabMagicLink(in: ctx, backtab: false)
        XCTAssertEqual(edit?.replacement, "[]")
        let back = MagicLinks.tabMagicLink(in: ctx, backtab: true)
        XCTAssertEqual(back?.replacement, "(http://)")
    }
}
