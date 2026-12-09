# Multiple Cursors Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Markdown text view can hold several carets or disjoint selections, created by split-into-lines, command-click, or an option-drag rectangle, and plain typing edits all of them together.

**Architecture:** Pure range math lives in `MultiCursorEngine` and never touches AppKit. `MarkdownEditingController` owns the session, applies edits from the end of the document, and records one undo that restores both the text and the carets. `MarkdownTextView` draws the extra carets and selections, and routes the mouse and the keys. `EditingContext` and `TextEdit` stay single-range. Markdown commands drop the extra ranges and run on the primary caret.

**Tech Stack:** Swift 5.9, macOS 13, AppKit `NSTextView`, XCTest.

## Global Constraints

- Spec: `docs/superpowers/specs/2026-12-08-multiple-cursors-design.md`.
- macOS 13+, Swift 5.9. No new dependencies.
- `MarkdownEditingFeature.multipleCursors` defaults on.
- Shortcut for split-into-lines is Control-Shift-L. Shift-Command-L stays cycle list marker.
- While two or more ranges are active, Return inserts `"\n"`, Tab inserts a tab or `style.tabWidth` spaces when soft tabs are on, and typed characters are not paired.
- The rectangle follows pixels (line-fragment hit testing), not a character column.
- Shift-arrow drops the extra ranges. It does not extend every range.
- A session exists only when there are two or more ranges.
- Straight ASCII quotes in code, comments, tests, and commit messages. No Co-authored-by trailer.
- Commit subjects are under 60 characters. Use `@new` / `@fixed` / `@changed` / `@improved` / `@breaking` only on user-facing lines, with the subject of that line in `**bold**`. Engineering-only commits get a subject and a plain body, no @ label.

---

## File map

- Create `Sources/MarkdownEditing/Engine/MultiCursor.swift` — ranges, merge, split, insert, delete, horizontal move, box-to-ranges.
- Create `Tests/MarkdownEditingTests/MultiCursorTests.swift` — pure tests.
- Create `Tests/MarkdownEditingTests/MultiCursorControllerTests.swift` — text-view session, undo, keys.
- Create `Sources/MarkdownEditing/AppKit/MarkdownEditingController+MultiCursor.swift` — session, apply, undo, key policy.
- Modify `Sources/MarkdownEditing/MarkdownEditingFeature.swift` — the flag and its default.
- Modify `Sources/MarkdownEditing/AppKit/MarkdownEditingController.swift` — stored session fields, shortcut, clear-on-command.
- Modify `Sources/MarkdownEditing/AppKit/MarkdownTextView.swift` — draw, mouse, insert, commands.
- Modify `Demo/DemoPreferences.swift` — settings section.
- Modify `Demo/MarkdownEditingDemoApp.swift` — Markdown menu item.
- Modify `README.md` — shortcut row.

`preferredX` is view state. The engine stores it on `MultiCursor` and preserves it only when a function says so. Hit-testing stays in the text view.

---

### Task 1: Feature flag

**Files:**
- Modify: `Sources/MarkdownEditing/MarkdownEditingFeature.swift`
- Modify: `Demo/DemoPreferences.swift` (the Typing array in `demoSections`)
- Test: `Tests/MarkdownEditingTests/MultiCursorTests.swift`

**Interfaces:**
- Consumes: nothing
- Produces: `MarkdownEditingFeature.multipleCursors`, `defaultEnabled == true`

- [ ] **Step 1: Write the failing test**

Create `Tests/MarkdownEditingTests/MultiCursorTests.swift`:

```swift
import XCTest
@testable import MarkdownEditing

final class MultiCursorTests: XCTestCase {
    func testMultipleCursorsDefaultsOn() {
        XCTAssertTrue(MarkdownEditingFeature.multipleCursors.defaultEnabled)
    }
}
```

- [ ] **Step 2: Run the test and confirm it fails to compile**

Run: `swift test --filter testMultipleCursorsDefaultsOn`

Expected: compile error, `multipleCursors` is not a case.

- [ ] **Step 3: Add the flag**

In `MarkdownEditingFeature`, under the `// Typing` cases, after `tableRowContinuation`:

```swift
case multipleCursors
```

In `defaultEnabled`, add `.multipleCursors` to the `return true` list (the group that contains `.characterPairing`).

In `Demo/DemoPreferences.swift`, add `.multipleCursors` as the first item of the `"Typing"` array inside `demoSections`.

- [ ] **Step 4: Run the test**

Run: `swift test --filter testMultipleCursorsDefaultsOn`

Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/MarkdownEditing/MarkdownEditingFeature.swift Demo/DemoPreferences.swift Tests/MarkdownEditingTests/MultiCursorTests.swift
git commit -m "$(cat <<'EOF'
Add a multiple-cursors feature flag

Defaults on. The demo Typing section lists it. No editing behavior yet.

EOF
)"
```

---

### Task 2: Normalize and merge

**Files:**
- Create: `Sources/MarkdownEditing/Engine/MultiCursor.swift`
- Modify: `Tests/MarkdownEditingTests/MultiCursorTests.swift`

**Interfaces:**
- Consumes: `MarkdownEditingFeature.multipleCursors` is unrelated; this task is pure
- Produces:

```swift
public struct MultiCursor: Equatable, Sendable {
    public var range: NSRange
    public var preferredX: CGFloat?
    public init(range: NSRange, preferredX: CGFloat? = nil)
}

public enum MultiCursorEngine {
    public static func normalized(
        _ cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String
    ) -> (cursors: [MultiCursor], primaryIndex: Int)

    /// Trims a range so it does not cover a line-break character.
    /// A caret may sit on the break's index (the position before it).
    public static func withoutLineBreak(_ range: NSRange, in text: String) -> [NSRange]
}
```

- [ ] **Step 1: Write the failing tests**

Append to `MultiCursorTests`:

```swift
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
```

- [ ] **Step 2: Run the tests and confirm they fail to compile**

Run: `swift test --filter MultiCursorTests`

Expected: `MultiCursorEngine` is undefined.

- [ ] **Step 3: Implement normalize**

Create `Sources/MarkdownEditing/Engine/MultiCursor.swift` with the types above and:

```swift
import Foundation

public struct MultiCursor: Equatable, Sendable {
    public var range: NSRange
    public var preferredX: CGFloat?

    public init(range: NSRange, preferredX: CGFloat? = nil) {
        self.range = range
        self.preferredX = preferredX
    }
}

