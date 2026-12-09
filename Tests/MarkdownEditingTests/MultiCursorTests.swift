import XCTest
@testable import MarkdownEditing

final class MultiCursorTests: XCTestCase {
    func testMultipleCursorsDefaultsOn() {
        XCTAssertTrue(MarkdownEditingFeature.multipleCursors.defaultEnabled)
    }

    func testMergeTouchingCarets() {
        let cursors = [
            MultiCursor(range: NSRange(location: 4, length: 0), preferredX: 10),
            MultiCursor(range: NSRange(location: 4, length: 0), preferredX: 20)
        ]
        let result = MultiCursorEngine.normalized(cursors, primaryIndex: 1, in: "hello")
        XCTAssertEqual(result.cursors.count, 1)
        XCTAssertEqual(result.cursors[0].range, NSRange(location: 4, length: 0))
        XCTAssertEqual(result.primaryIndex, 0)
        XCTAssertEqual(result.cursors[0].preferredX, 20)
    }

    func testMergeOverlapKeepsPrimaryPreferredX() {
        let cursors = [
            MultiCursor(range: NSRange(location: 0, length: 4)),
            MultiCursor(range: NSRange(location: 2, length: 4), preferredX: 8)
        ]
        let result = MultiCursorEngine.normalized(cursors, primaryIndex: 1, in: "abcdefgh")
        XCTAssertEqual(result.cursors.count, 1)
        XCTAssertEqual(result.cursors[0].range, NSRange(location: 0, length: 6))
        XCTAssertEqual(result.primaryIndex, 0)
        XCTAssertEqual(result.cursors[0].preferredX, 8)
    }

    func testRangeContainingNewlineSplitsIntoLinePieces() {
        let pieces = MultiCursorEngine.withoutLineBreak(
            NSRange(location: 1, length: 4),
            in: "ab\ncd"
        )
        XCTAssertEqual(pieces, [
            NSRange(location: 1, length: 1),
            NSRange(location: 3, length: 2)
        ])
    }

    func testCaretOnNewlineIndexStays() {
        let pieces = MultiCursorEngine.withoutLineBreak(
            NSRange(location: 2, length: 0),
            in: "ab\ncd"
        )
        XCTAssertEqual(pieces, [NSRange(location: 2, length: 0)])
    }
}
