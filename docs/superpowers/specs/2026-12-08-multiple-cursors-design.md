# Multiple cursors and rectangular selection

## Goal

A Markdown text view can hold more than one caret, and more than one disjoint selection, and plain typing edits all of them together.

Three gestures create that state:

- **Split into lines.** The current selection becomes one caret per logical line, at the right edge of the selection on that line. Command-left then moves every caret to the start of its line, so a prefix can be typed on each.
- **Command-click.** Adds a caret, or removes one that is already there.
- **Option-drag.** Selects the on-screen rectangle. Each visual line between the top and bottom of the drag contributes the characters that fall inside the left and right edges.

While more than one range is active, character keys, Return, Tab, Backspace, Forward Delete, and the movement keys below edit every range. List continuation, pairing, indent, and the other Markdown commands stay single-caret: they drop the extra ranges and run on the primary caret only.

## Why this is not AppKit's multi-selection

`NSTextView.selectedRanges` keeps its ranges sorted, non-overlapping, and non-contiguous. When there is more than one range, every range must have a non-zero length. A caret has length 0, so a second caret is discarded.

The package stores the ranges itself, draws the extras, and applies each edit. AppKit's `selectedRange` stays equal to the primary range so the system caret, typewriter scrolling, and focus mode keep working.

A rectangle with width could be handed to `selectedRanges` only when every line is long enough to have a non-zero range. A short line becomes a caret. One session handles both, so rectangular drag and extra carets share a model.

## Decisions

- Plain keys only while several ranges are active. Return inserts a newline. Tab inserts a tab, or spaces when soft tabs are on. A typed quote is a quote. Markdown-smart behavior is not repeated at each caret.
- The rectangle follows the pixels, not a character column. A heading in a larger font contributes fewer characters than a body line under the same box. A line that does not reach the box becomes a caret at the end of that visual line.
- Shift-arrow does not extend every range. That gesture collapses to the primary caret. Rectangular drag already produces ranges with length, and the drawing path has to paint those.
- Adding the next occurrence of the current word, and pasting one clipboard line per caret, are out of scope.

## Feature flag

`MarkdownEditingFeature.multipleCursors`, default **on**, in the Typing group. The demo settings list includes it.

When the flag is off, command-click, option-drag, and split-into-lines are not handled. The text view behaves as it does today.

## Session

A session is active only when it holds **two or more** ranges. One range is an ordinary selection, and the session is empty.

Each entry is:

- `range`: a UTF-16 `NSRange` into the document string. Length may be 0.
- `preferredX`: the horizontal position, in text-container coordinates, used by up and down. Set when a caret is placed or moved horizontally. Up and down read it and leave it unchanged. An insert or a delete clears it; the next up or down recomputes it from the caret.

Invariants, restored after every operation:

- Sorted by `range.location`.
- No overlap. Ranges that overlap or touch (`NSMaxRange` of one equals the location of the next) merge into one range. Touching merges even when both lengths are 0 (two carets on the same index become one).
- A range never includes a line-break character (`\n`, `\r`, or the `\n` of `\r\n`). The caret after a line's content is the index before the break.
- The primary entry is one of the entries. It is the range most recently placed by the user: the caret on the last line after a split, the caret just added by command-click, or the range on the visual line under the pointer during an option-drag.

The text view's `selectedRange` is always the primary range. Focus mode and typewriter scrolling follow that range and do not learn about the others.

An operation that leaves a single range clears the session and sets `selectedRange` to that range.

## Split into lines

Selector: `markdownSplitSelectionIntoLines:`. Shortcut: **⌃⇧L** (Control-Shift-L). ⇧⌘L stays "cycle list marker." The demo's Markdown menu has an item for the selector.

The command reads the current ranges (the session, or the single `selectedRange` when the session is empty) and replaces each one as follows. Logical lines come from `NSString.lineRange` (`\n`, `\r`, `\r\n`).

For one source range `S`:

- If `S.length == 0`, leave a caret at `S.location`.
- Otherwise take each logical line whose character range overlaps `S` by at least one character.
- A line that `S` merely ends on (the selection's end equals the line's start) does not overlap, so it contributes nothing. Selecting three full lines, including the line breaks, produces three carets, not four.
- On each overlapping line, the caret is at the end of `S ∩ line content`, clamped to the index before the line break. A line whose only selected character is the line break gets a caret at the end of its content.
- An empty line (no content) gets a caret at the line's start.

