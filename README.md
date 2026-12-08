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

That launches a normal Mac window (Dock icon: **MarkdownEditingDemo**). Use **File → Open… / Save / Save As…** (⌘O / ⌘S / ⇧⌘S). **Settings…** (⌘,) toggles every `MarkdownEditingFeature`, style markers (list/bold/italic/indent), **Focus** / **Typewriter** modes, and demo **editor themes** (Paper serif, Mono, Modern/Avenir) live via `UserDefaults` — see `Demo/DemoEditorTheme.swift` for font and page color, and `Demo/syntax-theme.json` for syntax colors. The starter document lists shortcuts to try. Wiki completion uses a short built-in title list.

If a previous run is still sitting in the background with no window, quit it from the Dock or Activity Monitor, then run again.

### Notable shortcuts

Built into `MarkdownEditingController.handleKeyDown` (and `MarkdownTextView`) unless the related feature flag is off. CriticMarkup and cleanup expose actions but have no default keys — wire those from your own menus.

| Shortcut | Behavior |
|----------|----------|
| ⌘B / ⌘I / ⌘K | Toggle bold / italic / insert Markdown link |
| Tab | Outside lists: insert a tab or soft-tab spaces. On a list item (with `tabIndentsListItems`): indent the item. Soft tabs follow `style.indentMode` / `softTabs`. |
| ⇧Tab | Outdent the current line / list item |
| ⌃⌘→ / ⌃⌘← | Indent / outdent (same handlers as Tab / ⇧Tab) |
| ⌘↩ | Plain newline at end of paragraph (skips list/quote/heading continuation) |
| ⇧⌘↩ | Blank line above the current paragraph |
| Return on a list / quote / fence | At end: continue or pair markers. Mid-line: split at the caret (lists/quotes get a new marker). Indented continuation lines keep their indent; blank or whitespace-only lines start the next line at column 0. |
| ⇧⌘L | Cycle list marker (`-` / `*` / `+` / ordered / task, per style) |
| ⌥⌘= or ⌥⌘+ | Increase ATX heading level |
| ⌥⌘- | Decrease ATX heading level |
| ⌥⌘T | Toggle task checkbox on the current list line |
| ⌃⌘↑ / ⌃⌘↓ | Move current block (paragraph) up / down |
| ⌥⌘↑ / ⌥⌘↓ | Expand / shrink semantic selection |
| F6 or ⌃⌘R | Magic reference link |
| F7 or ⌃⌘F | Magic footnote |

Demo-only (menus / toolbar, not library keybindings):

| Shortcut | Behavior |
|----------|----------|
| ⇧⌘0 / 1 / 2 | Focus mode: Off / Sentence / Paragraph |
| Typewriter menu / toolbar | Keep caret line at top (20%), middle, or bottom (20%) |

### Changing shortcuts

There is no keybinding map API — combos are hardcoded in `handleKeyDown`. Remap by **not relying on that map** and calling the public actions yourself.

**Disable a shortcut:** turn off its feature flag (e.g. `config.set(.headingLevel, enabled: false)`). `handleKeyDown` still sees the key, but `handleCommand` no-ops and returns `false`, so the event falls through.

**Use your own keys (recommended):** skip `handleKeyDown` (or only call it for keys you still want). Keep forwarding `insertText` / `insertNewline` / `insertTab` / paste. Bind menus or your own `keyDown` to the `MarkdownTextView` selectors — `markdownIncreaseHeading:`, `markdownMoveBlockUp:`, `markdownMagicReference:`, and so on — or call `controller.handleCommand(_:)` with those selectors.

```swift
// NSMenuItem with your key equivalent → public action on the text view
let item = NSMenuItem(
    title: "Increase Heading",
    action: #selector(MarkdownTextView.markdownIncreaseHeading(_:)),
    keyEquivalent: "="
)
item.keyEquivalentModifierMask = [.command, .option]
item.target = textView

// Or from a custom keyDown — handle your chord, skip handleKeyDown for it
override func keyDown(with event: NSEvent) {
    let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    if flags.contains(.command), flags.contains(.shift),
       event.charactersIgnoringModifiers?.lowercased() == "h" {
        _ = markdown.handleCommand(#selector(MarkdownTextView.markdownIncreaseHeading(_:)))
        return
    }
    // Omit handleKeyDown if you want zero built-in chords;
    // otherwise: if markdown.handleKeyDown(event) { return }
    super.keyDown(with: event)
}
```

With drop-in `MarkdownTextView`, override `keyDown(with:)` the same way (it calls `handleKeyDown` by default). Typing behaviors (Return continuation, Tab indent, pairing) stay on `insertNewline` / `insertTab` / `insertText` and are unaffected.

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

