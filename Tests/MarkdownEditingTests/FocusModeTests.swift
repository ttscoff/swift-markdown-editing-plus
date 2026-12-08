import XCTest
@testable import MarkdownEditing

final class FocusModeTests: XCTestCase {
    func testParagraphFocus() {
        let text = "First paragraph.\n\nSecond paragraph here."
        let second = (text as NSString).range(of: "Second")
        let range = FocusModeRanges.focusRange(
            mode: .paragraph,
            in: text,
            selection: NSRange(location: second.location, length: 0)
        )
        XCTAssertEqual(
            range.map { (text as NSString).substring(with: $0).trimmingCharacters(in: .newlines) },
            "Second paragraph here."
        )
    }

    func testSentenceFocus() {
        let text = "Hello world. Next sentence! Third?"
        let next = (text as NSString).range(of: "Next")
        let range = FocusModeRanges.focusRange(
            mode: .sentence,
            in: text,
            selection: NSRange(location: next.location, length: 0)
        )
        let snippet = range.map { (text as NSString).substring(with: $0).trimmingCharacters(in: .whitespaces) }
        XCTAssertEqual(snippet, "Next sentence!")
    }

    func testOffReturnsNil() {
        let text = "Hello."
        XCTAssertNil(FocusModeRanges.focusRange(
            mode: .off,
            in: text,
            selection: NSRange(location: 0, length: 0)
        ))
    }
}