If the result is still one caret, the session stays empty. `preferredX` for each new caret is taken from that caret's insertion-point rect.

## Command-click

Command-click, with or without Option, places carets. It does not start a rectangle, and it does not toggle a task checkbox.

- Hit-testing returns an insertion index, which may equal the string length (the position after the last character). The index rounds the same way a normal click does (`fractionOfDistanceBetweenInsertionPoints`).
- While a session is active, an index inside a non-zero range, or equal to a caret's location, removes that entry.
- Otherwise a caret is added there and becomes primary. The existing ordinary selection is kept as another entry, so the first command-click starts a session. Command-clicking the same index as the only caret merges back to one range, and the session stays empty.
- Command-drag does not extend the new caret. The index is the one from mouse-down.
- Removing the primary promotes the nearest remaining entry (the one with the smallest distance in indexes; ties go to the later entry).
- A plain click (no Command and no Option) clears the session and then performs the normal click, including checkbox toggling.

## Rectangular drag

Option-drag, with Command up, replaces the current selection or session with a rectangle. Checkbox toggling does not run.

- `mouseDown` records the anchor in text-container coordinates and does not call `super`.
- `mouseDragged` updates the free corner, calls `autoscroll(with:)`, recomputes the ranges, and redraws. The entry on the visual line under the pointer is primary.
- `mouseUp` ends tracking. One resulting range clears the session and becomes `selectedRange`. Two or more activate the session.
- An option-click with no movement places one caret and does not start a session.

Computing the ranges:

1. Take the axis-aligned box of the anchor and the current point, in text-container coordinates.
2. Enumerate line fragments whose used rect overlaps the box vertically.
3. For each fragment, ask the layout manager for the insertion index at the box's left x and at its right x, clamped to that fragment.
4. If the box is entirely past the end of the fragment's content, the range is a caret at the end of that content, before any line break.
5. If the two indexes are equal, the range is a caret.
6. Strip line-break characters. Then sort and merge with the session rules above.

A wrapped logical line is several visual fragments. A box that covers the end of one fragment and the start of the next produces two ranges when unselected characters sit between them. A box wide enough that the two ranges meet at the wrap point merges into one range, because touching ranges merge.

Hit-testing uses the layout manager, so a right-to-left run follows AppKit's caret placement inside that run. No separate bidi policy.

## Drawing

Extra ranges are drawn by the text view after `super.draw(_:)`. They are not temporary attributes, so a syntax-highlight refresh cannot remove them.

- A non-primary range with length is filled with the same selection color AppKit is using for the primary selection, including the inactive-window color when the window is not key.
- The primary range is AppKit's `selectedRange` and is not filled again.
- A non-primary caret is a 1-point rect from `insertionPointRect(forGlyphAt:in:)`, in `insertionPointColor`.
- Extra carets blink with the system caret. `drawInsertionPoint(in:color:turnedOn:)` draws them in the same on or off state and invalidates their rects so the timer repaints them, not only the primary caret. When the primary range has length, AppKit stops the caret timer. The text view restarts it while any extra caret exists.

## Editing while the session is active

Edits apply from the highest `range.location` to the lowest, so earlier indexes stay valid. Each replacement uses the text view's `shouldChangeText(in:replacementString:)`. If any range is refused, nothing is applied. The text change and the caret restore share one undo group (see Undo).

The string inserted at every range is the same string. A non-zero range is replaced. A caret inserts. After the edit, that entry's range is a caret at `location + utf16Length(inserted)`.