public enum MultiCursorEngine {
    public static func normalized(
        _ cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String
    ) -> (cursors: [MultiCursor], primaryIndex: Int) {
        let ns = text as NSString
        let length = ns.length
        struct Tagged {
            var cursor: MultiCursor
            var sources: Set<Int>
        }
        var tagged: [Tagged] = []
        for (index, cursor) in cursors.enumerated() {
            var range = cursor.range
            if range.location < 0 { range.location = 0 }
            if range.location > length { range.location = length }
            if NSMaxRange(range) > length { range.length = length - range.location }
            let pieces = withoutLineBreak(range, in: text)
            for piece in pieces {
                tagged.append(Tagged(
                    cursor: MultiCursor(range: piece, preferredX: cursor.preferredX),
                    sources: [index]
                ))
            }
        }
        tagged.sort { $0.cursor.range.location < $1.cursor.range.location }
        var merged: [Tagged] = []
        for item in tagged {
            guard let last = merged.last else {
                merged.append(item)
                continue
            }
            let lastEnd = NSMaxRange(last.cursor.range)
            if item.cursor.range.location <= lastEnd {
                let end = max(lastEnd, NSMaxRange(item.cursor.range))
                var combined = last
                combined.cursor.range = NSRange(location: last.cursor.range.location, length: end - last.cursor.range.location)
                combined.sources.formUnion(item.sources)
                let primaryInIncoming = item.sources.contains(primaryIndex)
                let primaryInLast = last.sources.contains(primaryIndex)
                if primaryInIncoming {
                    combined.cursor.preferredX = item.cursor.preferredX ?? last.cursor.preferredX
                } else if !primaryInLast {
                    combined.cursor.preferredX = last.cursor.preferredX ?? item.cursor.preferredX
                }
                merged[merged.count - 1] = combined
            } else {
                merged.append(item)
            }
        }
        let cursors = merged.map(\.cursor)
        let primary = merged.firstIndex { $0.sources.contains(primaryIndex) } ?? 0
        if cursors.isEmpty {
            return ([MultiCursor(range: NSRange(location: min(max(0, primaryIndex), length), length: 0))], 0)
        }
        return (cursors, min(primary, cursors.count - 1))
    }

    public static func withoutLineBreak(_ range: NSRange, in text: String) -> [NSRange] {
        let ns = text as NSString
        let length = ns.length
        var loc = min(max(0, range.location), length)
        let end = min(max(loc, NSMaxRange(range)), length)
        if range.length == 0 {
            return [NSRange(location: loc, length: 0)]
        }
        var pieces: [NSRange] = []
        while loc < end {
            let line = ns.lineRange(for: NSRange(location: loc, length: 0))
            let content = contentRange(of: line, in: ns)
            let pieceEnd = min(end, NSMaxRange(content))
            let pieceStart = max(loc, content.location)
            if pieceStart < pieceEnd {
                pieces.append(NSRange(location: pieceStart, length: pieceEnd - pieceStart))
            } else if content.length == 0, loc <= content.location, end > content.location {
                pieces.append(NSRange(location: content.location, length: 0))
            }
            let next = NSMaxRange(line)
            if next <= loc { break }
            loc = next
        }
        return pieces.isEmpty ? [NSRange(location: min(range.location, length), length: 0)] : pieces
    }

    static func contentRange(of line: NSRange, in ns: NSString) -> NSRange {
        var end = NSMaxRange(line)
        while end > line.location {
            let ch = ns.character(at: end - 1)
            if ch == 0x0A || ch == 0x0D {
                end -= 1
            } else {
                break
            }
        }
        return NSRange(location: line.location, length: end - line.location)
    }
}
```

Empty input to `normalized` returns one caret. Callers that want "no session" check `count >= 2` and never call `normalized` with an empty list except as a safety net. `primaryIndex` on an empty list is not a character index; the safety net uses 0. Do not pass an empty list from the controller.

- [ ] **Step 4: Run the tests**

Run: `swift test --filter MultiCursorTests`

Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/MarkdownEditing/Engine/MultiCursor.swift Tests/MarkdownEditingTests/MultiCursorTests.swift
git commit -m "$(cat <<'EOF'
Merge overlapping multi-cursor ranges

Sorts ranges, joins ones that touch, and splits a range that covers a line break.

EOF
)"
```

---

### Task 3: Split a selection into line carets

**Files:**
- Modify: `Sources/MarkdownEditing/Engine/MultiCursor.swift`
- Modify: `Tests/MarkdownEditingTests/MultiCursorTests.swift`

**Interfaces:**
- Consumes: `MultiCursor`, `withoutLineBreak`, `contentRange(of:in:)`
- Produces:

```swift
extension MultiCursorEngine {
    /// One caret per logical line overlapped by `selection`.
    /// A zero-length selection returns that caret.
    /// A line the selection only ends on (end == line start) is omitted.
    public static func splitIntoLines(_ selection: NSRange, in text: String) -> [NSRange]
}
```

- [ ] **Step 1: Write the failing tests**

```swift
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
```

- [ ] **Step 2: Run the tests**

Run: `swift test --filter testSplit`

Expected: FAIL to compile, `splitIntoLines` is missing.

- [ ] **Step 3: Implement split**

Add to `MultiCursorEngine`:

```swift
public static func splitIntoLines(_ selection: NSRange, in text: String) -> [NSRange] {
    let ns = text as NSString
    let length = ns.length
    let loc = min(max(0, selection.location), length)
    let end = min(max(loc, NSMaxRange(selection)), length)
    if selection.length == 0 || loc == end {
        return [NSRange(location: loc, length: 0)]
    }
    var carets: [NSRange] = []
    var cursor = loc
    while cursor < end {
        let line = ns.lineRange(for: NSRange(location: cursor, length: 0))
        let lineEnd = NSMaxRange(line)
        let content = contentRange(of: line, in: ns)
        let overlapStart = max(loc, content.location)
        let overlapEnd = min(end, NSMaxRange(content))
        if overlapStart < overlapEnd {
            carets.append(NSRange(location: overlapEnd, length: 0))
        } else if loc < lineEnd, end > content.location, NSMaxRange(content) <= end, loc <= NSMaxRange(content) {
            // Overlaps this line only in the line break, or the line is empty.
            carets.append(NSRange(location: NSMaxRange(content), length: 0))
        }
        if lineEnd <= cursor { break }
        cursor = lineEnd
    }
    return carets.isEmpty ? [NSRange(location: loc, length: 0)] : carets
}
```

The empty-line case uses the second branch: content length is 0, `overlapStart < overlapEnd` is false, and the caret is `content.location`.

- [ ] **Step 4: Run the tests**

Run: `swift test --filter testSplit`

Expected: PASS. If `testSplitEmptyLine` or `testSplitOfOnlyTheLineBreak` fails, adjust only the second-branch condition until those two expected arrays pass, without changing the other four tests.

- [ ] **Step 5: Commit**

```bash
git add Sources/MarkdownEditing/Engine/MultiCursor.swift Tests/MarkdownEditingTests/MultiCursorTests.swift
git commit -m "$(cat <<'EOF'
Split a selection into one caret per line

Carets sit at the right edge of the selection on each logical line.

EOF
)"
```

---

### Task 4: Insert and delete

**Files:**
- Modify: `Sources/MarkdownEditing/Engine/MultiCursor.swift`
- Modify: `Tests/MarkdownEditingTests/MultiCursorTests.swift`

**Interfaces:**
- Consumes: `normalized`, `MultiCursor`
- Produces:

```swift
public struct MultiCursorChange: Equatable, Sendable {
    public var replacements: [Replacement] // highest location first
    public var cursors: [MultiCursor]
    public var primaryIndex: Int
    public struct Replacement: Equatable, Sendable {
        public var range: NSRange
        public var text: String
    }
}

extension MultiCursorEngine {
    public static func inserting(
        _ string: String,
        cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String
    ) -> MultiCursorChange

    public static func deletingBackward(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> MultiCursorChange
    public static func deletingForward(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> MultiCursorChange
    public static func deletingWordBackward(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> MultiCursorChange
    public static func deletingWordForward(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> MultiCursorChange
}
```

