import AppKit
import XCTest
@testable import MarkdownEditing

final class HTMLPasteTests: XCTestCase {
    func testHeadingAndParagraph() {
        let html = "<h1>Title</h1><p>Body</p>"
        XCTAssertEqual(HTMLPaste.markdown(from: html), "# Title\n\nBody")
    }

    func testUnorderedListUsesTheBullet() {
        let html = "<ul><li>One</li><li>Two</li></ul>"
        XCTAssertEqual(HTMLPaste.markdown(from: html, bullet: "-"), "- One\n- Two")
    }

    func testOrderedList() {
        let html = "<ol><li>One</li><li>Two</li></ol>"
        XCTAssertEqual(HTMLPaste.markdown(from: html), "1. One\n2. Two")
    }

    func testBlockquote() {
        let html = "<blockquote><p>Said</p></blockquote>"
        XCTAssertEqual(HTMLPaste.markdown(from: html), "> Said")
    }

    func testFencedCodeKeepsTheLanguage() {
        let html = "<pre><code class=\"language-swift\">let x = 1</code></pre>"
        XCTAssertEqual(HTMLPaste.markdown(from: html), "```swift\nlet x = 1\n```")
    }

    func testTable() {
        let html = "<table><tr><th>A</th><th>B</th></tr><tr><td>1</td><td>2</td></tr></table>"
        XCTAssertEqual(HTMLPaste.markdown(from: html), "| A | B |\n| --- | --- |\n| 1 | 2 |")
    }

    func testLinkInsideAListItem() {
        let html = "<ul><li>See <a href=\"https://example.com\">docs</a></li></ul>"
        XCTAssertEqual(
            HTMLPaste.markdown(from: html, bullet: "-"),
            "- See [docs](https://example.com)"
        )
    }

    func testNestedList() {
        let html = "<ul><li>A<ul><li>B</li></ul></li></ul>"
        XCTAssertEqual(HTMLPaste.markdown(from: html, bullet: "-"), "- A\n  - B")
    }

    func testInlineOnlyPasteStaysPlain() {
        XCTAssertNil(HTMLPaste.markdown(from: "<p><b>Bold</b> word</p>"))
        XCTAssertNil(HTMLPaste.markdown(from: "<b>word</b>"))
    }

    func testHorizontalRuleDecodesEntities() {
        XCTAssertEqual(HTMLPaste.markdown(from: "<p>A &amp; B</p><hr>"), "A & B\n\n---")
    }
}

final class BlockquotePasteTests: XCTestCase {
    func testLaterLinesKeepTheQuotePrefix() {
        let text = "> hello"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: (text as NSString).length, length: 0))
        let edit = PasteBehavior.blockquotePaste(clipboard: "one\ntwo", in: ctx)
        XCTAssertEqual(edit?.replacement, "one\n> two")
        XCTAssertEqual(edit?.range.location, (text as NSString).length)
    }

    func testSingleLinePasteIsLeftAlone() {
        let text = "> hello"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: 2, length: 0))
        XCTAssertNil(PasteBehavior.blockquotePaste(clipboard: "one", in: ctx))
    }

    func testPlainLineIsLeftAlone() {
        let ctx = EditingContext(text: "hello", selectedRange: NSRange(location: 5, length: 0))
        XCTAssertNil(PasteBehavior.blockquotePaste(clipboard: "one\ntwo", in: ctx))
    }

    func testNestedQuotePrefixIsKept() {
        let text = "> > hello"
        let ctx = EditingContext(text: text, selectedRange: NSRange(location: (text as NSString).length, length: 0))
        let edit = PasteBehavior.blockquotePaste(clipboard: "one\ntwo", in: ctx)
        XCTAssertEqual(edit?.replacement, "one\n> > two")
    }
}

final class WikiLinkPairingTests: XCTestCase {
    private let on = CharacterPairing.Options(enableWikiLinkPairing: true)
    private let off = CharacterPairing.Options(enableWikiLinkPairing: false)