| Input | Result at every entry |
| --- | --- |
| Character from `insertText` | That character, with no pairing and no Markdown handling. `super.insertText` is not called. |
| Return | `"\n"`. No list, quote, fence, or table continuation. |
| Tab | `"\t"`, or `style.tabWidth` spaces when soft tabs are on (`MarkdownEditingStyle` after the controller resolves it). No list indent. |
| Backspace | If the range has length, delete it and leave a caret at its start. Otherwise delete one extended grapheme cluster before the caret. A caret at 0 is unchanged. |
| Forward Delete | Same, deleting the cluster after the caret. A caret at the end of the document is unchanged. |
| Option-Backspace / Option-Forward Delete | Delete through the neighboring word. A caret already on a boundary deletes the previous word (Backspace) or the next word (Forward Delete). Words come from `String.enumerateSubstrings` with `.byWords`. |
| Left / Right | A non-zero range collapses to its start (Left) or end (Right) without moving further. A caret moves one grapheme. |
| Option-Left / Option-Right | Same collapse rule, then one word, using `String.enumerateSubstrings` with `.byWords`. |
| Up / Down | Collapse a non-zero range to a caret at its end, then move one visual line, landing on the insertion index at `preferredX`. |
| Command-Left / Command-Right | Caret at the start or end of the logical line's content. |
| Command-Up / Command-Down | Caret at the start or end of the document. Entries merge, so the session ends. |
| Paste | The pasteboard's plain string, at every range. Smart URL paste and smart list paste do not run. A pasteboard with no string clears the session and calls `super.paste`. |
| Escape (`cancelOperation:`) | Clear the session. The primary range remains selected. |

Movement that lands two entries on the same range merges them.

### What clears the session

The extra ranges are dropped and the primary range remains `selectedRange`. The command that caused it then runs as it does today on that one range.

- Any Markdown command (bold, italic, link, list cycle, heading, blockquote, task, move block, semantic selection, magic link, critic, cleanup, ⌘↩, ⇧⌘↩).
- A movement selector with Shift (`moveLeftAndModifySelection:` and the rest).
- A command the session does not handle (page up, and anything else in `doCommand(by:)`).
- Marked text starting (`setMarkedText` / `hasMarkedText`). Input methods edit the primary caret only.
- Completion.
- A plain click.
- `setSelectedRange` or `setSelectedRanges` from outside the session (find, a host, undo of a single-caret edit).
- The feature flag turning off.

The session sets a flag around its own selection changes so those do not clear it.

## Undo

Each multi-range edit is one undo group that restores both the text and the previous entries.

Register the caret restore on the undo manager before the text replacements, so undo puts the text back first and then restores the entries. Redo restores the text and then the entries from after the edit.

Consecutive plain inserts, with no movement or deletion between them, extend one group, so typing a word is one undo. A deletion, a movement, a paste, or a new drag starts a new group. Call `breakUndoCoalescing` at the start of a multi-range group so it does not join a single-caret typing burst from before the session.

Clearing the session records no undo of its own.

## Where the code lives

The range math is pure and has no AppKit types:

- `Sources/MarkdownEditing/Engine/MultiCursor.swift` — split a range into logical-line carets; insert; delete a grapheme or a word; collapse; move by a resolved destination index; sort and merge; reject a range that would contain a line break.
- `Tests/MarkdownEditingTests/MultiCursorTests.swift` — those operations, including emoji grapheme clusters, an empty line, a selection that ends on the first index of the following line, two carets that meet, and two ranges that either touch (merge) or keep a gap (stay apart). The layout-manager walk that turns a dragged box into those ranges stays in the text view.

Hit-testing, preferred x, drawing, mouse tracking, and undo stay in the AppKit layer:

- `MarkdownEditingController` owns the session, the feature flag check, and apply-from-the-end.
- `MarkdownTextView` routes `insertText`, `doCommand(by:)`, mouse events, and drawing. Command-click and option-drag are decided before checkbox hit-testing.

`EditingContext` and `TextEdit` stay single-range. The Markdown engine is not called while a session is active except after a clear, on the primary range.

README's shortcut table gains the split-into-lines row.

## Out of scope

- Shift-arrow, or any other gesture, extending every range together.
- Running pairing, list continuation, indent, or other Markdown commands at each caret.
- Paste that assigns clipboard lines to carets one by one.
- Select next occurrence.
- A character-column rectangle that ignores font size.
- Keeping a visual column across later horizontal edits. Up and down preserve x only until the next horizontal move.
- Coalescing deletions into one undo. Each deletion group is one keystroke, except as noted for inserts.
- iOS.
