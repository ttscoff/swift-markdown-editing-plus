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

    func testSplitPutsCaretAtEndOfEachSelectedLine() {
        let text = "hello\nworld\n!"
        let all = NSRange(location: 0, length: (text as NSString).length)
        XCTAssertEqual(
            MultiCursorEngine.splitIntoLines(all, in: text),
            [
                NSRange(location: 5, length: 0),
                NSRange(location: 11, length: 0),
                NSRange(location: 13, length: 0)
            ]
        )
    }

    func testSplitIgnoresLineThatSelectionOnlyEndsOn() {
        // "ab\ncd\nef" — select "ab\ncd\n" (length 6). "ef" starts at 6.
        let text = "ab\ncd\nef"
        XCTAssertEqual(
            MultiCursorEngine.splitIntoLines(NSRange(location: 0, length: 6), in: text),
            [
                NSRange(location: 2, length: 0),
                NSRange(location: 5, length: 0)
            ]
        )
    }

    func testSplitPartialFirstAndLastLine() {
        // "hello\nworld" — from index 2 through index 8.
        let text = "hello\nworld"
        XCTAssertEqual(
            MultiCursorEngine.splitIntoLines(NSRange(location: 2, length: 6), in: text),
            [
                NSRange(location: 5, length: 0),
                NSRange(location: 8, length: 0)
            ]
        )
    }

    func testSplitEmptyLine() {
        let text = "ab\n\ncd"
        XCTAssertEqual(
            MultiCursorEngine.splitIntoLines(NSRange(location: 0, length: (text as NSString).length), in: text),
            [
                NSRange(location: 2, length: 0),
                NSRange(location: 3, length: 0),
                NSRange(location: 6, length: 0)
            ]
        )
    }

    func testSplitOfCaretStaysOneCaret() {
        XCTAssertEqual(
            MultiCursorEngine.splitIntoLines(NSRange(location: 2, length: 0), in: "hello"),
            [NSRange(location: 2, length: 0)]
        )
    }

    func testSplitOfOnlyTheLineBreak() {
        XCTAssertEqual(
            MultiCursorEngine.splitIntoLines(NSRange(location: 2, length: 1), in: "ab\ncd"),
            [NSRange(location: 2, length: 0)]
        )
    }

    func testSplitOfCRLFBreakPutsCaretBeforeTheBreak() {
        let text = "ab\r\ncd"
        let lf = (text as NSString).range(of: "\n").location
        XCTAssertEqual(
            MultiCursorEngine.splitIntoLines(NSRange(location: lf, length: 1), in: text),
            [NSRange(location: 2, length: 0)]
        )
    }

    func testSplitStartingOnCRLFNewlineIncludesThatLine() {
        let text = "ab\r\ncd"
        let lf = (text as NSString).range(of: "\n").location
        let length = (text as NSString).length - lf
        XCTAssertEqual(
            MultiCursorEngine.splitIntoLines(NSRange(location: lf, length: length), in: text),
            [
                NSRange(location: 2, length: 0),
                NSRange(location: 6, length: 0)
            ]
        )
    }
}