    func testSecondBracketClosesThePairAroundTheCaret() {
        let ctx = EditingContext(text: "[]", selectedRange: NSRange(location: 1, length: 0))
        let edit = CharacterPairing.edit(inserting: "[", in: ctx, options: on)
        XCTAssertEqual(edit?.replacement, "[[]]")
        XCTAssertEqual(edit?.range, NSRange(location: 0, length: 2))
        XCTAssertEqual(edit?.selectedRange, NSRange(location: 2, length: 0))
    }

    func testSecondBracketClosesWhenTheFirstWasNotPaired() {
        let ctx = EditingContext(text: "[", selectedRange: NSRange(location: 1, length: 0))
        let edit = CharacterPairing.edit(inserting: "[", in: ctx, options: on)
        XCTAssertEqual(edit?.replacement, "[]]")
        XCTAssertEqual(edit?.selectedRange.location, 2)
    }

    func testFlagOffDoesNotCloseWikiBrackets() {
        let ctx = EditingContext(text: "[]", selectedRange: NSRange(location: 1, length: 0))
        XCTAssertNil(CharacterPairing.edit(inserting: "[", in: ctx, options: off))
    }

    func testFirstBracketStillPairs() {
        let ctx = EditingContext(text: "hello ", selectedRange: NSRange(location: 6, length: 0))
        let edit = CharacterPairing.edit(inserting: "[", in: ctx, options: on)
        XCTAssertEqual(edit?.replacement, "[]")
        XCTAssertEqual(edit?.selectedRange.location, 7)
    }
}

final class CodeSpellingTests: XCTestCase {
    func testFenceBodyIsCode() {
        let text = "prose\n```\nlet x = 1\n```\nafter"
        let word = (text as NSString).range(of: "let")
        XCTAssertTrue(CodeSpelling.contains(word, in: text))
        XCTAssertFalse(CodeSpelling.contains((text as NSString).range(of: "prose"), in: text))
        XCTAssertFalse(CodeSpelling.contains((text as NSString).range(of: "after"), in: text))
    }

    func testInlineCodeIsCode() {
        let text = "see `widget` here"
        XCTAssertTrue(CodeSpelling.contains((text as NSString).range(of: "widget"), in: text))
        XCTAssertFalse(CodeSpelling.contains((text as NSString).range(of: "here"), in: text))
    }

    func testUnclosedFenceRunsToTheEnd() {
        let text = "```\nstill code"
        XCTAssertTrue(CodeSpelling.contains((text as NSString).range(of: "still"), in: text))
    }

    func testCaretInsideInlineCode() {
        let text = "`code`"
        XCTAssertTrue(CodeSpelling.contains(NSRange(location: 2, length: 0), in: text))
        XCTAssertFalse(CodeSpelling.contains(NSRange(location: (text as NSString).length, length: 0), in: text))
    }
}

final class ExtraSyntaxSpanTests: XCTestCase {
    func testStrikethroughHighlightWikiRuleAndTablePipes() {
        let text = "~~gone~~ ==hi== [[Note]]\n\n---\n\n| a | b |"
        let spans = MarkdownSyntaxSpans.spans(in: text)
        func snippet(_ kind: MarkdownSyntaxSpans.Kind) -> [String] {
            spans.filter { $0.kind == kind }.map { (text as NSString).substring(with: $0.range) }
        }
        XCTAssertEqual(snippet(.strikethrough), ["~~gone~~"])
        XCTAssertEqual(snippet(.highlight), ["==hi=="])
        XCTAssertEqual(snippet(.wikiLink), ["[[Note]]"])
        XCTAssertEqual(snippet(.thematicBreak), ["---"])
        XCTAssertEqual(snippet(.table), ["|", "|", "|"])
    }

    func testMarkersInsideCodeStayCode() {
        let text = "`~~no~~`"
        let spans = MarkdownSyntaxSpans.spans(in: text)
        XCTAssertFalse(spans.contains { $0.kind == .strikethrough })
        XCTAssertTrue(spans.contains { $0.kind == .code })
    }

    func testTaskCheckboxIsNotAWikiLink() {
        let text = "- [ ] todo"
        XCTAssertFalse(MarkdownSyntaxSpans.spans(in: text).contains { $0.kind == .wikiLink })
    }
}