Character pairing only inserts a closer after whitespace or at the start of a line (or when wrapping a selection), and only when the caret is not touching a non-whitespace character on the right — so `|testing` + `[` inserts a single `[`, not `[]`. Contractions like `don't` are left alone. Exception: `[` and `(` still pair right after `]`, so `[label][id]` and `[label](url)` work as expected.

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
| Typing | `characterPairing`, `bracePairing`, `highlightWrap`, `strikethroughWrap`, `codeFencePairing`, `listContinuation`, `emptyItemCleanup`, `numberedListRenumber`, `blockquoteContinuation`, `indentOutdent`, `softTabs`, `tabIndentsListItems`, `headerContinuation`, `tableRowContinuation` |
| Shortcuts / paste | `smartURLPaste`, `smartListPaste`, `boldItalic`, `listMarkerCycle`, `headingLevel`, `markdownLink`, `magicReferenceLink`, `magicFootnote`, `moveBlock`, `semanticSelection` |
| nvALT extras | `taskLists`, `checkboxClick`, `tabMagicLink`, `referenceCompletion`, `wikiCompletion` |
| Commands | `criticMarkup`, `cleanupLists`, `cleanupParagraphs`, `cleanupTables`, `cleanupSmartTypography` |
| Presentation | `syntaxHighlighting`, `showInvisibles`, `highlightGremlins`, `lineNumbers` |

### Typing notes

- **`indentOutdent`** — enables Tab / Shift-Tab handling (insert unit, indent, outdent). Off → AppKit’s default tab behavior.
- **`softTabs`** — when indent mode is tabs or detect-from-document, Tab inserts spaces (`style.tabWidth`) instead of a literal tab.
- **`tabIndentsListItems`** (default on) — Tab / Shift-Tab anywhere on a list item (or its indented continuation) indents / outdents that line instead of inserting a tab. Turn off if you want literal tabs inside list text.
- **`listContinuation`** — Return continues list markers; indented body lines under a list keep their indent on Return. Blank or whitespace-only lines do **not** inherit indent (next line starts at column 0). Empty markers (`- `, `> `, `## `) clean up when `emptyItemCleanup` / `headerContinuation` are on.

## Syntax colors

Highlight colors live in one JSON object. Missing keys keep the built-in system colors. `bold` and `italic` follow `emphasis` when you set `emphasis` and leave them out. Unknown keys are ignored. Every heading level shares `heading`. Inline code and fenced code bodies share `code`. `fence` colors the opening and closing fence lines.

Hex values are fixed sRGB (`#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`, with or without `#`). Names are dynamic system colors, so they still follow light and dark mode: `systemBlue`, `systemBrown`, `systemCyan`, `systemGray`, `systemGreen`, `systemIndigo`, `systemMint`, `systemOrange`, `systemPink`, `systemPurple`, `systemRed`, `systemTeal`, `systemYellow`, `labelColor`, `secondaryLabelColor`, `tertiaryLabelColor`, `quaternaryLabelColor`, `textColor`, `textBackgroundColor`, `controlTextColor`, `black`, `white`.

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
  "fence": "#8B5E3C"
}
```

```swift
let url = Bundle.main.url(forResource: "syntax-theme", withExtension: "json")!
textView.markdown.syntaxColors = try MarkdownSyntaxHighlighter.Colors(themeFile: url)
```

`Colors(themeJSON:)` reads `Data` the same way. The demo loads `Demo/syntax-theme.json`. Paper, Mono, and Modern still only change the font, background, body text, and line height.

Presentation features are off by default. Syntax highlighting uses layout-manager temporary attributes for colors, faux-bold stroke, and italic obliqueness. ATX headings also get a modest size scale from the host’s base font — this needs `isRichText = true` (plain-text views use a single document font). Set `markdownController.presentationBaseFont` when you change the editor face (see the demo themes) so the caret in an H1 cannot become the document-wide size. `highlightGremlins` only flags deceptive invisibles (NBSP, ZWSP, BOM, bidi controls, etc.) — not everyday Unicode like `—` or `⌘`.

Focus and typewriter scrolling are controller modes (`markdownController.focusMode`, `markdownController.typewriterMode`), not feature flags — the demo exposes them in Settings and the toolbar.

## Behavior sources

Reimplemented from public behavior and written specs — **not** copied from GPL-adjacent app sources or linked against proprietary static libraries:

- **Marked Dingus** — pairing, fence/list/quote Return, indent, paste, list cycle, renumber, emphasis, magic links/footnotes, move paragraph, semantic selection (`MarkdownDingusEditorSpec.md`)
- **nvALT** — task checkboxes, Tab magic-link completion, reference completion, optional `{ }` / `==` / `~~` wraps
- **nvUltra / SmartText public API** — table and header newline, critic-markup wrap/accept/reject, cleanup commands

Not included: live preview, Markdown processors, `nvalt://` wiki link attributes, find-bar UI, or change-tracking as document storage. Syntax colors load from JSON. Font, background, and line height stay with the host.

## License

MIT
