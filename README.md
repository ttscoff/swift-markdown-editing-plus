# MarkdownEditing

A Swift package that adds advanced Markdown typing behavior to AppKit text views.

Behaviors are reimplemented from Marked’s Markdown Dingus, nvALT, and the public editing surface of nvUltra / SmartText. Every feature is independently flag-gated, and each flag can be bound to `UserDefaults` or a live closure so end users can toggle behavior without a hard-coded decision in your app.

## Requirements

- macOS 12+
- Swift 5.9+

## Demo

A small macOS app with open/save and every feature enabled except table editing, which stays off until it is turned on in Settings:

```bash
swift run MarkdownEditingDemo
```

That launches a normal Mac window (Dock icon: **MarkdownEditingDemo**, bundle id `com.ttscoff.MarkdownEditingDemo`). The editor’s scroll view reports the text view as the focused accessibility element, so a completion tool that places suggestions at the caret can see it. The text view also takes keyboard focus when the window opens, so the first keystrokes go into the document. Use **File → Open… / Save / Save As…** (⌘O / ⌘S / ⇧⌘S). **Settings…** (⌘,) toggles every `MarkdownEditingFeature`, records command shortcuts, style markers (list/bold/italic/indent), **Focus** / **Typewriter** modes, and demo **editor themes** (Paper, Mono, Modern/Avenir) plus **syntax themes** (System, Paper, Ink, Signal) live via `UserDefaults` — see `Demo/DemoEditorTheme.swift` for font and page color, and `Demo/SyntaxThemes/` for the syntax color files. **Edit → CriticMarkup** wraps a selection, or accepts and rejects the mark at the caret. The starter document lists shortcuts to try, including a table of the table-editing chords. That table says table editing starts off until you turn it on in Settings. Wiki completion uses a short built-in title list. The **Shortcuts** section is a click-to-capture recorder a host can copy from `Demo/ShortcutRecorder.swift`. It is demo code, not a library view.

If a previous run is still sitting in the background with no window, quit it from the Dock or Activity Monitor, then run again.

### Notable shortcuts

