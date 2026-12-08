# MarkdownEditing

A Swift package that adds advanced Markdown typing behavior to AppKit text views.

Behaviors are reimplemented from Marked’s Markdown Dingus, nvALT, and the public editing surface of nvUltra / SmartText. Every feature is independently flag-gated, and each flag can be bound to `UserDefaults` or a live closure so end users can toggle behavior without a hard-coded decision in your app.

## Requirements

- macOS 13+
- Swift 5.9+

## Demo

A small macOS app with open/save and every feature enabled:

```bash
swift run MarkdownEditingDemo
```

That launches a normal Mac window (Dock icon: **MarkdownEditingDemo**). Use **File → Open… / Save / Save As…** (⌘O / ⌘S / ⇧⌘S). The starter document lists shortcuts to try. Wiki completion uses a short built-in title list.

If a previous run is still sitting in the background with no window, quit it from the Dock or Activity Monitor, then run again.

## Install

```swift
dependencies: [
    .package(url: "https://github.com/ttscoff/swift-markdown-editing-plus.git", from: "1.0.0")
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
        if let text = string as? String, markdown.handleInsert(text) { return }
        super.insertText(string, replacementRange: replacementRange)
    }

    override func insertNewline(_ sender: Any?) {
        if markdown.handleNewline() { return }
        super.insertNewline(sender)
    }

    override func insertTab(_ sender: Any?) {
        if markdown.handleTab(backtab: false) { return }
        super.insertTab(sender)
    }

    override func insertBacktab(_ sender: Any?) {
        if markdown.handleTab(backtab: true) { return }
        super.insertBacktab(sender)
    }

    override func deleteBackward(_ sender: Any?) {
        if markdown.handleDeleteBackward() { return }
        super.deleteBackward(sender)
    }

    override func paste(_ sender: Any?) {
        if let string = NSPasteboard.general.string(forType: .string),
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
        if markdown.handleCommand(selector) { return }
        super.doCommand(by: selector)
    }
}
```

The package does **not** swizzle `NSTextView`. Forwarding keeps your undo stack, storage, and existing overrides intact.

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

### Reference and wiki completion

With `.referenceCompletion` enabled, typing `][` (or a definition line `[id`) opens AppKit’s completion list of ids from the document. Choosing an item inserts the id and a closing `]` when needed. `.wikiCompletion` does the same for `[[` titles via `markdownEditingWikiTitles(prefix:)`.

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

Character pairing only inserts a closer after whitespace or at the start of a line (or when wrapping a selection), so contractions like `don't` are left alone. Exception: `[` and `(` still pair right after `]`, so `[label][id]` and `[label](url)` work as expected.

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
| Typing | `characterPairing`, `bracePairing`, `highlightWrap`, `strikethroughWrap`, `codeFencePairing`, `listContinuation`, `emptyItemCleanup`, `numberedListRenumber`, `blockquoteContinuation`, `indentOutdent`, `softTabs`, `headerContinuation`, `tableRowContinuation` |
| Shortcuts / paste | `smartURLPaste`, `smartListPaste`, `boldItalic`, `listMarkerCycle`, `headingLevel`, `markdownLink`, `magicReferenceLink`, `magicFootnote`, `moveBlock`, `semanticSelection` |
| nvALT extras | `taskLists`, `checkboxClick`, `tabMagicLink`, `referenceCompletion`, `wikiCompletion` |
| Commands | `criticMarkup`, `cleanupLists`, `cleanupParagraphs`, `cleanupTables`, `cleanupSmartTypography` |
| Presentation | `syntaxHighlighting`, `showInvisibles`, `highlightGremlins`, `lineNumbers` |

Presentation features paint temporary attributes on the layout manager and are off by default.

## Behavior sources

Reimplemented from public behavior and written specs — **not** copied from GPL-adjacent app sources or linked against proprietary static libraries:

- **Marked Dingus** — pairing, fence/list/quote Return, indent, paste, list cycle, renumber, emphasis, magic links/footnotes, move paragraph, semantic selection (`MarkdownDingusEditorSpec.md`)
- **nvALT** — task checkboxes, Tab magic-link completion, reference completion, optional `{ }` / `==` / `~~` wraps
- **nvUltra / SmartText public API** — table and header newline, critic-markup wrap/accept/reject, cleanup commands

Not included: live preview, Markdown processors, `nvalt://` wiki link attributes, find-bar UI, themes, or change-tracking as document storage.

## License

MIT