Insert and delete clear `preferredX`. A non-zero range is replaced by the insert string, or removed by Backspace / Forward Delete. A caret deletes one extended grapheme cluster, or through the neighboring word. Words come from `String.enumerateSubstrings` with `.byWords`. Backward word delete removes from the start of the previous (or current) word through the caret, including the gap. Forward word delete removes from the caret through the end of the next (or current) word.

- [ ] **Step 1: Write the failing tests**

```swift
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
    let caret = (text as NSString).length // after the emoji's two UTF-16 units plus B? place before B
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

func testDeleteForwardAtEndIsNoOp() {
    let cursors = [MultiCursor(range: NSRange(location: 5, length: 0))]
    let change = MultiCursorEngine.deletingForward(cursors: cursors, primaryIndex: 0, in: "hello")
    XCTAssertTrue(change.replacements.isEmpty)
    XCTAssertEqual(change.cursors[0].range.location, 5)
}
```

- [ ] **Step 2: Run the tests**

Run: `swift test --filter 'testInsert|testDelete'`

Expected: FAIL to compile.

- [ ] **Step 3: Implement insert and delete**

Add to `MultiCursor.swift`:

```swift
public struct MultiCursorChange: Equatable, Sendable {
    public var replacements: [Replacement]
    public var cursors: [MultiCursor]
    public var primaryIndex: Int

    public struct Replacement: Equatable, Sendable {
        public var range: NSRange
        public var text: String
        public init(range: NSRange, text: String) {
            self.range = range
            self.text = text
        }
    }
}
```

Add the methods to `MultiCursorEngine`. Replacement ranges stay in the original string, and the controller applies them from the highest location. Result carets are in the edited string: walk the cursors from low to high and add the running delta of earlier replacements (`new UTF-16 length - old length`) to each later caret. Inserting `"X"` at 0 and at 5 in `"ab\ncd"` leaves carets at 1 and 7, not 1 and 6. Sort `replacements` by descending location before returning. A nil edit is a no-op, but that caret still shifts by the running delta.

```swift
public static func inserting(
    _ string: String,
    cursors: [MultiCursor],
    primaryIndex: Int,
    in text: String
) -> MultiCursorChange {
    let delta = (string as NSString).length
    return replacing(cursors, primaryIndex: primaryIndex, in: text) { cursor in
        (cursor.range, string, cursor.range.location + delta)
    }
}

public static func deletingBackward(
    cursors: [MultiCursor],
    primaryIndex: Int,
    in text: String
) -> MultiCursorChange {
    let ns = text as NSString
    return replacing(cursors, primaryIndex: primaryIndex, in: text) { cursor in
        if cursor.range.length > 0 {
            return (cursor.range, "", cursor.range.location)
        }
        let loc = cursor.range.location
        guard loc > 0 else { return nil }
        let cluster = ns.rangeOfComposedCharacterSequence(at: loc - 1)
        return (cluster, "", cluster.location)
    }
}

public static func deletingForward(
    cursors: [MultiCursor],
    primaryIndex: Int,
    in text: String
) -> MultiCursorChange {
    let ns = text as NSString
    return replacing(cursors, primaryIndex: primaryIndex, in: text) { cursor in
        if cursor.range.length > 0 {
            return (cursor.range, "", cursor.range.location)
        }
        let loc = cursor.range.location
        guard loc < ns.length else { return nil }
        let cluster = ns.rangeOfComposedCharacterSequence(at: loc)
        return (cluster, "", loc)
    }
}

public static func deletingWordBackward(
    cursors: [MultiCursor],
    primaryIndex: Int,
    in text: String
) -> MultiCursorChange {
    return replacing(cursors, primaryIndex: primaryIndex, in: text) { cursor in
        if cursor.range.length > 0 {
            return (cursor.range, "", cursor.range.location)
        }
        let loc = cursor.range.location
        guard let start = wordDeleteStart(before: loc, in: text), start < loc else { return nil }
        return (NSRange(location: start, length: loc - start), "", start)
    }
}

public static func deletingWordForward(
    cursors: [MultiCursor],
    primaryIndex: Int,
    in text: String
) -> MultiCursorChange {
    return replacing(cursors, primaryIndex: primaryIndex, in: text) { cursor in
        if cursor.range.length > 0 {
            return (cursor.range, "", cursor.range.location)
        }
        let loc = cursor.range.location
        guard let end = wordDeleteEnd(after: loc, in: text), end > loc else { return nil }
        return (NSRange(location: loc, length: end - loc), "", loc)
    }
}

private static func replacing(
    _ cursors: [MultiCursor],
    primaryIndex: Int,
    in text: String,
    edit: (MultiCursor) -> (NSRange, String, Int)?
) -> MultiCursorChange {
    let order = cursors.enumerated().sorted { $0.element.range.location < $1.element.range.location }
    var replacements: [MultiCursorChange.Replacement] = []
    var next: [MultiCursor] = Array(repeating: MultiCursor(range: .init()), count: cursors.count)
    var runningDelta = 0
    for (index, cursor) in order {
        if let (range, string, caret) = edit(cursor), range.length > 0 || !string.isEmpty {
            replacements.append(.init(range: range, text: string))
            next[index] = MultiCursor(range: NSRange(location: caret + runningDelta, length: 0))
            runningDelta += (string as NSString).length - range.length
        } else {
            next[index] = MultiCursor(range: NSRange(location: cursor.range.location + runningDelta, length: 0))
        }
    }
    replacements.sort { $0.range.location > $1.range.location }
    let normalized = normalized(next, primaryIndex: primaryIndex, in: textAfter(replacements, appliedTo: text))
    return MultiCursorChange(
        replacements: replacements,
        cursors: normalized.cursors,
        primaryIndex: normalized.primaryIndex
    )
}

private static func textAfter(
    _ replacements: [MultiCursorChange.Replacement],
    appliedTo text: String
) -> String {
    let ns = NSMutableString(string: text)
    for replacement in replacements.sorted(by: { $0.range.location > $1.range.location }) {
        guard replacement.range.location >= 0, NSMaxRange(replacement.range) <= ns.length else { continue }
        ns.replaceCharacters(in: replacement.range, with: replacement.text)
    }
    return ns as String
}

static func wordRanges(in text: String) -> [NSRange] {
    var ranges: [NSRange] = []
    text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: [.byWords]) { _, range, _, _ in
        let start = text.utf16.distance(from: text.utf16.startIndex, to: range.lowerBound)
        let end = text.utf16.distance(from: text.utf16.startIndex, to: range.upperBound)
        ranges.append(NSRange(location: start, length: max(0, end - start)))
    }
    return ranges
}

static func wordDeleteStart(before location: Int, in text: String) -> Int? {
    let words = wordRanges(in: text)
    if let inside = words.last(where: { $0.location < location && NSMaxRange($0) >= location && location > $0.location }) {
        return inside.location
    }
    return words.last(where: { NSMaxRange($0) <= location })?.location
}

static func wordDeleteEnd(after location: Int, in text: String) -> Int? {
    let words = wordRanges(in: text)
    if let inside = words.first(where: { $0.location <= location && NSMaxRange($0) > location }) {
        return NSMaxRange(inside)
    }
    return words.first(where: { $0.location >= location }).map(NSMaxRange.init)
}
```

