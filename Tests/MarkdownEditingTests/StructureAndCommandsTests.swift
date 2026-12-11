import XCTest
@testable import MarkdownEditing

final class StructureAndCommandsTests: XCTestCase {
    func testMagicReference() {
        let ctx = EditingContext(text: "link text", selectedRange: NSRange(location: 0, length: 9))
        let edit = MagicLinks.handle(kind: .reference, in: ctx)
        XCTAssertTrue(edit?.replacement.contains("[link text][1]") == true)
        XCTAssertTrue(edit?.replacement.contains("[1]: ") == true)
    }

    func testMagicReferenceUsesWordAtCaret() {
        let ctx = EditingContext(text: "see Docs here", selectedRange: NSRange(location: 6, length: 0))
        let edit = MagicLinks.handle(kind: .reference, in: ctx)
        XCTAssertTrue(edit?.replacement.contains("[Docs][1]") == true)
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
        XCTAssertEqual(edit?.replacement, "- [ ] item")
    }

    func testTaskToggleOnASelectionMakesEveryLineATask() {
        let text = "- milk\n- eggs\n1. bread"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length))
        let edit = TaskLists.toggleMarker(in: ctx)
        XCTAssertEqual(edit?.replacement, "- [ ] milk\n- [ ] eggs\n* [ ] bread")
    }

    func testTaskToggleClearsEveryLineWhenAllAreTasks() {
        let text = "- [ ] milk\n- [x] eggs\n"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length - 1))
        let edit = TaskLists.toggleMarker(in: ctx)
        XCTAssertEqual(edit?.replacement, "- milk\n- eggs\n")
    }

    func testTaskToggleOnAMixMakesThePlainLinesTasks() {
        let text = "- [x] milk\n- eggs\n\nplain"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length))
        let edit = TaskLists.toggleMarker(in: ctx)
        XCTAssertEqual(edit?.replacement, "- [x] milk\n- [ ] eggs\n\n* [ ] plain")
    }

    func testTaskToggleLeavesAFenceAlone() {
        let text = "```\n- milk\n```"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 4, length: 6))
        XCTAssertNil(TaskLists.toggleMarker(in: ctx))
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

    func testSemanticExpandFromCaretIgnoresStaleLevel() {
        // Previously a stale .paragraph level made the first ⌘⌥↑ jump to the paragraph.
        let text = "hello world\n\nnext"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 1, length: 0))
        let result = SemanticSelection.expand(in: ctx, from: .paragraph)
        XCTAssertEqual(result?.level, .word)
        XCTAssertEqual(result?.range, NSRange(location: 0, length: 5))
    }

    func testSemanticExpandLadder() {
        let text = "One two. Three four."
        var ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: 0))
        let word = SemanticSelection.expand(in: ctx, from: .caret)
        XCTAssertEqual(word?.level, .word)
        XCTAssertEqual(word?.range, NSRange(location: 0, length: 3))

        ctx = EditingContext(text: text, selectedRange: word!.range)
        let sentence = SemanticSelection.expand(in: ctx, from: .word)
        XCTAssertEqual(sentence?.level, .sentence)
        XCTAssertEqual(sentence?.range, NSRange(location: 0, length: 8)) // "One two."

        ctx = EditingContext(text: text, selectedRange: sentence!.range)
        let para = SemanticSelection.expand(in: ctx, from: .sentence)
        XCTAssertEqual(para?.level, .paragraph)
        XCTAssertEqual(para?.range, NSRange(location: 0, length: text.utf16.count))
    }

    func testSemanticExpandSkipsFakeSentence() {
        // No .!? in the paragraph — don't treat the whole paragraph as a "sentence".
        let text = "hello world"
        var ctx = EditingContext(text: text, selectedRange: NSRange(location: 1, length: 0))
        let word = SemanticSelection.expand(in: ctx)!
        XCTAssertEqual(word.level, .word)
        ctx = EditingContext(text: text, selectedRange: word.range)
        let next = SemanticSelection.expand(in: ctx)!
        XCTAssertEqual(next.level, .paragraph)
        XCTAssertEqual(next.range, NSRange(location: 0, length: 11))
    }

    func testSemanticExpandSelectsTheTableCellAfterTheSentence() {
        let text = "| One two. Three four. | other |\n"
        let four = (text as NSString).range(of: "four").location
        var range = NSRange(location: four, length: 0)
        var sentence: NSRange?
        for _ in 0..<5 {
            guard let next = SemanticSelection.expand(
                in: EditingContext(text: text, selectedRange: range)
            ) else { break }
            let snippet = (text as NSString).substring(with: next.range)
            if snippet.contains("Three four."), !snippet.contains("One two") {
                sentence = next.range
                XCTAssertFalse(snippet.contains("other"))
                XCTAssertFalse(snippet.contains("|"))
                break
            }
            range = next.range
        }
        XCTAssertNotNil(sentence)
        let cell = SemanticSelection.expand(
            in: EditingContext(text: text, selectedRange: sentence!)
        )!
        let inside = (text as NSString).substring(with: cell.range)
        XCTAssertTrue(inside.contains("One two."))
        XCTAssertTrue(inside.contains("Three four."))
        XCTAssertFalse(inside.contains("other"))
        XCTAssertFalse(inside.contains("|"))
        let row = SemanticSelection.expand(
            in: EditingContext(text: text, selectedRange: cell.range)
        )!
        XCTAssertTrue((text as NSString).substring(with: row.range).contains("other"))
    }

    func testSemanticExpandSelectsTheWholeListItemBeforeTheList() {
        let text = """
        intro

        - one
        - two continues
          onto the next line
        - three
        """
        let onto = (text as NSString).range(of: "onto").location
        var range = NSRange(location: onto, length: 0)
        var item: NSRange?
        for _ in 0..<6 {
            let next = SemanticSelection.expand(
                in: EditingContext(text: text, selectedRange: range)
            )!
            let snippet = (text as NSString).substring(with: next.range)
            if snippet.contains("two continues"), snippet.contains("onto the next line"),
               !snippet.contains("- one"), !snippet.contains("- three") {
                item = next.range
                break
            }
            range = next.range
        }
        XCTAssertNotNil(item)
        let list = SemanticSelection.expand(
            in: EditingContext(text: text, selectedRange: item!)
        )!
        let all = (text as NSString).substring(with: list.range)
        XCTAssertTrue(all.hasPrefix("- one"))
        XCTAssertTrue(all.contains("- three"))
        XCTAssertFalse(all.contains("intro"))
    }

    func testSemanticExpandInAListItemDoesNotJumpAcrossItems() {
        let text = """
        - Character pairing: type `(` or `[` or `*`
        - Code fences: type a fence opener then Return. More after.
        - **Bold** here
        """
        let opener = (text as NSString).range(of: "opener").location
        var range = NSRange(location: opener, length: 0)
        var sawItem = false
        for _ in 0..<6 {
            let next = SemanticSelection.expand(
                in: EditingContext(text: text, selectedRange: range)
            )!
            let snippet = (text as NSString).substring(with: next.range)
            if snippet.contains("**Bold**") {
                XCTAssertTrue(sawItem)
                XCTAssertTrue(snippet.hasPrefix("- Character pairing"))
                return
            }
            if snippet.hasPrefix("- Code fences"), snippet.contains("More after.") {
                sawItem = true
            }
            range = next.range
        }
        XCTAssertTrue(sawItem)
    }

    func testSemanticExpandDelimiterStaysOnTheLine() {
        let text = """
        - Wiki links: type `[[` then complete a sample title
        - Reference links: type `][` after a label to complete an id
        """
        let marker = (text as NSString).range(of: "][")
        var range = NSRange(location: marker.location, length: 0)
        var sawCode = false
        var sawLine = false
        for _ in 0..<6 {
            guard let next = SemanticSelection.expand(
                in: EditingContext(text: text, selectedRange: range)
            ) else { break }
            let snippet = (text as NSString).substring(with: next.range)
            XCTAssertFalse(
                snippet.contains("then complete") && !snippet.hasPrefix("- Wiki"),
                "delimiter left the line: \(snippet)"
            )
            if snippet == "`][`" { sawCode = true }
            if snippet.hasPrefix("- Reference links"), !snippet.contains("Wiki") {
                sawLine = true
            }
            range = next.range
        }
        XCTAssertTrue(sawCode)
        XCTAssertTrue(sawLine)
    }

    func testSemanticExpandInsideQuotes() {
        let text = "say \"hello world\" now"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 6, length: 0)) // in hello
        let word = SemanticSelection.expand(in: ctx)!
        XCTAssertEqual(word.level, .word)
        XCTAssertEqual((text as NSString).substring(with: word.range), "hello")
        let quoted = SemanticSelection.expand(
            in: EditingContext(text: text, selectedRange: word.range)
        )!
        XCTAssertEqual(quoted.level, .delimiter)
        XCTAssertEqual((text as NSString).substring(with: quoted.range), "\"hello world\"")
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

    func testCriticAcceptRejectsEveryMarkInTheSelection() {
        let text = "keep {++yes++} and {--no--} end"
        let selection = (text as NSString).range(of: "{++yes++} and {--no--}")
        let ctx = EditingContext(text: text, selectedRange: selection)
        let edit = CriticMarkup.accept(in: ctx)
        XCTAssertEqual(applied(edit, to: text), "keep yes and  end")

        let one = (text as NSString).range(of: "yes")
        let onlyAddition = CriticMarkup.accept(
            in: EditingContext(text: text, selectedRange: one)
        )
        XCTAssertEqual(applied(onlyAddition, to: text), "keep yes and {--no--} end")
    }

    func testCriticAcceptAllAndRejectAll() {
        let text = "keep {++yes++} and {--no--} end"
        let accepted = CriticMarkup.acceptAll(
            in: EditingContext(text: text, selectedRange: NSRange(location: 0, length: 0))
        )
        XCTAssertEqual(applied(accepted, to: text), "keep yes and  end")

        let rejected = CriticMarkup.rejectAll(
            in: EditingContext(text: text, selectedRange: NSRange(location: 0, length: 0))
        )
        XCTAssertEqual(applied(rejected, to: text), "keep  and no end")
    }

    private func applied(_ edit: TextEdit?, to text: String) -> String {
        guard let edit else { return text }
        return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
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

    func testCleanupTablesKeepsAlignmentColons() {
        let text = "|:---|:---:|---:|"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 0, length: 0))
        let edit = CleanupCommands.cleanupTables(in: ctx)
        XCTAssertEqual(edit?.replacement, "| :--- | :---: | ---: |")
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

    func testEmojiDoesNotStopMagicLinkOrSelection() {
        let text = "🌴"
        let end = (text as NSString).length
        let atStart = EditingContext(text: text, selectedRange: NSRange(location: 0, length: 0))
        let atEnd = EditingContext(text: text, selectedRange: NSRange(location: end, length: 0))
        XCTAssertNotNil(SemanticSelection.expand(in: atStart))
        _ = SemanticSelection.range(
            for: .delimiter,
            at: 1,
            current: NSRange(location: 1, length: 0),
            in: "\"🌴\""
        )
        XCTAssertNotNil(MagicLinks.handle(kind: .reference, in: atStart))
        XCTAssertNil(MagicLinks.tabMagicLink(in: atEnd, backtab: false))
        let bold = EmphasisBehavior.toggleBold(in: atStart)
        XCTAssertFalse(bold.replacement.isEmpty)
    }

    func testTabMagicLink() {
        let text = "[label]"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 7, length: 0))
        let edit = MagicLinks.tabMagicLink(in: ctx, backtab: false)
        XCTAssertEqual(edit?.replacement, "[]")
        let back = MagicLinks.tabMagicLink(in: ctx, backtab: true)
        XCTAssertEqual(back?.replacement, "(http://)")
    }

    func testMagicReferenceAtStarterCaret55() {
        let text = #"""
        # MarkdownEditing Demo

        All editing features are enabled. Try:

        - Character pairing: type `(` or `[` or `*`
        - Lists: type `- item` then Return
        - Code fences: type a fence opener then Return
        - **Bold** with ⌘B, _italic_ with ⌘I
        - Links with ⌘K; put the caret in a word and press F6 (or ⌃⌘R) for a reference link —
          the caret jumps to a new `[n]: ` definition at the bottom so you can paste the URL.
          F7 / ⌃⌘F inserts a footnote. Also under the Markdown menu.
        - Tasks: ⌥⌘T, or click the boxes below to toggle
        - Wiki links: type `[[` then complete a sample title
        - Reference links: type `][` after a label to complete an id from the definitions below
        - CriticMarkup wrap and cleanup via the text view actions

        - [ ] Click this checkbox
        - [x] Already checked

        Try completing here: [docs][

        ```swift
        print("fence pairing")
        ```

        > Blockquotes continue on Return

        1. Ordered lists renumber
        2. After edits

        Paste a URL over selected text to make a Markdown link.

        [docs]: https://example.com/docs
        [api]: https://example.com/api
        """#
        XCTAssertEqual((text as NSString).length, 1021)
        XCTAssertFalse(LineHelpers.locationIsInsideFence(in: text, location: 55))
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 55, length: 0))
        let edit = MagicLinks.handle(kind: .reference, in: ctx)
        XCTAssertNotNil(edit, "magic reference should apply at caret 55")
        XCTAssertTrue(edit?.replacement.contains("[enabled][1]") == true)
    }

    func testFenceDetectionDoesNotPoisonEarlierCarets() {
        let text = """
        before

        ```
        inside
        ```

        after
        """
        let inside = (text as NSString).range(of: "inside").location
        let before = (text as NSString).range(of: "before").location
        let after = (text as NSString).range(of: "after").location
        XCTAssertFalse(LineHelpers.locationIsInsideFence(in: text, location: before))
        XCTAssertTrue(LineHelpers.locationIsInsideFence(in: text, location: inside))
        XCTAssertFalse(LineHelpers.locationIsInsideFence(in: text, location: after))
    }

    func testJumpToDefinitionLandsOnDefinitionLine() {
        let text = "See [x][1] here.\n\n[1]: https://example.com\n"
        let use = (text as NSString).range(of: "][1]").location + 1
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: use, length: 0))
        let edit = MagicLinks.handle(kind: .reference, in: ctx)
        XCTAssertNotNil(edit)
        let dest = edit!.selectedRange.location
        let destLine = LineHelpers.line(in: text, containing: dest).content
        XCTAssertTrue(destLine.hasPrefix("[1]:"), "jumped to \(destLine.debugDescription)")
        XCTAssertEqual(dest, (text as NSString).range(of: "[1]:").location)
    }
}
