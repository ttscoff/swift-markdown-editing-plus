import AppKit
import XCTest
@testable import MarkdownEditing

final class ReferenceLinkCompletionTests: XCTestCase {
    func testUsageContextAfterOpenBracket() {
        let text = "See [docs]["
        let ctx = ReferenceLinkCompletion.context(in: text, at: (text as NSString).length)
        XCTAssertEqual(ctx.kind, .usage)
        XCTAssertEqual(ctx.range.length, 0)
        XCTAssertEqual(ctx.range.location, (text as NSString).length)
    }

    func testUsageContextWithPartialId() {
        let text = "See [docs][do"
        let ctx = ReferenceLinkCompletion.context(in: text, at: (text as NSString).length)
        XCTAssertEqual(ctx.kind, .usage)
        XCTAssertEqual((text as NSString).substring(with: ctx.range), "do")
    }

    func testDefinitionContext() {
        let text = "[re"
        let ctx = ReferenceLinkCompletion.context(in: text, at: (text as NSString).length)
        XCTAssertEqual(ctx.kind, .definition)
        XCTAssertEqual((text as NSString).substring(with: ctx.range), "re")
    }

    func testWikiTitleWithEmojiDoesNotCrash() {
        let text = "[[Urlaub 🌴"
        let ctx = ReferenceLinkCompletion.context(in: text, at: (text as NSString).length)
        XCTAssertEqual(ctx.kind, .wiki)
        XCTAssertEqual((text as NSString).substring(with: ctx.range), "Urlaub 🌴")
    }

    func testWikiInsertionBeforeEmojiDoesNotCrash() {
        let text = "[[x🌴"
        let inserted = ReferenceLinkCompletion.wikiInsertion(
            for: "Title",
            in: text,
            after: NSRange(location: 2, length: 1)
        )
        XCTAssertEqual(inserted, "Title]]")
    }

    func testWikiTakesPriorityOverDefinition() {
        let text = "[[Getting"
        let ctx = ReferenceLinkCompletion.context(in: text, at: (text as NSString).length)
        XCTAssertEqual(ctx.kind, .wiki)
        XCTAssertEqual((text as NSString).substring(with: ctx.range), "Getting")
    }

    func testUsageCandidatesFromDefinitions() {
        let text = """
        See [a][

        [docs]: https://example.com
        [other]: https://example.org
        """
        let open = text.range(of: "][")!
        let loc = text.distance(from: text.startIndex, to: open.upperBound)
        // UTF-16 location
        let utf16 = (text as NSString).range(of: "][").location + 2
        let candidates = ReferenceLinkCompletion.candidates(
            in: text,
            kind: .usage,
            query: "do"
        )
        XCTAssertEqual(candidates, ["docs"])
        _ = loc
        _ = utf16
    }

    func testDefinitionCandidatesIncludeShortcutReferences() {
        let text = """
        This is just [inline text] without a second square bracket.

        [in
        """
        XCTAssertEqual(
            ReferenceLinkCompletion.candidates(in: text, kind: .definition, query: "in"),
            ["inline text"]
        )
    }

    func testDefinedShortcutReferenceIsNotOfferedAgain() {
        let text = """
        See [inline text] here.

        [inline text]: https://example.com
        [in
        """
        XCTAssertEqual(
            ReferenceLinkCompletion.candidates(in: text, kind: .definition, query: "in"),
            []
        )
    }

    func testTypingAShortcutReferenceDoesNotOpenCompletion() {
        let text = "See [inl"
        let caret = (text as NSString).length
        XCTAssertEqual(ReferenceLinkCompletion.context(in: text, at: caret).kind, .none)
    }

    func testDefinitionBeingTypedIsNotItsOwnCandidate() {
        let text = "[f]"
        let caret = (text as NSString).range(of: "]").location
        XCTAssertEqual(
            ReferenceLinkCompletion.candidates(
                in: text,
                kind: .definition,
                query: "f",
                caret: caret
            ),
            []
        )
    }

    func testDefinitionStillOffersAShortcutFromAnotherLine() {
        let text = "See [foo] in the paragraph.\n\n[f]"
        let caret = (text as NSString).range(of: "\n\n[f]").location + 4
        XCTAssertEqual(
            ReferenceLinkCompletion.candidates(
                in: text,
                kind: .definition,
                query: "f",
                caret: caret
            ),
            ["foo"]
        )
    }

