import XCTest
@testable import MarkdownEditing

final class GremlinTests: XCTestCase {
    func testFlagsTrulyBadInvisibles() {
        XCTAssertTrue(MarkdownGremlins.isGremlin("\u{00A0}")) // NBSP
        XCTAssertTrue(MarkdownGremlins.isGremlin("\u{200B}")) // ZWSP
        XCTAssertTrue(MarkdownGremlins.isGremlin("\u{FEFF}")) // BOM
        XCTAssertTrue(MarkdownGremlins.isGremlin("\u{202E}")) // RTL override
    }

    func testIgnoresEverydayUnicode() {
        XCTAssertFalse(MarkdownGremlins.isGremlin("—"))
        XCTAssertFalse(MarkdownGremlins.isGremlin("⌃"))
        XCTAssertFalse(MarkdownGremlins.isGremlin("⌘"))
        XCTAssertFalse(MarkdownGremlins.isGremlin("↩"))
        XCTAssertFalse(MarkdownGremlins.isGremlin("é"))
        XCTAssertFalse(MarkdownGremlins.isGremlin("a"))
        XCTAssertFalse(MarkdownGremlins.isGremlin("\n"))
        XCTAssertFalse(MarkdownGremlins.isGremlin("\t"))
    }
}
