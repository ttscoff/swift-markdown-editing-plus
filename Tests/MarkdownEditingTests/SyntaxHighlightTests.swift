import XCTest
@testable import MarkdownEditing

final class SyntaxHighlightTests: XCTestCase {
    func testInlineCodeDoesNotCrossNewlines() {
        let text = "before `open\nstill going` after"
        let spans = MarkdownSyntaxSpans.spans(in: text)
        let code = spans.filter { $0.kind == .code }
        XCTAssertTrue(code.isEmpty, "unclosed single-line code must not span newlines")
    }

    func testInlineCodeStaysOnOnePhrase() {
        let text = "- Lists: type `- item` then Return"
        let spans = MarkdownSyntaxSpans.spans(in: text)
        let code = spans.filter { $0.kind == .code }
        XCTAssertEqual(code.count, 1)
        let snippet = (text as NSString).substring(with: code[0].range)
        XCTAssertEqual(snippet, "`- item`")
        let thenRange = (text as NSString).range(of: "then Return")
        XCTAssertFalse(code.contains { NSIntersectionRange($0.range, thenRange).length > 0 })
    }

    func testMultipleInlineCodesOnOneLine() {
        let text = "type `(` or `[` or `*`"
        let spans = MarkdownSyntaxSpans.spans(in: text).filter { $0.kind == .code }
        XCTAssertEqual(spans.count, 3)
        let bits = spans.map { (text as NSString).substring(with: $0.range) }
        XCTAssertEqual(bits, ["`(`", "`[`", "`*`"])
    }

    func testReferenceLinkDoesNotRunPastClosingBracket() {
        let text = "see [press][docs] F6 for more"
        let spans = MarkdownSyntaxSpans.spans(in: text).filter { $0.kind == .link }
        XCTAssertEqual(spans.count, 1)
        XCTAssertEqual((text as NSString).substring(with: spans[0].range), "[press][docs]")
    }

    func testIncompleteReferenceIsNotALink() {
        let text = "Try completing here: [docs]["
        let links = MarkdownSyntaxSpans.spans(in: text).filter { $0.kind == .link }
        XCTAssertTrue(links.isEmpty)
    }

    func testShortcutReferenceIsALinkWhenADefinitionMatches() {
        let text = """
        [inline text]: https://brettterpstra.com

        This is just [inline text] without a second square bracket.
        """
        let links = linkSnippets(in: text)
        XCTAssertEqual(links, ["[inline text]"])
    }

    func testShortcutReferenceWithoutADefinitionIsNotALink() {
        let text = "This is just [inline text] without a definition."
        XCTAssertTrue(linkSnippets(in: text).isEmpty)
    }

    func testShortcutReferenceMatchIgnoresCaseAndExtraSpaces() {
        let text = "[Inline   Text]: https://example.com\n\nSee [inline text] here."
        XCTAssertEqual(linkSnippets(in: text), ["[inline text]"])
    }

    func testFenceBodyDoesNotColorTextBeforeFence() {
        let text = """
        before

        ```swift
        print(1)
        ```

        after
        """
        let spans = MarkdownSyntaxSpans.spans(in: text)
        let before = (text as NSString).range(of: "before")
        let printRange = (text as NSString).range(of: "print(1)")
        let after = (text as NSString).range(of: "after")

        XCTAssertFalse(spans.contains {
            ($0.kind == .code || $0.kind == .fence)
                && NSIntersectionRange($0.range, before).length > 0
        })
        XCTAssertTrue(spans.contains {
            $0.kind == .code && NSIntersectionRange($0.range, printRange).length > 0
        })
        XCTAssertFalse(spans.contains {
            ($0.kind == .code || $0.kind == .fence)
                && NSIntersectionRange($0.range, after).length > 0
        })
    }