    func testTaskCheckboxIsNotAShortcutReference() {
        let text = "- [x] done\n\n["
        XCTAssertEqual(
            ReferenceLinkCompletion.candidates(in: text, kind: .definition, query: ""),
            []
        )
    }

    func testDefinitionCandidatesAreMissingUsages() {
        let text = """
        See [docs][docs] and [missing][missing]

        [docs]: https://example.com
        [mi
        """
        let candidates = ReferenceLinkCompletion.candidates(
            in: text,
            kind: .definition,
            query: "mi"
        )
        XCTAssertEqual(candidates, ["missing"])
    }

    func testJustOpenedUsage() {
        let text = "x]["
        XCTAssertTrue(ReferenceLinkCompletion.justOpened(in: text, at: (text as NSString).length))
    }

    func testNoContextInFence() {
        let text = """
        ```
        [id
        ```
        """
        // caret after [id inside fence
        let loc = (text as NSString).range(of: "[id").location + 3
        let ctx = ReferenceLinkCompletion.context(in: text, at: loc)
        XCTAssertEqual(ctx.kind, .none)
    }

    func testInsertionAddsClosingBracket() {
        XCTAssertEqual(ReferenceLinkCompletion.insertion(for: "docs", hasClosingBracket: false), "docs]")
        XCTAssertEqual(ReferenceLinkCompletion.insertion(for: "docs", hasClosingBracket: true), "docs")
    }

    func testLineStartFootnoteOffersUndefinedIds() {
        let text = "This is my text[^fn1]\n\n[^"
        let caret = (text as NSString).length
        let ctx = ReferenceLinkCompletion.context(in: text, at: caret)
        XCTAssertEqual(ctx.kind, .footnoteDefinition)
        XCTAssertEqual((text as NSString).substring(with: ctx.range), "")
        XCTAssertEqual(
            ReferenceLinkCompletion.candidates(in: text, kind: .footnoteDefinition, query: ""),
            ["fn1"]
        )
    }

    func testInlineFootnoteOffersDefinedIds() {
        let text = "Again [^f\n\n[^fn1]: a note\n[^fn2]: another\n"
        let caret = (text as NSString).range(of: "[^f").location + 3
        let ctx = ReferenceLinkCompletion.context(in: text, at: caret)
        XCTAssertEqual(ctx.kind, .footnoteUsage)
        XCTAssertEqual((text as NSString).substring(with: ctx.range), "f")
        XCTAssertEqual(
            ReferenceLinkCompletion.candidates(in: text, kind: .footnoteUsage, query: "f"),
            ["fn1", "fn2"]
        )
    }

    func testFootnoteDefinitionSkipsIdsThatAlreadyHaveDefinitions() {
        let text = "Used [^fn1] and [^fn2].\n\n[^fn1]: done\n[^"
        let candidates = ReferenceLinkCompletion.candidates(
            in: text,
            kind: .footnoteDefinition,
            query: ""
        )
        XCTAssertEqual(candidates, ["fn2"])
    }

    func testFootnoteBeingTypedIsNotAnUndefinedCandidate() {
        let text = "[^testing1]: This is a quick footnote\n\n[^t]"
        let caret = (text as NSString).range(of: "[^t]").location + 3
        XCTAssertEqual(
            ReferenceLinkCompletion.candidates(
                in: text,
                kind: .footnoteDefinition,
                query: "t",
                caret: caret
            ),
            []
        )
        XCTAssertEqual(
            ReferenceLinkCompletion.candidates(
                in: "See [^fn1] and [^other]\n\n[^t]",
                kind: .footnoteDefinition,
                query: "",
                caret: ("See [^fn1] and [^other]\n\n[^t]" as NSString).range(of: "[^t]").location + 3
            ),
            ["fn1", "other"]
        )
    }

    func testFootnoteMarkerIsNotALinkDefinition() {
        let text = "[^fn"
        let ctx = ReferenceLinkCompletion.context(in: text, at: (text as NSString).length)
        XCTAssertEqual(ctx.kind, .footnoteDefinition)
        XCTAssertEqual((text as NSString).substring(with: ctx.range), "fn")
    }