`String.Index` distance in the `utf16` view matches `NSString.length`.

- [ ] **Step 4: Run the tests**

Run: `swift test --filter 'testInsert|testDelete'`

Expected: PASS. Then run `swift test --filter MultiCursorTests` and expect PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/MarkdownEditing/Engine/MultiCursor.swift Tests/MarkdownEditingTests/MultiCursorTests.swift
git commit -m "$(cat <<'EOF'
Insert and delete at several ranges

Edits apply from the end of the document. Word deletes follow Unicode word boundaries.

EOF
)"
```

---

### Task 5: Horizontal movement

**Files:**
- Modify: `Sources/MarkdownEditing/Engine/MultiCursor.swift`
- Modify: `Tests/MarkdownEditingTests/MultiCursorTests.swift`

**Interfaces:**
- Consumes: `normalized`, `contentRange`, `wordRanges`
- Produces:

```swift
extension MultiCursorEngine {
    public static func moveLeft(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int)
    public static func moveRight(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int)
    public static func moveWordLeft(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int)
    public static func moveWordRight(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int)
    public static func moveToLineStart(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int)
    public static func moveToLineEnd(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int)
    public static func moveToDocumentEdge(cursors: [MultiCursor], primaryIndex: Int, in text: String, start: Bool) -> (cursors: [MultiCursor], primaryIndex: Int)
    /// `destinations` aligns with `cursors` before sorting. `keepPreferredX` copies each source caret's x onto its destination.
    public static func placingCarets(
        _ cursors: [MultiCursor],
        primaryIndex: Int,
        at destinations: [Int],
        in text: String,
        keepPreferredX: Bool
    ) -> (cursors: [MultiCursor], primaryIndex: Int)
}
```

Left on a non-zero range collapses to its start and does not move further. Right collapses to its end. A caret moves one grapheme, or one word. Line start and line end always go to the content edges (a wide range jumps there in one press). Document start and document end put every caret at 0 or at the string length, then merge.

- [ ] **Step 1: Write the failing tests**

```swift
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
```

- [ ] **Step 2: Run the tests**

Run: `swift test --filter 'testMove|testDocument|testPlacing'`

Expected: FAIL to compile.

- [ ] **Step 3: Implement movement**

```swift
public static func moveLeft(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int) {
    step(cursors, primaryIndex: primaryIndex, in: text, edge: .start) { loc, ns in
        guard loc > 0 else { return loc }
        return ns.rangeOfComposedCharacterSequence(at: loc - 1).location
    }
}

public static func moveRight(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int) {
    step(cursors, primaryIndex: primaryIndex, in: text, edge: .end) { loc, ns in
        guard loc < ns.length else { return loc }
        return NSMaxRange(ns.rangeOfComposedCharacterSequence(at: loc))
    }
}

public static func moveWordLeft(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int) {
    step(cursors, primaryIndex: primaryIndex, in: text, edge: .start) { loc, _ in
        wordDeleteStart(before: loc, in: text) ?? loc
    }
}

public static func moveWordRight(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int) {
    step(cursors, primaryIndex: primaryIndex, in: text, edge: .end) { loc, _ in
        wordDeleteEnd(after: loc, in: text) ?? loc
    }
}

public static func moveToLineStart(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int) {
    let ns = text as NSString
    let destinations = cursors.map { cursor -> Int in
        let line = ns.lineRange(for: NSRange(location: min(cursor.range.location, ns.length), length: 0))
        return contentRange(of: line, in: ns).location
    }
    return placingCarets(cursors, primaryIndex: primaryIndex, at: destinations, in: text, keepPreferredX: false)
}

public static func moveToLineEnd(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int) {
    let ns = text as NSString
    let destinations = cursors.map { cursor -> Int in
        let probe = min(NSMaxRange(cursor.range), ns.length)
        let line = ns.lineRange(for: NSRange(location: min(probe, max(0, ns.length == 0 ? 0 : ns.length - 1)), length: 0))
        return NSMaxRange(contentRange(of: line, in: ns))
    }
    return placingCarets(cursors, primaryIndex: primaryIndex, at: destinations, in: text, keepPreferredX: false)
}

public static func moveToDocumentEdge(
    cursors: [MultiCursor],
    primaryIndex: Int,
    in text: String,
    start: Bool
) -> (cursors: [MultiCursor], primaryIndex: Int) {
    let dest = start ? 0 : (text as NSString).length
    return placingCarets(
        cursors,
        primaryIndex: primaryIndex,
        at: Array(repeating: dest, count: cursors.count),
        in: text,
        keepPreferredX: false
    )
}

public static func placingCarets(
    _ cursors: [MultiCursor],
    primaryIndex: Int,
    at destinations: [Int],
    in text: String,
    keepPreferredX: Bool
) -> (cursors: [MultiCursor], primaryIndex: Int) {
    let length = (text as NSString).length
    let next = zip(cursors, destinations).map { cursor, dest in
        let loc = min(max(0, dest), length)
        return MultiCursor(range: NSRange(location: loc, length: 0), preferredX: keepPreferredX ? cursor.preferredX : nil)
    }
    return normalized(next, primaryIndex: primaryIndex, in: text)
}

private enum CollapseEdge { case start, end }

private static func step(
    _ cursors: [MultiCursor],
    primaryIndex: Int,
    in text: String,
    edge: CollapseEdge,
    advance: (Int, NSString) -> Int
) -> (cursors: [MultiCursor], primaryIndex: Int) {
    let ns = text as NSString
    let next = cursors.map { cursor -> MultiCursor in
        if cursor.range.length > 0 {
            let loc = edge == .start ? cursor.range.location : NSMaxRange(cursor.range)
            return MultiCursor(range: NSRange(location: loc, length: 0))
        }
        let loc = advance(cursor.range.location, ns)
        return MultiCursor(range: NSRange(location: loc, length: 0))
    }
    return normalized(next, primaryIndex: primaryIndex, in: text)
}
```

`moveToLineEnd` on an empty string: `ns.length == 0`, probe is 0, `lineRange` of `{0,0}` is `{0,0}`, content end is 0. Guard `ns.length == 0` and return a caret at 0 before calling `character(at:)`.

- [ ] **Step 4: Run the tests**

Run: `swift test --filter MultiCursorTests`

Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/MarkdownEditing/Engine/MultiCursor.swift Tests/MarkdownEditingTests/MultiCursorTests.swift
git commit -m "$(cat <<'EOF'
Move multi-cursor carets horizontally

Left and right collapse a selection to its edge. Carets step by grapheme or word.

EOF
)"
```

---

### Task 6: Rectangle from line fragments

**Files:**
- Modify: `Sources/MarkdownEditing/Engine/MultiCursor.swift`
- Modify: `Tests/MarkdownEditingTests/MultiCursorTests.swift`