    func testUnclosedFenceDoesNotColorIntro() {
        let text = """
        intro
        ```
        body
        """
        let spans = MarkdownSyntaxSpans.spans(in: text)
        XCTAssertTrue(spans.contains { $0.kind == .fence })
        XCTAssertTrue(spans.contains { $0.kind == .code })
        let intro = (text as NSString).range(of: "intro")
        XCTAssertFalse(spans.contains {
            $0.kind == .code && NSIntersectionRange($0.range, intro).length > 0
        })
    }

    func testBoldAndItalicInnerSpans() {
        let text = "say **BOLD** and _italic_ done"
        let spans = MarkdownSyntaxSpans.spans(in: text)
        let bold = spans.first { $0.kind == .bold }
        let italic = spans.first { $0.kind == .italic }
        XCTAssertEqual(bold.map { (text as NSString).substring(with: $0.range) }, "BOLD")
        XCTAssertEqual(italic.map { (text as NSString).substring(with: $0.range) }, "italic")
        XCTAssertTrue(spans.contains { $0.kind == .emphasis })
    }

    func testHTMLCommentGraysMarkersAndContent() {
        let text = "see <!-- hidden **bold** --> next"
        let spans = MarkdownSyntaxSpans.spans(in: text)
        let comments = spans.filter { $0.kind == .comment }
        XCTAssertEqual(comments.count, 1)
        XCTAssertEqual((text as NSString).substring(with: comments[0].range), "<!-- hidden **bold** -->")
        let bold = (text as NSString).range(of: "bold")
        XCTAssertFalse(spans.contains {
            $0.kind == .bold && NSIntersectionRange($0.range, bold).length > 0
        })
    }

    func testHTMLCommentCanSpanLines() {
        let text = "<!--\nline\n-->"
        let spans = MarkdownSyntaxSpans.spans(in: text).filter { $0.kind == .comment }
        XCTAssertEqual(spans.count, 1)
        XCTAssertEqual(spans[0].range, NSRange(location: 0, length: (text as NSString).length))
    }

    func testUnclosedHTMLCommentIsNotHighlighted() {
        let text = "<!-- still writing"
        XCTAssertFalse(MarkdownSyntaxSpans.spans(in: text).contains { $0.kind == .comment })
    }

    private func linkSnippets(in text: String) -> [String] {
        MarkdownSyntaxSpans.spans(in: text)
            .filter { $0.kind == .link }
            .map { (text as NSString).substring(with: $0.range) }
    }

    func testHTMLCommentInsideFenceStaysCode() {
        let text = "```\n<!-- code -->\n```"
        let spans = MarkdownSyntaxSpans.spans(in: text)
        XCTAssertFalse(spans.contains { $0.kind == .comment })
        XCTAssertTrue(spans.contains { $0.kind == .code })
    }

    func testCriticMarkupSpans() {
        let text = "{++add++} {--del--} {==hi==} {>>note<<} {~~old~>new~~}"
        let spans = MarkdownSyntaxSpans.spans(in: text)
        func snippet(_ kind: MarkdownSyntaxSpans.Kind) -> [String] {
            spans.filter { $0.kind == kind }.map { (text as NSString).substring(with: $0.range) }
        }
        XCTAssertEqual(snippet(.criticAddition), ["{++add++}", "new~~}"])
        XCTAssertEqual(snippet(.criticDeletion), ["{--del--}", "{~~old~>"])
        XCTAssertTrue(snippet(.highlight).contains("{==hi==}"))
        XCTAssertTrue(snippet(.comment).contains("{>>note<<}"))
    }

    func testCriticMarkupInsideAFenceStaysCode() {
        let text = "```\n{++add++}\n```"
        let spans = MarkdownSyntaxSpans.spans(in: text)
        XCTAssertFalse(spans.contains { $0.kind == .criticAddition })
        XCTAssertTrue(spans.contains { $0.kind == .code })
    }

    func testHeadingLevelsAreDetected() {
        let text = "# One\n## Two\n### Three"
        let spans = MarkdownSyntaxSpans.spans(in: text)
        let levels = spans.compactMap { span -> Int? in
            if case .heading(let level) = span.kind { return level }
            return nil
        }
        XCTAssertEqual(levels, [1, 2, 3])
    }
}
