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
}