**Interfaces:**
- Consumes: `normalized` is not required inside this function; the controller normalizes the result
- Produces:

```swift
public struct MultiCursorFragment: Equatable, Sendable {
    public var usedRect: CGRect
    public var contentRange: NSRange
    public init(usedRect: CGRect, contentRange: NSRange)
}

extension MultiCursorEngine {
    /// `insertionIndex` returns the UTF-16 insertion index for an x in that fragment.
    /// Fragments must already be top-to-bottom.
    public static func rangesInBox(
        _ box: CGRect,
        fragments: [MultiCursorFragment],
        insertionIndex: (CGFloat, MultiCursorFragment) -> Int
    ) -> [NSRange]
}
```

Rules:

- Skip a fragment whose `usedRect` does not overlap the box vertically.
- If `box.minX >= usedRect.maxX`, the range is a caret at `NSMaxRange(contentRange)`.
- If `box.maxX <= usedRect.minX`, the range is a caret at `contentRange.location`.
- Otherwise ask `insertionIndex` for the x values clamped into `usedRect`, and form a range. Equal indexes are a caret.
- Do not include indexes outside `contentRange`.

- [ ] **Step 1: Write the failing tests**

```swift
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
```

- [ ] **Step 2: Run the tests**

Run: `swift test --filter testBox`

Expected: FAIL to compile.

- [ ] **Step 3: Implement `rangesInBox`**

```swift
public struct MultiCursorFragment: Equatable, Sendable {
    public var usedRect: CGRect
    public var contentRange: NSRange
    public init(usedRect: CGRect, contentRange: NSRange) {
        self.usedRect = usedRect
        self.contentRange = contentRange
    }
}

public static func rangesInBox(
    _ box: CGRect,
    fragments: [MultiCursorFragment],
    insertionIndex: (CGFloat, MultiCursorFragment) -> Int
) -> [NSRange] {
    var ranges: [NSRange] = []
    for fragment in fragments {
        let used = fragment.usedRect
        if used.maxY < box.minY || used.minY > box.maxY { continue }
        let content = fragment.contentRange
        if box.minX >= used.maxX {
            ranges.append(NSRange(location: NSMaxRange(content), length: 0))
            continue
        }
        if box.maxX <= used.minX {
            ranges.append(NSRange(location: content.location, length: 0))
            continue
        }
        let leftX = min(max(box.minX, used.minX), used.maxX)
        let rightX = min(max(box.maxX, used.minX), used.maxX)
        var start = insertionIndex(leftX, fragment)
        var end = insertionIndex(rightX, fragment)
        if end < start { swap(&start, &end) }
        start = min(max(start, content.location), NSMaxRange(content))
        end = min(max(end, content.location), NSMaxRange(content))
        ranges.append(NSRange(location: start, length: end - start))
    }
    return ranges
}
```

- [ ] **Step 4: Run the tests**

Run: `swift test --filter MultiCursorTests`

Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/MarkdownEditing/Engine/MultiCursor.swift Tests/MarkdownEditingTests/MultiCursorTests.swift
git commit -m "$(cat <<'EOF'
Turn a dragged box into per-line ranges

A fragment the box misses horizontally becomes a caret. Touching ranges merge later.

EOF
)"
```

---

### Task 7: Controller session, apply, and undo

**Files:**
- Modify: `Sources/MarkdownEditing/AppKit/MarkdownEditingController.swift` (stored properties only)
- Create: `Sources/MarkdownEditing/AppKit/MarkdownEditingController+MultiCursor.swift`
- Create: `Tests/MarkdownEditingTests/MultiCursorControllerTests.swift`

**Interfaces:**
- Consumes: every `MultiCursorEngine` function from Tasks 2–6, `enabled(_:)`, `context()`, `textView`
- Produces these public methods on `MarkdownEditingController`:

```swift
public var multiCursorRanges: [NSRange] { get }          // empty when fewer than 2
public var multiCursorPrimaryIndex: Int { get }
public func splitSelectionIntoLines() -> Bool
public func handleMultiCursorInsert(_ text: String) -> Bool
public func handleMultiCursorNewline() -> Bool
public func handleMultiCursorTab() -> Bool
public func handleMultiCursorDeleteBackward() -> Bool
public func handleMultiCursorDeleteForward() -> Bool
public func handleMultiCursorDeleteWord(forward: Bool) -> Bool
public func handleMultiCursorMove(_ selector: Selector) -> Bool
public func handleMultiCursorPaste(_ string: String) -> Bool
public func toggleMultiCursor(at utf16Index: Int) -> Bool
public func setRectangularRanges(_ ranges: [NSRange], primaryIndex: Int)
public func clearMultiCursor()
public func multiCursorIsActive() -> Bool
```

`handleMultiCursorMove` returns false for selectors it does not own, without clearing. Clearing is Task 8.

Vertical move selectors (`moveUp:` and `moveDown:`) are handled here. For each cursor, collapse to `NSMaxRange(range)`, read `preferredX` or the insertion-point rect's `minX`, then call `placingCarets` with `keepPreferredX: true` at the index one visual line away. Use `layoutManager.lineFragmentRect(forGlyphAt:effectiveRange:)` and `characterIndex(for:in:fractionOfDistanceBetweenInsertionPoints:)`. Clamp the landing index so it is not past that fragment's line break (`withoutLineBreak`).

Undo: one group restores the text and the carets. Use a class box captured by the undo closure:

```swift
final class MultiCursorBurst {
    let beforeText: String
    let beforeCursors: [MultiCursor]
    let beforePrimary: Int
    var afterText: String
    var afterCursors: [MultiCursor]
    var afterPrimary: Int
}
```

On the first insert of a burst, `breakUndoCoalescing()`, `beginUndoGrouping()`, and `registerUndo` once. Later inserts in the burst only update `afterText` / `afterCursors` / `afterPrimary`. The text edits go through `textStorage.replaceCharacters` so they do not register their own undos. Preflight every range with `shouldChangeText(in:replacementString:)`. If any returns false, apply nothing. Then call `didChangeText()` once. A delete, a paste, a move, a split, a rectangular replace, or `clearMultiCursor()` ends the group. The undo handler writes `beforeText` over the whole document and installs `beforeCursors`, then registers a redo that writes `afterText` and installs `afterCursors`. Read `after*` from the box at undo time so a coalesced word restores the whole word.

`install` sets `updatingMultiCursor = true`, assigns the arrays, and `setSelectedRange` to the primary range (clamped to the current string). Selection changes made while that flag is true must not clear the session.

Properties on the controller, internal, next to `selectionStack`:

```swift
var multiCursor: [MultiCursor] = []
var multiCursorPrimary: Int = 0
var updatingMultiCursor = false
var multiCursorBurst: MultiCursorBurst?
```

`MultiCursorBurst` is file-private inside the extension file. The properties cannot be `private` if the methods live in another file.

- [ ] **Step 1: Write the failing controller tests**

`Tests/MarkdownEditingTests/MultiCursorControllerTests.swift`:

```swift
import AppKit
import XCTest
@testable import MarkdownEditing

@MainActor
final class MultiCursorHarness {
    let window: NSWindow
    let textView: MarkdownTextView
    var controller: MarkdownEditingController { textView.markdownController }