Built into `MarkdownEditingController.handleKeyDown` (and `MarkdownTextView`) when the related feature is on and that chord is still assigned. CriticMarkup and cleanup expose actions but have no default keys. The action names are in [Menu actions](#menu-actions).

These chords are the defaults. A host replaces or clears any of them on `MarkdownEditingConfiguration`.

| Shortcut | Behavior |
|----------|----------|
| ⌘B / ⌘I / ⌘K | Toggle bold / italic / insert Markdown link |
| ⇧⌘K | Insert a Markdown image, the same edit as ⌘K with a leading `!` |
| ⌘/ | Wrap the selection in an HTML comment, or insert `<!-- -->` and leave the caret inside |
| Tab | Outside lists: insert a tab or soft-tab spaces. On a list item (with `tabIndentsListItems`): indent the item. Soft tabs follow `style.indentMode` / `softTabs`. |
| ⇧Tab | Outdent the current line / list item |
| ⌘] / ⌘[ | Indent / outdent the current line or selection |
| ⌃⌘→ / ⌃⌘← | Indent / outdent (same handlers as Tab / ⇧Tab). In a table, with table editing on, moves the current column right or left. |
| ⌘↩ | From anywhere on the line, the same as Return at the end of that line. A list continues with that line’s marker (`-`, `1.`, `- [ ]`) and does not split at the caret. Quotes, fences, and table rows continue the same way. A plain line gets a newline at the end. In a table, with table editing on, inserts a row below. |
| ⇧⌘↩ | Blank line above the current paragraph. In a table, with table editing on, inserts a row above. |
| Return on a list / quote / fence | At end: continue or pair markers. Mid-line: split at the caret (lists/quotes get a new marker). Indented continuation lines keep their indent. A line that is only that indent is cleared, and the caret stays on it. |
| ⇧⌘L | Cycle list marker (`-` / `*` / `+` / ordered / task, per style) |
| ⌃⇧L | Split the selection into one caret per line. See [Multiple cursors](#multiple-cursors). |
| ⌥⌘= or ⌥⌘+ | Increase ATX heading level |
| ⌥⌘- | Decrease ATX heading level |
| ⇧⌘> / ⇧⌘< | Add / remove one blockquote level on each selected line |
| ⌥⌘T | Turn the selected lines into tasks, or remove the boxes when every line is already a task. See [Tasks](#tasks). |
| ⌘D | Check the selected task lines, or clear them when every box is already checked. See [Tasks](#tasks). |
| ⌃⌘↑ / ⌃⌘↓ | Move current block (paragraph) up / down. On a table row, the row moves. |
| ⌥⌘→ | Start of the next sentence. See [Sentences](#sentences). |
| ⌥⌘← | Start of this sentence, or the previous one when the caret is already there. See [Sentences](#sentences). |
| ⌥⌘↑ / ⌥⌘↓ | Expand / shrink semantic selection. Paired characters match only on the current line, and brackets inside backticks stay inside the code span. In a list, the whole item is selected before the whole list. In a table, the cell between the pipes is selected after the sentence and before the row. |
| F6 or ⌃⌘R | Magic reference link |
| F7 or ⌃⌘F | Magic footnote |

Demo-only (menus / toolbar, not library keybindings):

| Shortcut | Behavior |
|----------|----------|
| ⇧⌘0 / 1 / 2 | Focus mode: Off / Sentence / Paragraph |
| Typewriter menu / toolbar | Keep caret line at top (20%), middle, or bottom (20%) |

### Changing shortcuts

Each row above that is a command is a case on `MarkdownEditingCommand`. Tab, Shift-Tab, and Return continuation stay typing behavior. They are not in this table, and a host cannot rebind them here.

| Command | Default |
|---------|---------|
| `bold` | ⌘B |
| `italic` | ⌘I |
| `link` | ⌘K |
| `image` | ⇧⌘K |
| `htmlComment` | ⌘/ |
| `indent` | ⌘] |
| `outdent` | ⌘[ |
| `indentByArrow` | ⌃⌘→ |
| `outdentByArrow` | ⌃⌘← |
| `commandReturn` | ⌘↩ |
| `blankLineAbove` | ⇧⌘↩ |
| `cycleListMarker` | ⇧⌘L |
| `splitIntoLines` | ⌃⇧L |
| `increaseHeading` | ⌥⌘= and ⌥⇧⌘= |
| `decreaseHeading` | ⌥⌘- |
| `increaseBlockquote` | ⇧⌘> |
| `decreaseBlockquote` | ⇧⌘< |
| `toggleTask` | ⌥⌘T |
| `markTaskDone` | ⌘D |
| `moveBlockUp` | ⌃⌘↑ |
| `moveBlockDown` | ⌃⌘↓ |
| `nextSentence` | ⌥⌘→ |
| `previousSentence` | ⌥⌘← |
| `expandSelection` | ⌥⌘↑ |
| `shrinkSelection` | ⌥⌘↓ |
| `magicReference` | F6 and ⌃⌘R |
| `magicFootnote` | F7 and ⌃⌘F |

`set` replaces the whole set for that command and clears a provider or defaults key. The list you pass is the whole set. An empty list clears the command. `set` returns false, and leaves the previous chords, when any chord is illegal.

```swift
config.set(.increaseHeading, shortcuts: [
    MarkdownKeyChord(key: .character("="), modifiers: [.option, .command])
])
config.set(.splitIntoLines, shortcuts: [])
```

A chord is a `MarkdownKey` plus Command, Option, Control, and Shift. The key is a character, Return, an arrow, F6, or F7. A legal chord includes Command, Option, or Control, unless the key is F6 or F7. Shift plus a letter is typing. Function, caps lock, and the numeric keypad are ignored when matching. On a US keyboard, ⇧⌘> also matches `.` and the raw `>` character, and ⇧⌘< matches `,` and `<`. ⌥⇧⌘= is the `+` key.

`shortcuts(for:)` resolves in this order:

1. Live closure (`bind(_:provider:)`) — an empty array clears the command
2. Bound defaults string, when the key is present and parses — an empty string clears the command
3. Code value from `set`
4. `defaultShortcuts` on the command

A missing key falls through. A string that does not parse falls through. The library does not register the default string, so absence means the built-in chords. Binding a provider clears the defaults key. `set` clears both the provider and the key.

```swift
config.bind(.splitIntoLines, key: "markdownEditing.shortcut.splitIntoLines")

config.bind(.increaseHeading) {
    [MarkdownKeyChord(key: .character("="), modifiers: [.option, .shift, .command])]
}
```

Stored values use the chord storage form: modifiers in the order `control`, `option`, `shift`, `command`, then the key, joined by `+`. One chord is `control+shift+l`. Several chords are comma-separated: `f6,control+command+r`. `MarkdownKeyChord.encode` writes that string. `decode` reads it and returns nil when any token is illegal. `displayString` is the menu label, such as `⌃⇧L` or `F6`.

`handleKeyDown` walks the commands in the order of the table. The first command that lists the chord and whose action returns true handles the event. When that feature is off, the command declines and the walk continues, so a later command that shares the chord can run. When no command handles the event, `handleKeyDown` returns false and the text view continues as usual. A cleared command is absent from the walk, so another handler in the app can take the key.

Menu items and `handleCommand` still run the action with no chord of their own. The demo’s Markdown menu (magic reference, magic footnote, HTML comment, split into lines) takes its key equivalent from the resolved character chord. Clear removes that menu key. The demo stores each override at `markdownEditing.shortcut.<command>`, and **Settings → Shortcuts** writes it: click the field, type one legal chord, or press Clear. Escape cancels capture. A bare letter is refused and the field stays in capture.

## Tasks

`taskLists` is on by default. ⌥⌘T turns every selected line into a task. A plain line gets the style bullet and an empty box. A list keeps its bullet, and an ordered item becomes that bullet. When every selected line is already a task, the boxes come off and the bullets stay. A mix becomes tasks, and a line that is already a task stays as it is. A blank line and a line inside a fence stay as they are. Turn the flag off and ⌥⌘T is left alone.

`markTaskDone` is on by default. ⌘D checks every task line the selection covers. When every one of those boxes is already checked, it clears them. A mix of checked and open boxes is checked, and the next press clears them all. A plain line in the selection stays as it is, and a task inside a fenced block is left alone. A selection with no task line leaves the key alone. Turn the flag off and ⌘D is left alone too.

## Sentences

`sentenceNavigation` is on by default. ⌥⌘→ moves the caret to the first character of the next sentence. ⌥⌘← moves to the first character of the sentence the caret is in, and to the previous sentence when it is already there. A selection collapses to a caret: → uses the selection's end, ← uses its start. The start skips leading spaces, and a blank line between sentences is not a stop. "Mr. Smith" stays one sentence. On the first or last sentence the chord still belongs to the editor, so it does not fall through to another binding. Turn the flag off and both chords are left alone.

## Multiple cursors

`.multipleCursors` is on by default. Turning it off drops any extra carets and leaves the primary selection.

The primary caret is the selection AppKit already tracks. Extra carets and their selections are drawn in the insertion-point color and the text selection color. The demo’s **Markdown → Split into Lines** menu item sends `markdownSplitSelectionIntoLines:`.

### Place carets

- Select one or more lines and press ⌃⇧L, or call `splitSelectionIntoLines()`. Each line the selection covers gets a caret at the end of the selected text on that line. The last of those carets is primary. A bare caret stays a single caret.
- Command-click adds a caret and makes it primary. Command-click an existing caret to remove it. Removing the next-to-last caret ends the session and leaves the remaining caret selected.
- Option-drag selects the on-screen rectangle. Each line the box crosses gets the span of text inside the box, and the line under the pointer is primary. A box that sits past the end of a line puts the caret at the end of that line. Option-click without a drag places one caret. Releasing Option during the drag keeps the selection rectangular.

Carets that land on the same range merge. A selection stays on its own line and stops at the line break.

### Edit

With two or more carets active:

- Typing and paste apply at every caret. A run of typing is one undo step. Undo restores the text and the carets.
- Return inserts a newline at every caret.
- Tab inserts a tab at every caret, or `style.tabWidth` spaces when `softTabs` is on.
- Delete, forward-delete, and Option-delete apply at every caret. A selection is replaced. A caret deletes one character, including one emoji.
- Left, Right, Option-Left, Option-Right, Command-Left, Command-Right, Up, and Down move every caret. Up and Down keep the column.
- Shift-Left and Shift-Right, including Option and Command, extend the selection at each caret and stop at the line break.
- Shift-Up, Shift-Down, and Shift-Tab leave the extra carets. Shift-Up and Shift-Down then select from the primary caret. Shift-Tab outdents that line.
- ⌘↩ and the Markdown commands (bold, italic, link, heading, list cycle, and the rest) leave the extra carets and run on the primary caret.
- Escape, a plain click, completion, and an input method’s marked text clear the extra carets.

### Your own subclass

`MarkdownTextView` draws the extra carets and handles the pointer. On an existing subclass, call the multi-cursor handlers before the single-caret ones. The [sample below](#existing-nstextview-subclass) does that for insert, newline, Tab, delete, paste, and `doCommand`. `handleCommand` clears extra carets, so `doCommand` runs the multi-cursor cases first, including forward-delete, word delete, and Escape (`cancelOperation:`).

Command-click calls `toggleMultiCursor(at:)` with a UTF-16 index. Column selection calls `setRectangularRanges(_:primaryIndex:stillSelecting:)`. Both gestures are implemented on `MarkdownTextView`.

## Install

```swift
dependencies: [
    .package(url: "https://github.com/ttscoff/swift-markdown-editing-plus.git", from: "1.0.10")
]
```

```swift
.product(name: "MarkdownEditing", package: "swift-markdown-editing-plus")
```

## Drop-in subclass

```swift
import MarkdownEditing

let textView = MarkdownTextView(frame: .zero)
var config = MarkdownEditingConfiguration()
config.bind(.characterPairing, key: "UseAutoPairing", default: true)
config.bind(.listContinuation, key: "AutoFormatsListBullets", default: true)
config.set(.syntaxHighlighting, enabled: true)
textView.markdownConfiguration = config
```

Syntax colors load from a JSON file or from code. See [Theming](#theming).

Changing the custom class of an `NSTextView` in a xib / storyboard to `MarkdownTextView` is enough for the default feature set.

## Existing NSTextView subclass

If you already subclass `NSTextView`, keep your class and forward into a controller:

```swift
final class MyEditor: NSTextView {
    override func awakeFromNib() {
        super.awakeFromNib()
        let controller = MarkdownEditingController()
        controller.configuration.bind(.characterPairing, key: "UseAutoPairing", default: true)
        markdown_associatedController = controller
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        if let text = string as? String, markdown.handleMultiCursorInsert(text) { return }
        if let text = string as? String, markdown.handleInsert(text) { return }
        super.insertText(string, replacementRange: replacementRange)
    }

    override func insertNewline(_ sender: Any?) {
        if markdown.handleMultiCursorNewline() { return }
        if markdown.handleNewline() { return }
        super.insertNewline(sender)
    }

    override func insertTab(_ sender: Any?) {
        if markdown.handleMultiCursorTab() { return }
        if markdown.handleTab(backtab: false) { return }
        super.insertTab(sender)
    }

    override func insertBacktab(_ sender: Any?) {
        if markdown.multiCursorIsActive() { markdown.clearMultiCursor() }
        if markdown.handleTab(backtab: true) { return }
        super.insertBacktab(sender)
    }

    override func deleteBackward(_ sender: Any?) {
        if markdown.handleMultiCursorDeleteBackward() { return }
        if markdown.handleDeleteBackward() { return }
        super.deleteBackward(sender)
    }

    override func paste(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        if let string = pasteboard.string(forType: .string),
           markdown.handleMultiCursorPaste(string) {
            return
        }
        if let html = pasteboard.string(forType: .html),
           markdown.handleHTMLPaste(html) {
            return
        }
        if let string = pasteboard.string(forType: .string),
           markdown.handlePaste(clipboard: string) {
            return
        }
        super.paste(sender)
    }

    override func keyDown(with event: NSEvent) {
        if markdown.handleKeyDown(event) { return }
        super.keyDown(with: event)
    }

    override func doCommand(by selector: Selector) {
        if markdown.handleMultiCursorMove(selector) { return }
        switch selector {
        case #selector(insertNewline(_:)):
            if markdown.handleMultiCursorNewline() { return }
        case #selector(insertTab(_:)):
            if markdown.handleMultiCursorTab() { return }
        case #selector(deleteBackward(_:)):
            if markdown.handleMultiCursorDeleteBackward() { return }
        case #selector(deleteForward(_:)):
            if markdown.handleMultiCursorDeleteForward() { return }
        case #selector(deleteWordBackward(_:)):
            if markdown.handleMultiCursorDeleteWord(forward: false) { return }
        case #selector(deleteWordForward(_:)):
            if markdown.handleMultiCursorDeleteWord(forward: true) { return }
        case #selector(cancelOperation(_:)):
            if markdown.multiCursorIsActive() {
                markdown.clearMultiCursor()
                return
            }
        default:
            break
        }
        if markdown.multiCursorIsActive() { markdown.clearMultiCursor() }
        if markdown.handleCommand(selector) { return }
        super.doCommand(by: selector)
    }
}
```

The package does **not** swizzle `NSTextView`. Forwarding keeps your undo stack, storage, and existing overrides intact.

That sample is the typing path. `MarkdownTextView` also handles clicks, completion, file drops, and the custom caret. A plain `NSTextView` does not, until you forward the same events.

- A checkbox click calls `markdown.handleMouseDown(at:)` with the UTF-16 index under the pointer. Command-click and Option-drag carets are implemented on `MarkdownTextView`.
- The custom caret is drawn by `MarkdownTextView`. `setCaretStyle` on another text view leaves the system bar.
- Reference, footnote, wiki, and fence-language completion need `rangeForUserCompletion`, `completions(forPartialWordRange:indexOfSelectedItem:)`, and `insertCompletion(_:forPartialWordRange:movement:isFinal:)`. Ask the controller for `rangeForUserCompletion()`, `completions(forPartialWordRange:)`, and `finalizeCompletionWord` before calling `super`.
- An image or other file drop needs `draggingEntered`, `draggingUpdated`, `prepareForDragOperation`, and `performDragOperation`. The drop builds its Markdown and calls `markdown.insertMarkdown(_:at:)`. `documentURL` and `fileDropMarkdown` are on the controller.
- A URL on the pasteboard goes to `handlePaste(clipboard:isURL:)` before the plain string. The paste override above already tries HTML first, so `smartHTMLPaste` can run.

Syntax highlighting, focus, typewriter scrolling, invisibles, and line numbers follow `attach` and text changes. You do not forward those. Turning on `lineNumbers` installs a ruler on the enclosing scroll view.

## Preference layers

For each `MarkdownEditingFeature`, resolution order is:

1. Live closure (`bind(_:provider:)`) — for apps whose prefs are not `UserDefaults`
2. Bound defaults key (`bind(_:key:default:)`) — missing key uses the registered default
3. Code default (`set(_:enabled:)`) or the feature’s built-in default

```swift
config.bind(.listContinuation) { prefs.autoFormatsListBullets }
config.bind(.characterPairing, key: "UseAutoPairing", default: true)
config.set(.wikiCompletion, enabled: true)
```

### Reference, footnote, wiki, and fence-language completion

With `.referenceCompletion` enabled, typing `][` (or a definition line `[id`) opens AppKit’s completion list of ids from the document. Choosing an item inserts the id and a closing `]` when needed. Backspace deletes that text and leaves it deleted: a sole remaining match is not written back. `.wikiCompletion` does the same for `[[` titles via `markdownEditingWikiTitles(prefix:)`.

A reference may also be a single pair of brackets. `[inline text][]` still works, and so does `[inline text]` when the document has a definition with that label:

```markdown
[inline text]: https://brettterpstra.com

This is just [inline text] without a second square bracket.
```

Syntax highlighting colors that `[inline text]` as a link only when the definition is present. With no definition, the brackets stay ordinary text. Matching ignores case and collapses extra spaces. A task checkbox such as `- [x]` is not a reference.

Completion does not open when you type the first `[` in a paragraph. On a definition line, `[` offers labels that appear as `[inline text]` and do not yet have a `[inline text]:` definition. The brackets you are still typing are not one of those labels, so the next character stays inside them. `[text][id]` and `[text][]` are still offered the same way.

`.footnoteCompletion` (default on) does the same for footnotes. Typing `[^` in a paragraph offers ids that already have a `[^id]:` definition. A `[^` at the start of a line, with up to three leading spaces, offers ids that are referenced and still have no definition. Characters you type stay inside the id. Choosing a suggestion inserts that id, a closing `]` when it is missing, and `: ` so the note can be typed. Backspace leaves a deleted match deleted.

`.fenceLanguageCompletion` (default on) offers GitHub Linguist language names and aliases after an opening fence. The list stays closed on a bare opener. Typing `` ```j `` offers identifiers that start with `j`, such as `javascript` and `json`. Matching is prefix and case-insensitive. Choosing an item inserts that identifier and leaves the caret after it. A name that is not in the list stays as typed. Turn the flag off and typing after a fence is unchanged. Hosts turn it off with the same `set` / `bind` APIs as the other flags. Demo Settings lists it under nvALT extras.

### Style (bullet, emphasis markers)

List cycle, new task markers, and similar inserts use the configured unordered bullet (`*`, `-`, or `+`). Same three-layer resolution as features:

```swift
config.style.unorderedBullet = .dash          // code default
config.setUnorderedBullet(.plus)              // hard-set
config.bindUnorderedBullet(key: "MarkdownListMarker", default: .dash)
config.bindUnorderedBullet { prefs.listBullet }  // live closure

config.bindBoldMarker(key: "MarkdownBoldMarker", default: .asterisk)
config.bindItalicMarker(key: "MarkdownItalicMarker", default: .underscore)
```

Store the bullet as the raw character string (`"*"`, `"-"`, or `"+"`) in `UserDefaults`. Indent mode and tab width still live on `configuration.style` directly.

Character pairing only inserts a closer after whitespace or at the start of a line (or when wrapping a selection), and only when the caret is not touching a non-whitespace character on the right — so `|testing` + `[` inserts a single `[`, not `[]`. Contractions like `don't` are left alone. Exception: `[` and `(` still pair right after `]`, so `[label][id]` and `[label](url)` work as expected.

### Caret

The insertion caret stays AppKit's bar until the host sets a style. Drawing that style requires `MarkdownTextView`. `setCaretStyle` fixes the shape, color, and motion in code. A host that wants its users to choose binds a provider and can embed `CaretStyleEditor`. No call is required to keep the system caret.

```swift
configuration.setCaretStyle(CaretStyle(shape: .block, motion: .steady))

configuration.bindCaretStyle { preferences.caretStyle }

Section("Caret") {
    CaretStyleEditor(style: $preferences.caretStyle)
}
```

Shapes are system, bar, underline, half block, and block. Motion is blink, steady, or pulse. Blink hides the caret for half a second at a time. A missing color uses the text view's insertion point color. The underline is as wide as the next character. A block is a thick vertical bar, a quarter of the line height and at least 4 points wide, so a proportional face does not make the caret jump from letter to letter. A half block is half that thickness. Half block and block are drawn at 50% opacity. Pulse fades over one second and draws steady when Reduce Motion is on. The main caret and any extra carets share the style. Typing is unchanged.

## Wiki titles

Wiki completion is off unless you enable `.wikiCompletion` and supply titles:

```swift
textView.markdownDelegate = self

func markdownEditingWikiTitles(prefix: String) -> [String] {
    noteTitles.filter { $0.localizedCaseInsensitiveContains(prefix) }
}
```

## Feature flags

| Area | Flags |
|------|--------|
| Typing | `multipleCursors`, `characterPairing`, `htmlTagClosing`, `bracePairing`, `highlightWrap`, `strikethroughWrap`, `mathWrap`, `codeFencePairing`, `fenceWrapCaretOnOpener`, `listContinuation`, `emptyItemCleanup`, `numberedListRenumber`, `blockquoteContinuation`, `blockquotePaste`, `indentOutdent`, `softTabs`, `tabIndentsListItems`, `headerContinuation`, `tableRowContinuation`, `tableEditing`, `wikiLinkPairing` |
| Shortcuts / paste | `smartURLPaste`, `smartListPaste`, `smartHTMLPaste`, `imageDrop`, `boldItalic`, `listMarkerCycle`, `headingLevel`, `blockquoteLevel`, `markdownLink`, `htmlComment`, `magicReferenceLink`, `magicFootnote`, `moveBlock`, `sentenceNavigation`, `semanticSelection` |
| nvALT extras | `taskLists`, `markTaskDone`, `checkboxClick`, `tabMagicLink`, `referenceCompletion`, `footnoteCompletion`, `wikiCompletion`, `fenceLanguageCompletion` |
| Commands | `criticMarkup`, `cleanupLists`, `cleanupParagraphs`, `cleanupTables`, `cleanupSmartTypography` |
| Presentation | `syntaxHighlighting`, `tableMonospace`, `showInvisibles`, `highlightGremlins`, `lineNumbers`, `codeSpellingExclusion` |

These stay **off** until you enable them: `bracePairing`, `highlightWrap`, `strikethroughWrap`, `mathWrap`, `softTabs`, `wikiCompletion`, `syntaxHighlighting`, `showInvisibles`, `highlightGremlins`, `lineNumbers`, and `tableEditing`. Every other flag in the table starts on, including `tableMonospace`. `wikiCompletion` also needs titles from the delegate. `showInvisibles` marks spaces, tabs, and line breaks. `highlightGremlins` marks deceptive invisibles (NBSP, ZWSP, BOM, bidi controls), and leaves everyday characters such as `—` and `⌘` alone. `lineNumbers` installs a ruler on the enclosing scroll view.

### Menu actions

Cleanup and CriticMarkup have no default keys. `MarkdownTextView` implements the actions below. Point the menu item at the first responder. On your own subclass, declare the same method and call `markdown.handleCommand` with that selector. Each one still checks its feature flag. With no selection, a cleanup runs on the whole document, and a CriticMarkup wrap inserts empty markers at the caret.

| Action | What it does |
|--------|----------------|
| `markdownCleanupLists:` | Clean up list markers in the selection, or the document when nothing is selected |
| `markdownCleanupParagraphs:` | Join wrapped lines into paragraphs |
| `markdownCleanupTables:` | Pad table columns to the alignment row |
| `markdownCleanupSmartTypography:` | Turn curly quotes, dashes, and ellipses into straight Markdown |
| `markdownCleanupFull:` | Run typography, lists, tables, then paragraphs |
| `markdownCriticAddition:` | Wrap the selection as a CriticMarkup addition |
| `markdownCriticDeletion:` | Wrap the selection as a deletion |
| `markdownCriticHighlight:` | Wrap the selection as a highlight |
| `markdownCriticComment:` | Wrap the selection as a comment |
| `markdownCriticSubstitution:` | Wrap the selection as a substitution |
| `markdownAcceptCritic:` | Accept every CriticMarkup mark the selection touches, or the mark at the caret |
| `markdownRejectCritic:` | Reject every CriticMarkup mark the selection touches, or the mark at the caret |
| `markdownAcceptAllCritic:` | Accept every CriticMarkup mark in the document |
| `markdownRejectAllCritic:` | Reject every CriticMarkup mark in the document |

**`imageDrop`** (default on) inserts `![name](path)` when an image file is dropped. Set `textView.markdownController.documentURL` to the open file so the path is relative to that folder. An unsaved document, or a file on another volume, gets an absolute path. A host that wants other files (or its own image markup) sets `fileDropMarkdown`. Returning nil or blank keeps the image default. The callback also accepts a drop when `imageDrop` is off.

```swift
textView.markdownController.fileDropMarkdown = { urls in
    urls.map { "[\($0.lastPathComponent)](\($0.lastPathComponent))" }.joined(separator: "\n")
}
```

### Typing notes

- **`codeFencePairing`** (default on) — Return at the end of an opening fence inserts the closing fence and leaves the caret on the blank line between them. If that opener already has a matching closer, Return leaves the text alone and moves the caret to the line after the closer, or to the end of the closer when it is the last line. Typing `` ` `` while the selection covers more than one line, or one whole line, wraps that selection in a fenced block, one fence per line. A whole line means the selection starts at the beginning of the line and reaches the end, and whitespace left after the selection still counts. A selection that covers only part of a line, including its trailing newline, still wraps as inline code. Turn the flag off and a block backtick is that same inline wrap when character pairing is on, or a plain backtick when it is off.
- **`fenceWrapCaretOnOpener`** (default on) — after that backtick wrap, the caret sits at the end of the opening fence so a language can be typed. Fence-language completion can start on the first language character. Turn the flag off and the caret lands on the line after the closing fence. The demo lists the flag under Typing.
- **`mathWrap`** (default off) — typing `$` over a selection wraps it in `$…$`. A selection that covers more than one line, or one whole line, is wrapped in a `$$` block instead, with each `$$` on its own line, and the caret lands on the line after the closing `$$`. The same whole-line rule as code fences applies. Off, `$` is left as typed. The demo turns this on.
- **`htmlTagClosing`** (default on) — typing `/` immediately after `<` closes the nearest HTML tag that is still open.
- **`indentOutdent`** — enables Tab / Shift-Tab and ⌘] / ⌘[ (insert unit, indent, outdent). Off → AppKit’s default tab behavior, and the bracket shortcuts do nothing.
- **`softTabs`** — when indent mode is tabs or detect-from-document, Tab inserts spaces (`style.tabWidth`) instead of a literal tab.
- **`tabIndentsListItems`** (default on) — Tab / Shift-Tab and ⌘] / ⌘[ anywhere on a list item (or its indented continuation) indent or outdent that line instead of inserting a tab. Turn off if you want literal tabs inside list text.
- **`listContinuation`** — Return continues list markers; indented body lines under a list keep their indent on Return. **⌘↩** runs that same end-of-line continuation, so a caret in the middle of `- buy milk` still adds a new `- ` item after the line. A line that is only the copied indent is cleared, and the caret stays on that line. An already empty line does not inherit indent. Empty markers (`- `, `> `, `## `) clean up when `emptyItemCleanup` / `headerContinuation` are on.
- **`blockquotePaste`** (default on) — a multi-line paste on a blockquote line keeps that line's `>` prefix on every line after the first. A single-line paste is unchanged. Off, the paste is left to the other paste handlers.
- **`smartURLPaste`** (default on) — pasting a bare URL wraps it in angle brackets. The scheme can be anything that starts with a letter and continues with letters, digits, `+`, `-`, or `.`, as long as something follows the colon, so `hook://…` is wrapped the same way as `https://…`. A string with a space in it is left alone. Pasting over a selection makes `[selection](url)`. After `]:`, after `](` (a link or image destination, even before the closing parenthesis), or inside parentheses the URL stays bare. A lone `(` before the caret still wraps. Off, the paste is left to the other paste handlers.
- **`smartHTMLPaste`** (default on) — clipboard HTML that contains a heading, list, quote, code block, table, or horizontal rule is inserted as Markdown. A bold word or a plain paragraph stays the plain-text paste. The list bullet follows `style.unorderedBullet`.
- **`wikiLinkPairing`** (default on) — typing a second `[` produces `[[]]` and leaves the caret between the pairs, including when the first `[` already inserted a closer. Off, the second `[` is a normal character.
- **`codeSpellingExclusion`** (default on) — while the caret is in inline code or a fenced block (including an unclosed fence), continuous spell checking, grammar, autocorrect, and quote and dash substitution turn off. They return to whatever the text view had when the caret leaves the code. Underlines are also suppressed inside those ranges.
- **`tableEditing`** (default off) — Tab, Shift-Tab, and Return move through a table whose lines start and end with `|`. Tab moves to the next cell, and in the last cell adds a column. On a new line that is only an opening pipe and some text, such as `| word`, Tab inserts the next pipe and the row's closing pipe and leaves the caret in that new cell. Further tabs add columns. Shift-Tab moves to the previous cell. Return moves to the first cell of the next row, skipping the alignment row. Return on the first pipe row inserts that alignment row. Return on the last row adds a row. Return on a row whose cells are only whitespace stays on that row. The table realigns when one of those keys leaves a cell. Padding follows the alignment row: `---` and `:---` stay left, `---:` pads on the left, and `:---:` centers, with an odd leftover space on the right. ⌘↩ inserts a blank row below the current one and moves the following rows down. ⇧⌘↩ inserts a blank row above. The alignment row stays directly under the header, and the caret lands in the first cell of the new row. Outside a table those two chords keep their usual meaning. ⌃⌘→ and ⌃⌘← move the current column right or left, including its alignment marker, and leave the caret in that column. The first column does not move left, and the last does not move right. Outside a table those chords still indent and outdent. ⌃⌘↑ and ⌃⌘↓ still move the current row. A sentence with pipes in the middle is left alone.

## Theming

Syntax colors are one JSON object, or a `MarkdownSyntaxHighlighter.Colors` value assigned to `textView.markdown.syntaxColors`. Font, background, body text, and line height stay on the text view. `.syntaxHighlighting` has to be on or the palette is never applied. It is off until you enable it.

### Syntax theme file

A theme file is a JSON object. Keys you leave out keep the built-in default. Unknown keys are ignored. When `emphasis` is present and `bold` or `italic` is left out, that role uses the emphasis color. Every heading level shares `heading`. Inline code and the body of a fenced block share `code`. `emphasis` colors the markers (`**`, `_`); `bold` and `italic` color the text inside them. `list` colors the marker, not the item text. `fence` colors the opening and closing fence lines. `comment` colors an HTML comment, markers and text, and defaults to a light gray (`tertiaryLabelColor`). It also colors a CriticMarkup comment, `{>>note<<}`. `{==hi==}` uses `highlight`. `{--gone--}` and the old side of `{~~old~>new~~}` use `strikethrough` and are drawn with a strike. `{++added++}` and the new side use `addition`.

| Key | What it paints | Default |
|-----|----------------|---------|
| `heading` | ATX heading lines (`#` through `######`) | `systemBlue` |
| `emphasis` | Bold and italic markers | `systemPurple` |
| `bold` | Inner bold text | follows `emphasis` |
| `italic` | Inner italic text | follows `emphasis` |
| `code` | Inline code and fenced code bodies, in a monospaced font | `systemPink` |
| `link` | Inline links, reference links, and a shortcut `[label]` that has a matching definition | `systemTeal` |
| `quote` | Blockquote lines | `systemGray` |
| `list` | List markers | `systemOrange` |
| `fence` | Opening and closing fence lines, in a monospaced font | `systemBrown` |
| `comment` | HTML comments, markers and text | `tertiaryLabelColor` |
| `strikethrough` | `~~struck~~`, markers and text | `secondaryLabelColor` |
| `highlight` | `==highlight==`, markers and text | `systemYellow` |
| `wiki` | `[[wiki link]]`, brackets and title | `systemIndigo` |
| `rule` | A thematic break on its own line (`---`, `***`, `___`) | `tertiaryLabelColor` |
| `table` | Pipes in a table row | `secondaryLabelColor` |
| `addition` | CriticMarkup `{++addition++}` and the new side of `{~~old~>new~~}` | `systemGreen` |

Each value is a hex color or a system color name. Hex is fixed sRGB: `#RGB`, `#RGBA`, `#RRGGBB`, or `#RRGGBBAA`. The leading `#` is optional. Names follow light and dark mode:

`systemBlue`, `systemBrown`, `systemCyan`, `systemGray`, `systemGreen`, `systemIndigo`, `systemMint`, `systemOrange`, `systemPink`, `systemPurple`, `systemRed`, `systemTeal`, `systemYellow`, `labelColor`, `secondaryLabelColor`, `tertiaryLabelColor`, `quaternaryLabelColor`, `textColor`, `textBackgroundColor`, `controlTextColor`, `black`, `white`.

```json
{
  "heading": "#3B6FE0",
  "emphasis": "systemPurple",
  "bold": "#5B21B6",
  "italic": "#7C3AED",
  "code": "systemPink",
  "link": "systemTeal",
  "quote": "secondaryLabelColor",
  "list": "systemOrange",
  "fence": "#8B5E3C",
  "comment": "tertiaryLabelColor",
  "strikethrough": "secondaryLabelColor",
  "highlight": "systemYellow",
  "wiki": "systemIndigo",
  "rule": "tertiaryLabelColor",
  "table": "secondaryLabelColor",
  "addition": "systemGreen"
}
```

Load a file, or the same object from `Data`:

```swift
let url = Bundle.main.url(forResource: "syntax-theme", withExtension: "json")!
textView.markdown.syntaxColors = try MarkdownSyntaxHighlighter.Colors(themeFile: url)

// or
textView.markdown.syntaxColors = try MarkdownSyntaxHighlighter.Colors(themeJSON: data)
```

`MarkdownSyntaxThemeError` is `invalidJSON` (the root value is not an object), `unreadableFile` (the path could not be read), or `invalidColor(key:value:)` (a known key is not hex or a name above).

Assign the palette in code when you do not want a file. `bold` and `italic` are optional and default to `emphasis`:

```swift
textView.markdown.syntaxColors = MarkdownSyntaxHighlighter.Colors(
    heading: .systemBlue,
    emphasis: .systemPurple,
    code: .systemPink,
    link: .systemTeal,
    quote: .systemGray,
    list: .systemOrange,
    fence: .systemBrown
)
```

The demo ships four files in `Demo/SyntaxThemes/` and switches them from **Settings → Syntax theme**:

| Settings name | File | Look |
|---------------|------|------|
| System | `system.json` | Adaptive system colors |
| Paper | `paper.json` | Gray headings, ink-colored emphasis, terracotta links |
| Ink | `ink.json` | Navy headings, burgundy code |
| Signal | `signal.json` | Red headings, green code, blue links |

Edit a file and run the demo again to see the change. **Editor theme** (Paper, Mono, Modern) sets the font, background, body text, and line height, then the syntax theme paints on top. Choosing **Paper** also selects the Paper syntax theme and turns on paragraph focus. Its page is light gray `#f7f7f7`, the face is the system serif at 17 points, headings are gray, and the line measure stays near 680 points. That face has no keyboard symbols or emoji; those characters fall back to Apple Symbols and Apple Color Emoji. That width follows the window, not the space left beside the scroller, so the column width stays put when the scroller appears. Typing on a line that is already on screen does not scroll the page.

### Page appearance

The host sets the editor face. The library reads `textView.font` for emphasis styling and uses `markdownController.presentationBaseFont` as the size that headings scale from. Set that whenever the face changes, so a caret sitting in an H1 cannot become the document-wide size. Characters that face does not contain stay on Apple Symbols, then Apple Color Emoji, instead of being painted back with the body face (which drops the glyph).

```swift
textView.font = font
textView.backgroundColor = background
textView.textColor = text
textView.insertionPointColor = text
textView.markdown.presentationBaseFont = font
```

`Demo/DemoEditorTheme.swift` is the sample: Paper, Mono, and Modern set the font, background, body text, and line height, then the syntax theme paints on top. Paper also sets a dim color for focus, a soft selection, and a centered measure.

Presentation features are off by default, except `tableMonospace`. Syntax highlighting uses layout-manager temporary attributes for colors, faux-bold stroke, and italic obliqueness. ATX headings also get a modest size scale from the host’s base font, and inline code, fenced code, and the fence lines use a monospaced face at that same size. **`tableMonospace`** (default on) draws a detected table in that same face, so the padding spaces that line the columns up stay one width. A detected table is a run of lines that start and end with `|` and include a `| --- |` row. A line that only happens to start and end with a pipe stays in the body face, and a table inside a fence stays with the fence. Typing uses the monospaced face while the caret is on a table row, including at the end of the line, and returns to the body face when the caret leaves. This needs syntax highlighting to be on, because that pass is what writes the font runs. Turning `tableMonospace` off leaves the table in the body face and still colors the pipes. A later refresh leaves those font runs alone when they already match, so typing does not reflow the page. A theme that is already monospaced keeps its family. This needs `isRichText = true` (plain-text views use a single document font). `highlightGremlins` only flags deceptive invisibles (NBSP, ZWSP, BOM, bidi controls, etc.) — not everyday Unicode like `—` or `⌘`.

Focus and typewriter scrolling are controller modes (`markdownController.focusMode`, `markdownController.typewriterMode`), not feature flags — the demo exposes them in Settings and the toolbar. `focusDimColor` is the gray used for everything outside the focused sentence or paragraph.

## Behavior sources

Reimplemented from public behavior and written specs — **not** copied from GPL-adjacent app sources or linked against proprietary static libraries:

- **Marked Dingus** — pairing, fence/list/quote Return, indent, paste, list cycle, renumber, emphasis, magic links/footnotes, move paragraph, semantic selection (`MarkdownDingusEditorSpec.md`)
- **nvALT** — task checkboxes, Tab magic-link completion, reference completion, optional `{ }` / `==` / `~~` wraps
- **nvUltra / SmartText public API** — table and header newline, critic-markup wrap/accept/reject, cleanup commands

Not included: live preview, Markdown processors, `nvalt://` wiki link attributes, find-bar UI, or change-tracking as document storage. Syntax colors load from JSON. Font, background, and line height stay with the host.

### SwiftMarkdownEngine

[SwiftMarkdownEngine](https://github.com/werk-42/swift-markdown-engine) is the editor inside [Nodes](https://nodes-web.com/). It is a different kind of library: TextKit 2, SwiftUI-hosted, macOS 14+, and it styles by shrinking markers and drawing images, math, and tables in place. This package keeps the Markdown source visible and adds typing behavior to an `NSTextView` the host already owns (macOS 12+). The rows below are behavior this package leaves to that engine. None of its sources are linked or copied. Typing that fits a source editor is in this package instead: HTML block paste, quote-aware multi-line paste, `[[` pairing, spelling quieted inside code, source colors for strikethrough, highlight, wiki links, rules, and table pipes, and a host callback for non-image file drops.

Already covered here, so they are not gaps: list and quote continuation, indent and outdent, task checkboxes (click the source `[ ]`), character pairing, bold and italic, source-level tables (Return adds a row, cleanup aligns columns), wiki title completion, typewriter scrolling, and dropping an image file in as `![name](path)`.

| Engine feature | What SwiftMarkdownEngine does | Missing here |
| --- | --- | --- |
| Live styling | Markers stay in the text but render at a tiny size until the caret is inside them. Nested emphasis composes fonts. | Source stays full size. Syntax colors paint headings, emphasis, code, links, quotes, lists, fences, comments, strikethrough, highlight, wiki links, rules, and table pipes. Markers are never hidden. |
| TextKit 2 | Custom layout manager and fragments. | Stays on the text view's existing text system so a host subclass keeps working. |
| SwiftUI host chrome | `NativeTextViewWrapper`, a scroll-away header, content-sized height, and undo scoped per document. | AppKit text view. The host owns the window, scroll view, and documents. The demo is AppKit. |
| Rendered images | `![[Name]]` and `![alt](url)` draw as images. A corner grip writes a width into the embed text. | An image drop inserts Markdown. The picture is not drawn, and there is no resize grip. |
| LaTeX | Block `$$` and inline `$` render through SwiftMath, a separate product. Typing inside a formula keeps it on its own line. | Math is ordinary text. No renderer, and no rewrite that forces `$$` onto its own line. |
| Code-block chrome | highlight.js (JavaScriptCore, separate product) colors tokens inside a fence, with a background fill and a copy button. | A fence and its body share one color and a monospace face. No language lexer and no copy button. |
| Rendered tables | A table draws as a grid. A wide table breaks out of the reading column. Return inside a cell inserts `<br>`. | Tables stay source rows. Return continues the row. Cleanup pads columns to the alignment row. No drawn grid and no in-cell `<br>`. |
| Reading column | Fixed-width centered column as a layout mode, with overlay tables. | The Paper demo theme centers a measure. The text view does not grow overlay tables past that measure. |
| Wiki-link identity | Storage keeps a name and an id. Display shows the name only. A resolver supplies the id. ⌘↩ confirms and opens the link. | `[[` completes titles the host supplies. Brackets and any id the user typed stay visible. No hidden id attribute and no open-on-confirm. |
| Directives | Named calls such as `@font(size: 18){text}` and `@pagebreak`, with argument completion. Unregistered names stay literal. | No directive grammar. `@` is ordinary text. |
| Styled extensions | Opt-in `==highlight==`, `~~strikethrough~~`, and `::: … :::` containers, with the same marker shrinking and HTML copy as built-ins. | A selection can be wrapped in `==` or `~~` when those flags are on, and syntax colors can paint those spans. The markers stay full size. No `:::` container and no extension registry. |
| Writing Tools workarounds | Ends an Apple Writing Tools session on document switch and on undo, because their container layout misplaces the overlay. | A normal text view gets Writing Tools from AppKit. Those workarounds are not ported. |
| Rendered hit testing | Custom find highlighting, copy that round-trips hidden ids, click remapping, and caret drawing around images and shrunk markers. | AppKit find, copy, and hit testing. Copied text is the source. |
| Live arrows | Typing `->` or `<-` outside code becomes `→` or `←`. | Cleanup goes the other way: curly quotes, dashes, and ellipses become straight Markdown. Arrows are not substituted while typing. |
| Bottom overscroll | Extra slack under the last line so the caret is not glued to the viewport edge. | Typewriter mode already pads and pins the caret line. There is no second overscroll mode. |

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for tests, pull requests (against `main`), and commit messages.

## License

MIT
