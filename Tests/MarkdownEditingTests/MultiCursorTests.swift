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

    func testInsertAtTwoCaretsFromTheEnd() {
        let cursors = [
            MultiCursor(range: NSRange(location: 0, length: 0)),
            MultiCursor(range: NSRange(location: 5, length: 0), preferredX: 4)
        ]
        let change = MultiCursorEngine.inserting("X", cursors: cursors, primaryIndex: 1, in: "ab\ncd")
        XCTAssertEqual(change.replacements.map(\.range.location), [5, 0])
        XCTAssertEqual(change.replacements.map(\.text), ["X", "X"])
        XCTAssertEqual(change.cursors.map(\.range), [
            NSRange(location: 1, length: 0),
            NSRange(location: 7, length: 0)
        ])
        XCTAssertNil(change.cursors[1].preferredX)
        XCTAssertEqual(change.primaryIndex, 1)
    }

    func testInsertReplacesAWideRange() {
        let cursors = [MultiCursor(range: NSRange(location: 1, length: 3))]
        let change = MultiCursorEngine.inserting("Z", cursors: cursors, primaryIndex: 0, in: "abcdef")
        XCTAssertEqual(change.replacements, [
            MultiCursorChange.Replacement(range: NSRange(location: 1, length: 3), text: "Z")
        ])
        XCTAssertEqual(change.cursors[0].range, NSRange(location: 2, length: 0))
    }

    func testDeleteBackwardGraphemeAndEmoji() {
        let text = "A👍B"
        let emojiEnd = ("A👍" as NSString).length
        let cursors = [MultiCursor(range: NSRange(location: emojiEnd, length: 0))]
        let change = MultiCursorEngine.deletingBackward(cursors: cursors, primaryIndex: 0, in: text)
        XCTAssertEqual(change.replacements.first?.text, "")
        XCTAssertEqual((text as NSString).substring(with: change.replacements[0].range), "👍")
        XCTAssertEqual(change.cursors[0].range.location, 1)
    }

    func testDeleteBackwardOfWideRangeRemovesIt() {
        let cursors = [MultiCursor(range: NSRange(location: 1, length: 2))]
        let change = MultiCursorEngine.deletingBackward(cursors: cursors, primaryIndex: 0, in: "abcd")
        XCTAssertEqual(change.replacements, [
            MultiCursorChange.Replacement(range: NSRange(location: 1, length: 2), text: "")
        ])
        XCTAssertEqual(change.cursors[0].range, NSRange(location: 1, length: 0))
    }

    func testDeleteWordBackwardAtEndOfWord() {
        let text = "hello world"
        let cursors = [MultiCursor(range: NSRange(location: (text as NSString).length, length: 0))]
        let change = MultiCursorEngine.deletingWordBackward(cursors: cursors, primaryIndex: 0, in: text)
        XCTAssertEqual((text as NSString).substring(with: change.replacements[0].range), "world")
        XCTAssertEqual(change.cursors[0].range.location, 6)
    }

    func testDeleteWordBackwardInsideWord() {
        let cursors = [MultiCursor(range: NSRange(location: 3, length: 0))]
        let change = MultiCursorEngine.deletingWordBackward(cursors: cursors, primaryIndex: 0, in: "hello")
        XCTAssertEqual(change.replacements[0].range, NSRange(location: 0, length: 3))
    }

    func testDeleteWordBackwardOverlappingCaretsBecomeOneDeletion() {
        let cursors = [
            MultiCursor(range: NSRange(location: 2, length: 0)),
            MultiCursor(range: NSRange(location: 6, length: 0))
        ]
        let change = MultiCursorEngine.deletingWordBackward(
            cursors: cursors,
            primaryIndex: 1,
            in: "hello world"
        )
        XCTAssertEqual(change.replacements.count, 1)
        XCTAssertEqual(change.replacements[0].range, NSRange(location: 0, length: 6))
        XCTAssertEqual(change.replacements[0].text, "")
        XCTAssertEqual(change.cursors.count, 1)
        XCTAssertEqual(change.cursors[0].range, NSRange(location: 0, length: 0))
    }

    func testDeleteForwardAtEndIsNoOp() {
        let cursors = [MultiCursor(range: NSRange(location: 5, length: 0))]
        let change = MultiCursorEngine.deletingForward(cursors: cursors, primaryIndex: 0, in: "hello")
        XCTAssertTrue(change.replacements.isEmpty)
        XCTAssertEqual(change.cursors[0].range.location, 5)
    }

    func testMoveLeftCollapsesSelectionWithoutStepping() {
        let cursors = [MultiCursor(range: NSRange(location: 1, length: 3))]
        let result = MultiCursorEngine.moveLeft(cursors: cursors, primaryIndex: 0, in: "abcdef")
        XCTAssertEqual(result.cursors[0].range, NSRange(location: 1, length: 0))
    }

    func testMoveLeftOnCaretStepsOneGrapheme() {
        let text = "A👍"
        let loc = (text as NSString).length
        let result = MultiCursorEngine.moveLeft(
            cursors: [MultiCursor(range: NSRange(location: loc, length: 0))],
            primaryIndex: 0,
            in: text
        )
        XCTAssertEqual(result.cursors[0].range.location, 1)
    }

    func testMoveRightOnCaretAtEndStays() {
        let result = MultiCursorEngine.moveRight(
            cursors: [MultiCursor(range: NSRange(location: 5, length: 0))],
            primaryIndex: 0,
            in: "hello"
        )
        XCTAssertEqual(result.cursors[0].range.location, 5)
    }

    func testMoveWordRight() {
        let result = MultiCursorEngine.moveWordRight(
            cursors: [MultiCursor(range: NSRange(location: 0, length: 0))],
            primaryIndex: 0,
            in: "hello world"
        )
        XCTAssertEqual(result.cursors[0].range.location, 5)
    }

    func testMoveToLineEdges() {
        let text = "ab\ncd"
        let start = MultiCursorEngine.moveToLineStart(
            cursors: [MultiCursor(range: NSRange(location: 4, length: 0))],
            primaryIndex: 0,
            in: text
        )
        XCTAssertEqual(start.cursors[0].range.location, 3)
        let end = MultiCursorEngine.moveToLineEnd(
            cursors: [MultiCursor(range: NSRange(location: 0, length: 2))],
            primaryIndex: 0,
            in: text
        )
        XCTAssertEqual(end.cursors[0].range, NSRange(location: 2, length: 0))
    }

    func testDocumentEdgeMerges() {
        let result = MultiCursorEngine.moveToDocumentEdge(
            cursors: [
                MultiCursor(range: NSRange(location: 1, length: 0)),
                MultiCursor(range: NSRange(location: 4, length: 0))
            ],
            primaryIndex: 1,
            in: "hello",
            start: true
        )
        XCTAssertEqual(result.cursors.count, 1)
        XCTAssertEqual(result.cursors[0].range.location, 0)
    }

    func testPlacingCaretsKeepsPreferredX() {
        let result = MultiCursorEngine.placingCarets(
            [MultiCursor(range: NSRange(location: 0, length: 0), preferredX: 12)],
            primaryIndex: 0,
            at: [3],
            in: "hello",
            keepPreferredX: true
        )
        XCTAssertEqual(result.cursors[0].range.location, 3)
        XCTAssertEqual(result.cursors[0].preferredX, 12)
    }

    func testMoveToLineEndOnEmptyStringStaysAtZero() {
        let result = MultiCursorEngine.moveToLineEnd(
            cursors: [MultiCursor(range: NSRange(location: 0, length: 0))],
            primaryIndex: 0,
            in: ""
        )
        XCTAssertEqual(result.cursors, [MultiCursor(range: NSRange(location: 0, length: 0))])
        XCTAssertEqual(result.primaryIndex, 0)
    }

    func testBoxSelectsTheMiddleOfTwoLines() {
        let fragments = [
            MultiCursorFragment(usedRect: CGRect(x: 0, y: 0, width: 50, height: 10), contentRange: NSRange(location: 0, length: 5)),
            MultiCursorFragment(usedRect: CGRect(x: 0, y: 10, width: 40, height: 10), contentRange: NSRange(location: 6, length: 4))
        ]
        let box = CGRect(x: 10, y: 0, width: 15, height: 20)
        let ranges = MultiCursorEngine.rangesInBox(box, fragments: fragments) { x, fragment in
            let offset = Int((x / 10).rounded(.down))
            return fragment.contentRange.location + min(offset, fragment.contentRange.length)
        }
        XCTAssertEqual(ranges.count, 2)
        XCTAssertEqual(ranges[0].location, 1)
        XCTAssertGreaterThan(ranges[0].length, 0)
        XCTAssertEqual(ranges[1].location, 7)
    }

    func testBoxPastTheEndOfAShortLineIsACaret() {
        let fragments = [
            MultiCursorFragment(usedRect: CGRect(x: 0, y: 0, width: 10, height: 10), contentRange: NSRange(location: 0, length: 1)),
            MultiCursorFragment(usedRect: CGRect(x: 0, y: 10, width: 40, height: 10), contentRange: NSRange(location: 2, length: 4))
        ]
        let box = CGRect(x: 20, y: 0, width: 10, height: 20)
        let ranges = MultiCursorEngine.rangesInBox(box, fragments: fragments) { x, fragment in
            fragment.contentRange.location
        }
        XCTAssertEqual(ranges[0], NSRange(location: 1, length: 0))
    }

    func testTouchingFragmentRangesStaySeparateUntilNormalize() {
        // The engine merge is a separate call. rangesInBox returns one range per fragment
        // even when the character ranges meet. The controller runs them through normalized.
        let fragments = [
            MultiCursorFragment(usedRect: CGRect(x: 0, y: 0, width: 20, height: 10), contentRange: NSRange(location: 0, length: 2)),
            MultiCursorFragment(usedRect: CGRect(x: 0, y: 10, width: 20, height: 10), contentRange: NSRange(location: 2, length: 2))
        ]
        let box = CGRect(x: 0, y: 0, width: 20, height: 20)
        let ranges = MultiCursorEngine.rangesInBox(box, fragments: fragments) { x, fragment in
            x <= fragment.usedRect.minX ? fragment.contentRange.location : NSMaxRange(fragment.contentRange)
        }
        let cursors = ranges.map { MultiCursor(range: $0) }
        let merged = MultiCursorEngine.normalized(cursors, primaryIndex: 1, in: "abcd")
        XCTAssertEqual(merged.cursors.count, 1)
        XCTAssertEqual(merged.cursors[0].range, NSRange(location: 0, length: 4))
    }

    func testExtendWordRightSelectsTheNextWordAtEveryCaret() {
        let text = "one two\nalpha beta"
        let result = MultiCursorEngine.extendWordRight(
            cursors: [
                MultiCursor(range: NSRange(location: 0, length: 0)),
                MultiCursor(range: NSRange(location: 8, length: 0))
            ],
            primaryIndex: 1,
            in: text
        )
        XCTAssertEqual(result.cursors.map(\.range), [
            NSRange(location: 0, length: 3),
            NSRange(location: 8, length: 5)
        ])
        XCTAssertEqual(result.cursors.map(\.anchor), [0, 8])
    }

    func testExtendWordRightAgainGrowsFromTheSameAnchor() {
        let text = "one two\nalpha beta"
        let first = MultiCursorEngine.extendWordRight(
            cursors: [
                MultiCursor(range: NSRange(location: 0, length: 0)),
                MultiCursor(range: NSRange(location: 8, length: 0))
            ],
            primaryIndex: 1,
            in: text
        )
        let second = MultiCursorEngine.extendWordRight(
            cursors: first.cursors,
            primaryIndex: first.primaryIndex,
            in: text
        )
        XCTAssertEqual(second.cursors.map(\.range), [
            NSRange(location: 0, length: 7),
            NSRange(location: 8, length: 10)
        ])
        XCTAssertEqual(second.cursors.map(\.anchor), [0, 8])
    }

    func testExtendWordLeftKeepsTheAnchorAtTheOriginalCaret() {
        let result = MultiCursorEngine.extendWordLeft(
            cursors: [MultiCursor(range: NSRange(location: 11, length: 0))],
            primaryIndex: 0,
            in: "hello world"
        )
        XCTAssertEqual(result.cursors[0].range, NSRange(location: 6, length: 5))
        XCTAssertEqual(result.cursors[0].anchor, 11)
    }

    func testExtendLeftPastTheAnchorFlipsTheSelection() {
        let text = "abcdef"
        let right = MultiCursorEngine.extendRight(
            cursors: [MultiCursor(range: NSRange(location: 2, length: 0))],
            primaryIndex: 0,
            in: text
        )
        XCTAssertEqual(right.cursors[0].range, NSRange(location: 2, length: 1))
        let back = MultiCursorEngine.extendLeft(
            cursors: right.cursors,
            primaryIndex: 0,
            in: text
        )
        XCTAssertEqual(back.cursors[0].range, NSRange(location: 2, length: 0))
        let flipped = MultiCursorEngine.extendLeft(
            cursors: back.cursors,
            primaryIndex: 0,
            in: text
        )
        XCTAssertEqual(flipped.cursors[0].range, NSRange(location: 1, length: 1))
        XCTAssertEqual(flipped.cursors[0].anchor, 2)
    }

    func testExtendRightStopsBeforeTheLineBreak() {
        let across = MultiCursorEngine.extendWordRight(
            cursors: [MultiCursor(range: NSRange(location: 0, length: 0))],
            primaryIndex: 0,
            in: "ab\ncd"
        )
        XCTAssertEqual(across.cursors[0].range, NSRange(location: 0, length: 2))
        let onBreak = MultiCursorEngine.extendRight(
            cursors: [MultiCursor(range: NSRange(location: 2, length: 0))],
            primaryIndex: 0,
            in: "ab\ncd"
        )
        XCTAssertEqual(onBreak.cursors[0].range, NSRange(location: 2, length: 0))
    }

    func testExtendToLineEndSelectsTheRestOfEachLine() {
        let result = MultiCursorEngine.extendToLineEnd(
            cursors: [
                MultiCursor(range: NSRange(location: 0, length: 0)),
                MultiCursor(range: NSRange(location: 6, length: 0))
            ],
            primaryIndex: 1,
            in: "ab cd\nef"
        )
        XCTAssertEqual(result.cursors.map(\.range), [
            NSRange(location: 0, length: 5),
            NSRange(location: 6, length: 2)
        ])
    }
}