    init(_ text: String) {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        textView = MarkdownTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 320))
        textView.string = text
        textView.allowsUndo = true
        window.contentView = textView
    }
}

@MainActor
final class MultiCursorControllerTests: XCTestCase {
    func testSplitThenInsertEditsEveryLine() {
        let harness = MultiCursorHarness("alpha\nbeta")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        XCTAssertTrue(harness.controller.splitSelectionIntoLines())
        XCTAssertEqual(harness.controller.multiCursorRanges.map(\.location), [5, 10])
        XCTAssertTrue(harness.controller.handleMultiCursorInsert("-"))
        XCTAssertEqual(harness.textView.string, "alpha-\nbeta-")
        XCTAssertEqual(harness.textView.selectedRange().location, 11)
    }

    func testUndoRestoresTextAndCarets() {
        let harness = MultiCursorHarness("alpha\nbeta")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        XCTAssertTrue(harness.controller.splitSelectionIntoLines())
        XCTAssertTrue(harness.controller.handleMultiCursorInsert("-"))
        harness.textView.undoManager?.undo()
        XCTAssertEqual(harness.textView.string, "alpha\nbeta")
        XCTAssertEqual(harness.controller.multiCursorRanges.map(\.location), [5, 10])
    }

    func testSecondInsertCoalescesIntoOneUndo() {
        let harness = MultiCursorHarness("alpha\nbeta")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        _ = harness.controller.splitSelectionIntoLines()
        _ = harness.controller.handleMultiCursorInsert("X")
        _ = harness.controller.handleMultiCursorInsert("Y")
        harness.textView.undoManager?.undo()
        XCTAssertEqual(harness.textView.string, "alpha\nbeta")
    }

    func testFlagOffRefusesSplit() {
        let harness = MultiCursorHarness("alpha\nbeta")
        harness.controller.configuration.set(.multipleCursors, enabled: false)
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        XCTAssertFalse(harness.controller.splitSelectionIntoLines())
        XCTAssertTrue(harness.controller.multiCursorRanges.isEmpty)
    }
}
```

- [ ] **Step 2: Run the tests**

Run: `swift test --filter MultiCursorControllerTests`

Expected: FAIL to compile, the methods are missing.

- [ ] **Step 3: Implement the session**

Add the four stored properties to `MarkdownEditingController`.

In `handleKeyDown`, before the `⇧⌘L` list-cycle check, add:

```swift
if flags.contains(.control), flags.contains(.shift),
   !flags.contains(.command), !flags.contains(.option),
   key.lowercased() == "l" {
    return splitSelectionIntoLines()
}
```

Create the extension file. Behavior to implement, matching the tests:

- `multiCursorIsActive()` is `enabled(.multipleCursors) && multiCursor.count >= 2`.
- `splitSelectionIntoLines` returns false when the flag is off or there is no text view. It splits `selectedRange` when the session is empty, or every session range when it is active. It runs the pieces through `normalized`. If fewer than two carets remain, it clears the session and selects that caret. Otherwise it installs them and sets `preferredX` from each caret's `layoutManager.insertionPointRect(forGlyphAt:in:).minX` when a layout manager exists.
- `handleMultiCursorInsert` returns false when the session is inactive. It calls `inserting` and `apply`.
- `apply` preflights `shouldChangeText`, edits `textStorage` from the highest range, installs the new cursors, calls `didChangeText()`. Inserts pass `coalesce: true`. The burst's `afterText` is `textView.string` after the edit.
- Undo uses the box described above. End the group when `coalesce` is false. Inserts leave it open.
- `clearMultiCursor` ends the burst, empties the array, and does not change `selectedRange`.

Vertical move, paste, delete, and the other handlers can return false in this task except `handleMultiCursorInsert` and `splitSelectionIntoLines`, which the tests call. Give the other methods real bodies now so Task 8 does not rewrite them. Use the engine functions. Tab string is `"\t"` unless `enabled(.softTabs)`, in which case it is `String(repeating: " ", count: max(1, context()?.style.tabWidth ?? 4))`.

`handleMultiCursorMove` switches on `NSStringFromSelector`:

| Selector | Engine call |
| --- | --- |
| `moveLeft:` | `moveLeft` |
| `moveRight:` | `moveRight` |
| `moveWordLeft:`, `moveWordBackward:` | `moveWordLeft` |
| `moveWordRight:`, `moveWordForward:` | `moveWordRight` |
| `moveToBeginningOfLine:`, `moveToLeftEndOfLine:` | `moveToLineStart` |
| `moveToEndOfLine:`, `moveToRightEndOfLine:` | `moveToLineEnd` |
| `moveToBeginningOfDocument:` | `moveToDocumentEdge(start: true)` |
| `moveToEndOfDocument:` | `moveToDocumentEdge(start: false)` |
| `moveUp:`, `moveDown:` | visual line, `keepPreferredX: true` |

Movement closes the insert burst, then `install` with no text change. Unknown selectors return false.

`toggleMultiCursor(at:)` with an inactive session keeps the current `selectedRange` as one entry and adds a caret at the index, then normalizes. If the session is active and the index lies inside a range or equals a caret, that entry is removed. The new caret becomes primary. Removal of the primary promotes the nearest remaining entry; ties go to the later one. Fewer than two entries clears the session and selects the survivor.

`setRectangularRanges` replaces the session. One range clears it and selects that range. Zero ranges clear it.

- [ ] **Step 4: Run the tests**

Run: `swift test --filter MultiCursorControllerTests`

Expected: PASS. Then `swift test` and expect the existing suite PASS. A window created in the harness must stay referenced until the assertions finish (it does: `harness` is local).

- [ ] **Step 5: Commit**

```bash
git add Sources/MarkdownEditing/AppKit/MarkdownEditingController.swift Sources/MarkdownEditing/AppKit/MarkdownEditingController+MultiCursor.swift Tests/MarkdownEditingTests/MultiCursorControllerTests.swift
git commit -m "$(cat <<'EOF'
Edit every caret from a controller session

@new **Split the selection into one caret per line** with Control-Shift-L.

One undo restores the text and the carets. Extra carets are not drawn yet.

EOF
)"
```

The `@new` line is accurate for the text change and the shortcut. Drawing is Task 9.

---

### Task 8: Route keys through the session

**Files:**
- Modify: `Sources/MarkdownEditing/AppKit/MarkdownTextView.swift`
- Modify: `Sources/MarkdownEditing/AppKit/MarkdownEditingController.swift` (`handleCommand`, `handleKeyDown` command-return paths, `selectionChanged`)
- Modify: `Sources/MarkdownEditing/AppKit/MarkdownEditingController+MultiCursor.swift`
- Modify: `Tests/MarkdownEditingTests/MultiCursorControllerTests.swift`

**Interfaces:**
- Consumes: the public methods from Task 7
- Produces: typing, Return, Tab, delete, arrows, paste, and Escape while a session is active. Markdown commands and shift-selection drop the extras first.

- [ ] **Step 1: Write the failing tests**

Append:

```swift
func testReturnInsertsAPlainNewlineAtEveryCaret() {
    let harness = MultiCursorHarness("alpha\nbeta")
    harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
    _ = harness.controller.splitSelectionIntoLines()
    harness.textView.insertNewline(nil)
    XCTAssertEqual(harness.textView.string, "alpha\n\nbeta\n")
}