    func testFootnoteInsertion() {
        XCTAssertEqual(
            ReferenceLinkCompletion.footnoteInsertion(for: "fn1", hasClosingBracket: false, isDefinition: false),
            "fn1]"
        )
        XCTAssertEqual(
            ReferenceLinkCompletion.footnoteInsertion(for: "fn1", hasClosingBracket: true, isDefinition: false),
            "fn1"
        )
        XCTAssertEqual(
            ReferenceLinkCompletion.footnoteInsertion(for: "fn1", hasClosingBracket: false, isDefinition: true),
            "fn1]: "
        )
        XCTAssertEqual(
            ReferenceLinkCompletion.footnoteInsertion(for: "fn1", hasClosingBracket: true, isDefinition: true),
            "fn1"
        )
    }

    func testFootnoteDefinitionTrailerAfterExistingBracket() {
        let text = "This is my text[^fn1]\n\n[^fn1]"
        let caret = (text as NSString).length - 1
        let edit = ReferenceLinkCompletion.definitionTrailer(in: text, at: caret)
        let result = (text as NSString).replacingCharacters(in: edit!.range, with: edit!.replacement)
        XCTAssertEqual(result, "This is my text[^fn1]\n\n[^fn1]: ")
        XCTAssertEqual(edit?.selectedRange.location, (result as NSString).length)
    }

    func testFootnoteDefinitionTrailerWhenTheCloserIsMissing() {
        let text = "This is my text[^fn1]\n\n[^fn1"
        let caret = (text as NSString).length
        let edit = ReferenceLinkCompletion.definitionTrailer(in: text, at: caret)
        let result = (text as NSString).replacingCharacters(in: edit!.range, with: edit!.replacement)
        XCTAssertEqual(result, "This is my text[^fn1]\n\n[^fn1]: ")
        XCTAssertEqual(edit?.selectedRange.location, (result as NSString).length)
    }

    func testNoFootnoteCompletionInsideAFence() {
        let text = "```\n[^fn\n```\n"
        let caret = (text as NSString).range(of: "[^fn").location + 4
        XCTAssertEqual(ReferenceLinkCompletion.context(in: text, at: caret).kind, .none)
    }
}

@MainActor
final class LinkCompletionDeletionTests: XCTestCase {
    func testBackspaceDoesNotRestoreTheOnlyReferenceMatch() {
        let text = "See [label][docs\n\n[docs]: https://example.com\n"
        let harness = ShortcutHarness(text)
        let caret = (text as NSString).range(of: "][docs").location + 6
        harness.textView.setSelectedRange(NSRange(location: caret, length: 0))

        harness.textView.deleteBackward(nil)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))

        XCTAssertEqual(
            harness.textView.string,
            "See [label][doc\n\n[docs]: https://example.com\n"
        )
    }

    func testBackspaceClearsASoleMatchInsertedInsidePairedBrackets() {
        let text = "See [missing][missing]\n\n"
        let harness = ShortcutHarness(text)
        let view = harness.textView
        view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        view.insertText("[", replacementRange: view.selectedRange())
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))

        XCTAssertEqual(view.string, "See [missing][missing]\n\n[missing]")
        XCTAssertGreaterThan(view.selectedRange().length, 0)

        view.deleteBackward(nil)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))

        XCTAssertEqual(view.string, "See [missing][missing]\n\n[]")
        XCTAssertEqual(view.selectedRange().length, 0)
    }

    func testTypingCaretKeepsTheFootnoteOpenUntilASuggestionIsChosen() {
        let text = "This is my text[^fn1]\n\n["
        let harness = ShortcutHarness(text)
        let view = harness.textView
        view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        view.insertText("^", replacementRange: view.selectedRange())
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        let afterCaret = "\(view.string.debugDescription) sel \(view.selectedRange())"
        view.insertText("e", replacementRange: view.selectedRange())
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        XCTAssertFalse(view.string.contains("]:"), afterCaret + " then " + view.string.debugDescription)

        let ns = view.string as NSString
        let marker = ns.range(of: "[^", options: .backwards)
        let partial = NSRange(location: marker.location + 2, length: ns.length - (marker.location + 2))
        view.insertCompletion(
            "fn1",
            forPartialWordRange: partial,
            movement: NSReturnTextMovement,
            isFinal: true
        )
        XCTAssertTrue(view.string.hasSuffix("[^fn1]: "), view.string.debugDescription)
    }

    func testContinuingANewDefinitionKeepsTheNextLetterInsideTheBrackets() {
        let harness = ShortcutHarness("")
        let view = harness.textView
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.insertText("[", replacementRange: view.selectedRange())
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        view.insertText("f", replacementRange: view.selectedRange())
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        view.insertText("a", replacementRange: view.selectedRange())
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))

        XCTAssertEqual(view.string, "[fa]")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 3, length: 0))
    }

    func testContinuingAFootnoteIdDoesNotCloseTheDefinition() {
        let text = "[^testing1]: This is a quick footnote\n\n[^]"
        let harness = ShortcutHarness(text)
        let view = harness.textView
        let caret = (text as NSString).range(of: "[^]").location + 2
        view.setSelectedRange(NSRange(location: caret, length: 0))
        let range = view.rangeForUserCompletion
        var index = 0
        let offered = view.completions(forPartialWordRange: range, indexOfSelectedItem: &index)
        view.insertText("t", replacementRange: view.selectedRange())
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        view.insertText("e", replacementRange: view.selectedRange())
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        XCTAssertEqual(
            view.string,
            "[^testing1]: This is a quick footnote\n\n[^te]",
            "range \(range) offered \(String(describing: offered))"
        )
    }

    func testFootnoteCompletionCanBeTurnedOff() {
        let text = "This is my text[^fn1]\n\n["
        let harness = ShortcutHarness(text)
        let view = harness.textView
        view.markdownConfiguration.set(.footnoteCompletion, enabled: false)
        view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        view.insertText("^", replacementRange: view.selectedRange())
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))

        XCTAssertEqual(view.string, "This is my text[^fn1]\n\n[^")
    }
}