final class FileDropProviderTests: XCTestCase {
    func testProviderMarkdownReplacesTheImageDefault() {
        let text = URL(fileURLWithPath: "/tmp/notes/notes.txt")
        let markdown = FileDrop.markdown(for: [text], relativeTo: nil) { _ in
            "[notes](notes.txt)"
        }
        XCTAssertEqual(markdown, "[notes](notes.txt)")
    }

    func testNilProviderKeepsImageDropAndSkipsOtherFiles() {
        let document = URL(fileURLWithPath: "/tmp/notes/post.md")
        let text = URL(fileURLWithPath: "/tmp/notes/notes.txt")
        let image = URL(fileURLWithPath: "/tmp/notes/photo.png")
        XCTAssertEqual(
            FileDrop.markdown(for: [text, image], relativeTo: document, provider: nil),
            "![photo](photo.png)"
        )
        XCTAssertNil(FileDrop.markdown(for: [text], relativeTo: document, provider: nil))
    }

    func testEmptyProviderResultFallsThroughToImages() {
        let document = URL(fileURLWithPath: "/tmp/notes/post.md")
        let image = URL(fileURLWithPath: "/tmp/notes/photo.png")
        XCTAssertEqual(
            FileDrop.markdown(for: [image], relativeTo: document) { _ in "  " },
            "![photo](photo.png)"
        )
    }
}

@MainActor
final class PasteFlagTests: XCTestCase {
    private func view(_ text: String, caret: Int) -> (MarkdownEditingController, NSTextView) {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        textView.string = text
        textView.setSelectedRange(NSRange(location: caret, length: 0))
        let controller = MarkdownEditingController()
        controller.attach(to: textView)
        return (controller, textView)
    }

    func testHTMLPasteFlagOffLeavesTheText() {
        let (controller, textView) = view("hello", caret: 5)
        controller.configuration.set(.smartHTMLPaste, enabled: false)
        XCTAssertFalse(controller.handleHTMLPaste("<h1>Title</h1>"))
        XCTAssertEqual(textView.string, "hello")
    }

    func testHTMLPasteFlagOnInsertsMarkdown() {
        let (controller, textView) = view("hello", caret: 5)
        controller.configuration.set(.smartHTMLPaste, enabled: true)
        XCTAssertTrue(controller.handleHTMLPaste("<h1>Title</h1>"))
        XCTAssertEqual(textView.string, "hello# Title")
    }

    func testQuotePasteFlagOffLeavesMultilinePaste() {
        let (controller, textView) = view("> hello", caret: 7)
        controller.configuration.set(.blockquotePaste, enabled: false)
        XCTAssertFalse(controller.handlePaste(clipboard: "one\ntwo"))
        XCTAssertEqual(textView.string, "> hello")
    }

    func testQuotePasteFlagOnPrefixesLaterLines() {
        let (controller, textView) = view("> hello", caret: 7)
        controller.configuration.set(.blockquotePaste, enabled: true)
        XCTAssertTrue(controller.handlePaste(clipboard: "one\ntwo"))
        XCTAssertEqual(textView.string, "> helloone\n> two")
    }

    func testSpellingFlagOffLeavesContinuousChecking() {
        let (controller, textView) = view("```\ncode\n```", caret: 5)
        textView.isContinuousSpellCheckingEnabled = true
        controller.configuration.set(.codeSpellingExclusion, enabled: false)
        controller.selectionChanged()
        XCTAssertTrue(textView.isContinuousSpellCheckingEnabled)
    }

    func testSpellingFlagOnTurnsCheckingOffInsideCodeAndRestoresIt() {
        let text = "```\ncode\n```\nprose"
        let (controller, textView) = view(text, caret: 5)
        textView.isContinuousSpellCheckingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = true
        controller.configuration.set(.codeSpellingExclusion, enabled: true)
        controller.selectionChanged()
        XCTAssertFalse(textView.isContinuousSpellCheckingEnabled)
        XCTAssertFalse(textView.isAutomaticQuoteSubstitutionEnabled)

        let prose = (text as NSString).range(of: "prose").location
        textView.setSelectedRange(NSRange(location: prose, length: 0))
        controller.selectionChanged()
        XCTAssertTrue(textView.isContinuousSpellCheckingEnabled)
        XCTAssertTrue(textView.isAutomaticQuoteSubstitutionEnabled)
    }
}