func testBoldClearsExtraCaretsThenRunsOnThePrimary() {
    let harness = MultiCursorHarness("alpha\nbeta")
    harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
    _ = harness.controller.splitSelectionIntoLines()
    harness.textView.markdownToggleBold(nil)
    XCTAssertTrue(harness.controller.multiCursorRanges.isEmpty)
    XCTAssertTrue(harness.textView.string.contains("**"))
}

func testPasteReplacesEveryRange() {
    let harness = MultiCursorHarness("alpha\nbeta")
    harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
    _ = harness.controller.splitSelectionIntoLines()
    XCTAssertTrue(harness.controller.handleMultiCursorPaste("!"))
    XCTAssertEqual(harness.textView.string, "alpha!\nbeta!")
}
```

`insertNewline` only reaches the controller if `MarkdownTextView.insertNewline` asks the session first. `markdownToggleBold` reaches `handleCommand`.

- [ ] **Step 2: Run the tests**

Run: `swift test --filter 'testReturnInserts|testBoldClears|testPasteReplaces'`

Expected: FAIL. `insertNewline` continues the line or inserts one newline at the primary caret only. Bold may run against the whole selection.

- [ ] **Step 3: Wire the text view and the clear points**

`MarkdownTextView.insertText`: if `markdownController.handleMultiCursorInsert(text)` is true, return before pairing and before `scheduleLinkCompletionIfNeeded`.

`insertNewline`: if `handleMultiCursorNewline()` is true, return.

`insertTab`: if `handleMultiCursorTab()` is true, return. `insertBacktab` does not; shift-tab clears and outdents.

`deleteBackward`: if `handleMultiCursorDeleteBackward()` is true, return before pairing.

`paste`: when the session is active and the pasteboard has a string, call `handleMultiCursorPaste` and return. Do not call `handlePaste` (no smart URL, no smart list). A pasteboard with no string calls `clearMultiCursor()` and then `super.paste`.

`doCommand(by:)`: at the top, if `handleMultiCursorMove(selector)` returns true, return. Also treat these selectors as session edits, returning when the handler returns true:

- `insertNewline:` → `handleMultiCursorNewline`
- `insertTab:` → `handleMultiCursorTab`
- `deleteBackward:` → `handleMultiCursorDeleteBackward`
- `deleteForward:` → `handleMultiCursorDeleteForward`
- `deleteWordBackward:`, `deleteWordForward:` → `handleMultiCursorDeleteWord`
- `cancelOperation:` → `clearMultiCursor()` and return

If the session is still active after that, call `clearMultiCursor()` before the existing `handleCommand` / `super.doCommand` path. That covers shift-move, page up, and every other selector.

`setMarkedText(_:selectedRange:replacementRange:)` (both overloads if the SDK declares two): `clearMultiCursor()` then super.

`complete(_:)`: `clearMultiCursor()` then super.

`handleCommand`: if `multiCursorIsActive()`, call `clearMultiCursor()` before building the context, so bold and the rest see one range.

`handleKeyDown` for ⌘↩ and ⇧⌘↩: `clearMultiCursor()` before `NewlineBehavior`.

`selectionChanged`: call `noteExternalMultiCursorChange()`. That method, in the extension, returns immediately when `updatingMultiCursor` is true or the session is inactive. If `textView.selectedRange()` is not equal to the primary range, empty the session arrays without writing `selectedRange` back (find and other hosts keep the range they just set). That is the one clear path that does not restore the primary.

- [ ] **Step 4: Run the tests**

Run: `swift test --filter MultiCursorControllerTests`

Expected: PASS. Then `swift test` and expect PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/MarkdownEditing/AppKit/MarkdownTextView.swift Sources/MarkdownEditing/AppKit/MarkdownEditingController.swift Sources/MarkdownEditing/AppKit/MarkdownEditingController+MultiCursor.swift Tests/MarkdownEditingTests/MultiCursorControllerTests.swift
git commit -m "$(cat <<'EOF'
Type and move at every caret

@new **Plain typing, Return, Tab, delete, and arrows apply at every caret.**
Markdown commands drop the extra carets and run on the primary one.

EOF
)"
```

---

### Task 9: Draw carets and handle the mouse

**Files:**
- Modify: `Sources/MarkdownEditing/AppKit/MarkdownTextView.swift`
- Modify: `Sources/MarkdownEditing/AppKit/MarkdownEditingController+MultiCursor.swift` (preferred-x helper used by the view, if not already internal)
- Modify: `Tests/MarkdownEditingTests/MultiCursorControllerTests.swift`

**Interfaces:**
- Consumes: `toggleMultiCursor(at:)`, `setRectangularRanges`, `rangesInBox`, `MultiCursorFragment`
- Produces: visible extra carets and selections; command-click; option-drag

- [ ] **Step 1: Write the failing tests**

```swift
func testCommandClickAddsACaret() {
    let harness = MultiCursorHarness("hello")
    harness.textView.setSelectedRange(NSRange(location: 0, length: 0))
    XCTAssertTrue(harness.controller.toggleMultiCursor(at: 5))
    XCTAssertEqual(harness.controller.multiCursorRanges.map(\.location), [0, 5])
}

func testCommandClickOnACaretRemovesIt() {
    let harness = MultiCursorHarness("hello")
    harness.textView.setSelectedRange(NSRange(location: 0, length: 0))
    _ = harness.controller.toggleMultiCursor(at: 5)
    _ = harness.controller.toggleMultiCursor(at: 5)
    XCTAssertTrue(harness.controller.multiCursorRanges.isEmpty)
    XCTAssertEqual(harness.textView.selectedRange().location, 0)
}

func testOptionDragBuildsRangesFromFragments() {
    let fragments = [
        MultiCursorFragment(usedRect: CGRect(x: 0, y: 0, width: 40, height: 14), contentRange: NSRange(location: 0, length: 4)),
        MultiCursorFragment(usedRect: CGRect(x: 0, y: 14, width: 20, height: 14), contentRange: NSRange(location: 5, length: 2))
    ]
    let ranges = MultiCursorEngine.rangesInBox(
        CGRect(x: 30, y: 0, width: 20, height: 28),
        fragments: fragments
    ) { x, fragment in
        min(fragment.contentRange.location + Int(x / 10), NSMaxRange(fragment.contentRange))
    }
    let harness = MultiCursorHarness("abcd\nef")
    harness.controller.setRectangularRanges(ranges, primaryIndex: ranges.count - 1)
    XCTAssertEqual(harness.controller.multiCursorRanges.count, 2)
    XCTAssertEqual(harness.controller.multiCursorRanges[1].length, 0)
}
```

The third test locks the controller to the pure box output. The view test is manual, in Step 5.

- [ ] **Step 2: Run the tests**

Run: `swift test --filter 'testCommandClick|testOptionDrag'`

Expected: FAIL if `toggleMultiCursor` / `setRectangularRanges` are still stubs. If Task 7 implemented them, this step PASSes and Step 3 still adds drawing and the real mouse path.