@MainActor
final class LinkCompletionAcceptTests: XCTestCase {
    func testCompletingTheOnlyFootnoteDefinitionInsertsTheCloser() {
        let text = "This is my text[^fn1]\n\n["
        let harness = ShortcutHarness(text)
        let view = harness.textView
        harness.window.makeKeyAndOrderFront(nil)
        view.window?.makeFirstResponder(view)
        view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        view.insertText("^", replacementRange: view.selectedRange())
        acceptScheduledCompletion(view)

        XCTAssertEqual(view.string, "This is my text[^fn1]\n\n[^fn1]: ")
    }

    func testCompletingTheOnlyReferenceInsertsTheCloser() {
        let text = "See [label][\n\n[docs]: https://example.com\n"
        let harness = ShortcutHarness(text)
        let view = harness.textView
        harness.window.makeKeyAndOrderFront(nil)
        view.window?.makeFirstResponder(view)
        view.setSelectedRange(NSRange(location: (text as NSString).range(of: "][").location + 2, length: 0))
        view.insertText("d", replacementRange: view.selectedRange())
        acceptScheduledCompletion(view)

        XCTAssertTrue(view.string.hasPrefix("See [label][docs]\n"), view.string.debugDescription)
    }

    func testChoosingALaterReferenceStillClosesTheLink() {
        let text = "See [label]\n\n[alpha]: a\n[beta]: b\n"
        let harness = ShortcutHarness(text)
        let view = harness.textView
        view.markdownConfiguration.set(.characterPairing, enabled: false)
        harness.window.makeKeyAndOrderFront(nil)
        view.window?.makeFirstResponder(view)
        let caret = (text as NSString).range(of: "[label]").location + 7
        view.setSelectedRange(NSRange(location: caret, length: 0))
        view.insertText("[", replacementRange: view.selectedRange())
        acceptScheduledCompletion(view)

        let id = NSRange(location: caret + 1, length: 0)
        view.insertCompletion("beta", forPartialWordRange: id, movement: NSOtherTextMovement, isFinal: false)
        view.insertCompletion("beta", forPartialWordRange: id, movement: NSReturnTextMovement, isFinal: true)

        let usage = view.string.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        XCTAssertEqual(usage, "See [label][beta]")
    }
}

@MainActor
private func acceptScheduledCompletion(_ view: MarkdownTextView) {
    NSObject.cancelPreviousPerformRequests(withTarget: view)
    view.isAutocompleting = true
    view.complete(nil)
    view.isAutocompleting = false
}
