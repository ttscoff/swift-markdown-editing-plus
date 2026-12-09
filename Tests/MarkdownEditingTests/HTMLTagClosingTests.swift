import AppKit
import XCTest
@testable import MarkdownEditing

final class HTMLTagClosingTests: XCTestCase {
    private func open(
        _ text: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> String? {
        let ns = text as NSString
        let marker = ns.range(of: "|")
        XCTAssertNotEqual(marker.location, NSNotFound, file: file, line: line)
        let stripped = ns.replacingCharacters(in: marker, with: "")
        return HTMLTagClosing.openTagName(in: stripped, before: marker.location)
    }

    func testNearestOpenTag() {
        XCTAssertEqual(open("<div>|"), "div")
        XCTAssertEqual(open("<div><p>|"), "p")
        XCTAssertEqual(open("<div><p></p>|"), "div")
    }

    func testAttributesAndSpelling() {
        XCTAssertEqual(open("<div class=\"x\" title=\"a>b\">|"), "div")
        XCTAssertEqual(open("<DIV>|"), "DIV")
        XCTAssertNil(open("<div></DIV>|"))
        XCTAssertEqual(open("<my-widget>|"), "my-widget")
        XCTAssertEqual(open("<svg:rect>|"), "svg:rect")
    }

    func testNestingAndMismatches() {
        XCTAssertEqual(open("<div><div></div>|"), "div")
        XCTAssertNil(open("<div><span></div>|"))
        XCTAssertEqual(open("<div></span>|"), "div")
    }

    func testNothingOpen() {
        XCTAssertNil(open("|"))
        XCTAssertNil(open("hello|"))
        XCTAssertNil(open("< div>|"))
        XCTAssertNil(open("<https://example.com>|"))
        XCTAssertNil(open("<3|"))
    }

    func testVoidAndSelfClosing() {
        XCTAssertNil(open("<br>|"))
        XCTAssertNil(open("<img src=\"a.jpg\">|"))
        XCTAssertNil(open("<br />|"))
        XCTAssertNil(open("<br/>|"))
        XCTAssertNil(open("<div />|"))
        XCTAssertEqual(open("<div><br>|"), "div")
        XCTAssertNil(open("<BR>|"))
    }

    func testDeclarationsDoNotPush() {
        XCTAssertNil(open("<!DOCTYPE html>|"))
        XCTAssertEqual(open("<!DOCTYPE html><div>|"), "div")
        XCTAssertEqual(open("<?xml version=\"1.0\"?><div>|"), "div")
    }

    func testNewlineAndUnclosedQuote() {
        XCTAssertEqual(open("<div\n class=\"x\">|"), "div")
        XCTAssertNil(open("<div title=\"oops <p>|"))
    }

    func testFences() {
        let fence = String(repeating: "`", count: 3)
        XCTAssertNil(open(fence + "\n<div>\n" + fence + "\n|"))
        XCTAssertNil(open(fence + "\n|\n" + fence + "\n"))
        XCTAssertNil(open(fence + "\n<p>|"))
        XCTAssertEqual(open("<div>\n" + fence + "|"), "div")
    }

    func testTriggerInsideSkippedRegionIgnoresOuterTags() {
        let fence = String(repeating: "`", count: 3)
        XCTAssertNil(open("<section>`<div>|`"))
        XCTAssertNil(open("<section>\n" + fence + "\n|\n" + fence))
        XCTAssertNil(open("<section><!-- |"))
    }

    func testInlineCode() {
        XCTAssertNil(open("`<div>`|"))
        XCTAssertEqual(open("` <div>|"), "div")
        XCTAssertNil(open("`\n<div>\n`|"))
        XCTAssertNil(open("``<div>``|"))
        XCTAssertEqual(open("``<div>`|"), "div")
    }

    func testComments() {
        XCTAssertNil(open("<!-- <div> -->|"))
        XCTAssertNil(open("<!-- <div>|"))
        XCTAssertNil(open("<section>|<!-- comment -->"))
    }

    func testEmojiInsideQuotesDoesNotHideTheRest() {
        XCTAssertEqual(open("<div title=\"\u{1F600}\">|"), "div")
        XCTAssertEqual(open("<div><img alt=\"\u{1F44B}\"><span>|"), "span")
        XCTAssertEqual(open("<div><!DOCTYPE \"\u{1F600}\"><span>|"), "span")
        XCTAssertEqual(open("<div><?xml \"\u{1F600}\"><span>|"), "span")
    }

    func testOrdinaryMarkdownLines() {
        XCTAssertEqual(open("> <div>|"), "div")
        XCTAssertEqual(open("    <div>|"), "div")
    }

    func testFenceMarkerInsideCommentOrCodeSpanIsText() {
        let fence = String(repeating: "`", count: 3)
        XCTAssertEqual(open("<div>\n<!--\n" + fence + "\n-->\n<span>|"), "span")
        XCTAssertEqual(open("<div>\n`\n" + fence + "\n`\n<span>|"), "span")
        XCTAssertNil(open(fence + "\n<p>|"))
        XCTAssertEqual(open("<div>\n" + fence + "|"), "div")
        XCTAssertNil(open("<div>\n" + fence + "\n<p>|"))
    }

    func testUnclosedQuoteKeepsEarlierOpenTags() {
        XCTAssertEqual(open("<div><p title=\"x|"), "div")
        XCTAssertNil(open("<div title=\"oops <p>|"))
    }

    func testClosedQuoteInsideUnfinishedTagHidesTheInterior() {
        XCTAssertEqual(open("<div><p title=\"<em>\"|"), "div")
        XCTAssertEqual(open("<div><!DOCTYPE \"<span>\"|"), "div")
        XCTAssertEqual(open("<section><p title=\"<!--\"|"), "section")
    }

    func testMarkupAfterAClosedOrAbsentQuoteStillRuns() {
        XCTAssertNil(open("<section><p |<!-- comment -->"))
        XCTAssertNil(open("<section><p title=\"x\"|<!-- comment -->"))
        XCTAssertNil(open("<section><p title=\"x\" " + "`he|llo" + "`"))
    }

    func testCaretInCommentCodeSpanOrFenceAfterUnfinishedTag() {
        let tick = "`"
        let fence = String(repeating: "`", count: 3)
        XCTAssertNil(open("<section><p title=\"x\" <!-- TODO: \"fix\"|"))
        XCTAssertNil(open("<section><p <!-- TODO: \"fix\"|"))
        XCTAssertNil(open("<section><p title=\"x\" " + tick + "say \"hi\"|" + tick))
        XCTAssertNil(open("<section><p title=\"x\"\n" + fence + "\nsay \"hi\"|\n" + fence))
        XCTAssertNil(open("<section><p title=\"x\" <!-- todo>|"))
        XCTAssertNil(open("<section><p <!-- todo>|"))
        XCTAssertNil(open("<section><p title=\"x\" <!-- todo> still|"))
        XCTAssertNil(open("<section><!DOCTYPE <!-- TODO: \"fix\"|"))
        XCTAssertNil(open("<section><?xml <!-- TODO: \"fix\"|"))
    }

    func testCodeSpanEdgesHideOuterTags() {
        let tick = "`"
        XCTAssertNil(open("<section>" + tick + "|<div>" + tick))
        XCTAssertNil(open("<section>|" + tick + "<div>" + tick))
        XCTAssertNil(open("<section>" + tick + "|" + tick + "<div>" + tick + tick))
        XCTAssertNil(open("<section>" + tick + tick + "<div>|" + tick + tick))
        XCTAssertNil(open("<section>" + tick + tick + "<div>" + tick + "|" + tick))
        XCTAssertEqual(open(tick + " <div>|"), "div")
        XCTAssertEqual(open(tick + "<div>" + tick + "<span>|"), "span")
        XCTAssertEqual(open("<section>" + tick + "<div>" + tick + "|"), "section")
        XCTAssertEqual(open("<section>" + tick + tick + "<div>" + tick + tick + "<span>|"), "span")
    }

    func testQuotedGreaterThanDoesNotEndDeclaration() {
        XCTAssertEqual(open("<div><!DOCTYPE \"><span>\">|"), "div")
        XCTAssertEqual(open("<div><?xml \"><span>\">|"), "div")
        XCTAssertEqual(open("<div><!DOCTYPE '><span>'>|"), "div")
        XCTAssertEqual(open("<div><?xml '><span>'>|"), "div")
        XCTAssertEqual(open("<div><!DOCTYPE \"><span>|"), "div")
        XCTAssertEqual(open("<div><?xml \"><span>|"), "div")
        XCTAssertNil(open("<!DOCTYPE \"><span>|"))
        XCTAssertEqual(open("<div><!DOCTYPE \"><span>\"><p>|"), "p")
    }

    private func edit(
        _ text: String,
        inserting: String = "/",
        selectionLength: Int = 0,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> TextEdit? {
        let ns = text as NSString
        let marker = ns.range(of: "|")
        XCTAssertNotEqual(marker.location, NSNotFound, file: file, line: line)
        let stripped = ns.replacingCharacters(in: marker, with: "")
        let context = EditingContext(
            text: stripped,
            selectedRange: NSRange(location: marker.location, length: selectionLength)
        )
        return HTMLTagClosing.edit(inserting: inserting, in: context)
    }

    func testSlashAfterBracketConsumesPairedCloser() {
        let result = edit("<div><|>")
        XCTAssertEqual(result?.range, NSRange(location: 5, length: 2))
        XCTAssertEqual(result?.replacement, "</div>")
        XCTAssertEqual(result?.selectedRange, NSRange(location: 11, length: 0))
    }

    func testSlashAfterBareBracket() {
        let result = edit("<div><|")
        XCTAssertEqual(result?.range, NSRange(location: 5, length: 1))
        XCTAssertEqual(result?.replacement, "</div>")
        XCTAssertEqual(result?.selectedRange, NSRange(location: 11, length: 0))
    }

    func testSlashDoesNothingWithoutAnOpenTag() {
        XCTAssertNil(edit("<|>"))
        XCTAssertNil(edit("<|"))
    }

    func testSlashIgnoresSelectionAndOtherInserts() {
        XCTAssertNil(edit("<div><|", selectionLength: 1))
        XCTAssertNil(edit("<div><|", inserting: "</div>"))
        XCTAssertNil(edit("|"))
    }

    func testHTMLTagClosingDefaultsOn() {
        XCTAssertTrue(MarkdownEditingFeature.htmlTagClosing.defaultEnabled)
    }

    @MainActor
    func testHandleInsertCompletesTheOpenTag() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 120))
        textView.string = "<div><"
        textView.setSelectedRange(NSRange(location: 6, length: 0))
        let controller = MarkdownEditingController()
        controller.attach(to: textView)
        controller.configuration.set(.characterPairing, enabled: false)

        XCTAssertTrue(controller.handleInsert("/"))
        XCTAssertEqual(textView.string, "<div></div>")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 11, length: 0))
    }

    @MainActor
    func testHandleInsertLeavesTheSlashAloneWhenDisabled() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 120))
        textView.string = "<div><"
        textView.setSelectedRange(NSRange(location: 6, length: 0))
        let controller = MarkdownEditingController()
        controller.attach(to: textView)
        controller.configuration.set(.htmlTagClosing, enabled: false)

        XCTAssertFalse(controller.handleInsert("/"))
        XCTAssertEqual(textView.string, "<div><")
    }

    @MainActor
    func testHandleInsertFallsThroughWhenNothingIsOpen() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 120))
        textView.string = "<"
        textView.setSelectedRange(NSRange(location: 1, length: 0))
        let controller = MarkdownEditingController()
        controller.attach(to: textView)

        XCTAssertFalse(controller.handleInsert("/"))
        XCTAssertEqual(textView.string, "<")
    }
}