- [ ] **Step 3: Draw and track the mouse**

Drawing in `MarkdownTextView`:

- `draw(_:)` calls super, then for each `multiCursorRanges` entry that is not the primary, fills glyph rects from `layoutManager.enumerateEnclosingRects(forGlyphRange:withinSelectedGlyphRange:in:)` when length > 0. Color is `NSColor.selectedTextBackgroundColor` when the window is key and this view is first responder, otherwise `NSColor.unemphasizedSelectedTextBackgroundColor`.
- Non-primary carets use `layoutManager.boundingRect` is wrong for a caret. Use `insertionPointRect(forGlyphAt:in:)`, width 1, filled with `insertionPointColor`.
- Override `drawInsertionPoint(in:color:turnedOn:)`. Call super. Draw extra carets only when `turnedOn` is true, and `setNeedsDisplay` on their rects when it is false so they blink off.
- When the session has a caret besides the primary and `selectedRange.length > 0`, call `updateInsertionPointStateAndRestartTimer(true)` after installing ranges. If the timer never invokes `drawInsertionPoint` in that state, run a 0.5s repeating `Timer` on the main run loop that toggles a `Bool` and invalidates the extra caret rects. Invalidate the timer when the session clears or the primary becomes a caret again.

Mouse, in `mouseDown(with:)`:

- Command down (Option may also be down): insertion index, `toggleMultiCursor(at:)`, return. Do not call super. Do not toggle a checkbox.
- Option down, Command up: set `rectangularAnchor` in text-container coordinates, `trackingRectangle = true`, return. Do not call super.
- Otherwise: `clearMultiCursor()`, then the existing checkbox / super path.

Insertion index: subtract `textContainerOrigin`, then `characterIndex(for:in:fractionOfDistanceBetweenInsertionPoints:)`. If `fraction >= 0.5` and the index is inside the string, advance by `rangeOfComposedCharacterSequence`. The result may equal the string length. Do not clamp to `length - 1`.

`mouseDragged`: when `trackingRectangle`, `autoscroll(with:)`, recompute, `setRectangularRanges`. The primary index is the fragment whose `usedRect` contains the pointer's y, or the last fragment.

`mouseUp`: clear `trackingRectangle`.

Fragment collection: `layoutManager.enumerateLineFragments(forGlyphRange: layoutManager.glyphRange(for: textContainer))`. Keep fragments whose used rect overlaps the box's vertical span. `contentRange` is `MultiCursorEngine.withoutLineBreak` of the fragment's character range; use the first piece. `insertionIndex` closure calls the layout manager at `(x, usedRect.midY)`.

An option-click with no drag (`mouseUp` with the same point) calls `clearMultiCursor()` and `setSelectedRange` to that insertion index.

- [ ] **Step 4: Run the tests**

Run: `swift test --filter MultiCursorControllerTests`

Expected: PASS. Then `swift test` and expect PASS.

- [ ] **Step 5: Check the demo by hand**

Run: `swift run MarkdownEditingDemo`

Confirm:

- Select three lines, press Control-Shift-L, see a caret on each, type a character, see it on each line. Command-left, type a prefix, see it on each line.
- Command-click adds and removes a caret.
- Option-drag across a short line and a long line. The short line shows a caret. Typing replaces the wide slices.
- Escape leaves one caret. ⌘B with several carets bolds only the primary line's caret position (the extras disappear first).
- Undo once removes a whole typed word, and the carets return.

- [ ] **Step 6: Commit**

```bash
git add Sources/MarkdownEditing/AppKit/MarkdownTextView.swift Sources/MarkdownEditing/AppKit/MarkdownEditingController+MultiCursor.swift Tests/MarkdownEditingTests/MultiCursorControllerTests.swift
git commit -m "$(cat <<'EOF'
Draw extra carets and select a rectangle

@new **Command-click places another caret.**
@new **Option-drag selects the on-screen rectangle.**

EOF
)"
```

---

### Task 10: Document the shortcut

**Files:**
- Modify: `README.md` (the shortcut table)
- Modify: `Demo/MarkdownEditingDemoApp.swift` (`MagicLinkCommands`)

**Interfaces:**
- Consumes: `MarkdownTextView.markdownSplitSelectionIntoLines(_:)` added in this task
- Produces: a menu item and a README row

- [ ] **Step 1: Add the text view action**

On `MarkdownTextView`, next to the other `@objc` markdown actions:

```swift
@objc public func markdownSplitSelectionIntoLines(_ sender: Any?) {
    _ = markdownController.splitSelectionIntoLines()
}
```

- [ ] **Step 2: Add the menu item**

In `MagicLinkCommands`, inside `CommandMenu("Markdown")`, add a button "Split into Lines" that calls `markdownSplitSelectionIntoLines` on `DemoDocument.activeEditor` when it exists, otherwise beeps. Keyboard shortcut `l` with modifiers `[.control, .shift]`.

Follow `insertHTMLComment` in `Demo/DemoEditorActions.swift` for the beep-when-no-editor path. A new method `splitIntoLines()` there is the right place so the SwiftUI button stays thin.

- [ ] **Step 3: README row**

In the shortcut table, after the `⇧⌘L` row, add:

```markdown
| ⌃⇧L | Split the selection into one caret per line. Command-click adds a caret. Option-drag selects a rectangle. While several carets are active, typing, Return, Tab, delete, and the arrow keys apply to each. Markdown commands return to the primary caret. |
```

- [ ] **Step 4: Build the demo**

Run: `swift build --target MarkdownEditingDemo`

Expected: build succeeds.

- [ ] **Step 5: Commit**

```bash
git add Sources/MarkdownEditing/AppKit/MarkdownTextView.swift Demo/MarkdownEditingDemoApp.swift Demo/DemoEditorActions.swift README.md
git commit -m "$(cat <<'EOF'
List split-into-lines in the menu and the readme

The Markdown menu item uses the same Control-Shift-L shortcut as the text view.

EOF
)"
```

No `@` label: this is the menu label and the readme.

---

## Spec coverage

- Split into lines, including the trailing-line and empty-line cases: Tasks 3 and 7.
- Command-click add and remove: Tasks 7 and 9.
- Option-drag pixel rectangle, short line becomes a caret: Tasks 6 and 9.
- Plain insert, Return, Tab, delete, word delete, arrows, line edges, document edges: Tasks 4, 5, 7, and 8.
- Paste of one string: Task 8.
- Markdown commands, shift-move, marked text, completion, external selection, Escape: Task 8.
- Undo coalescing for inserts: Task 7.
- Drawing and blink: Task 9.
- Feature flag, demo settings, shortcut, README: Tasks 1 and 10.
- Out of scope (shift-extend every range, per-caret Markdown, line-zip paste, select-next-occurrence, character columns): no task.

## Self-review notes

- Engine names in Tasks 4–6 match the calls in Task 7.
- `handleMultiCursorMove` returns false for unknown selectors and does not clear. Task 8 clears only after that call returns false and the selector is not an insert or delete the session handles.
- External selection changes keep the caller's range. Command clears restore the primary, then the command runs.
