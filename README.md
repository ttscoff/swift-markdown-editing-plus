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

That launches a normal Mac window (Dock icon: **MarkdownEditingDemo**). Use **File → Open… / Save / Save As…** (⌘O / ⌘S / ⇧⌘S). **Settings…** (⌘,) toggles every `MarkdownEditingFeature`, style markers (list/bold/italic/indent), **Focus** / **Typewriter** modes, and demo **editor themes** (Paper serif, Mono, Modern/Avenir, Hearth) plus **syntax themes** (System, Ink, Signal, Hearth) live via `UserDefaults` — see `Demo/DemoEditorTheme.swift` for font and page color, and `Demo/SyntaxThemes/` for the syntax color files. The starter document lists shortcuts to try. Wiki completion uses a short built-in title list.

If a previous run is still sitting in the background with no window, quit it from the Dock or Activity Monitor, then run again.

### Notable shortcuts

Built into `MarkdownEditingController.handleKeyDown` (and `MarkdownTextView`) unless the related feature flag is off. CriticMarkup and cleanup expose actions but have no default keys — wire those from your own menus.

| Shortcut | Behavior |
|----------|----------|
| ⌘B / ⌘I / ⌘K | Toggle bold / italic / insert Markdown link |
| ⇧⌘K | Insert a Markdown image, the same edit as ⌘K with a leading `!` |
| ⌘/ | Wrap the selection in an HTML comment, or insert `<!-- -->` and leave the caret inside |
| Tab | Outside lists: insert a tab or soft-tab spaces. On a list item (with `tabIndentsListItems`): indent the item. Soft tabs follow `style.indentMode` / `softTabs`. |
| ⇧Tab | Outdent the current line / list item |
| ⌘] / ⌘[ | Indent / outdent the current line or selection |
| ⌃⌘→ / ⌃⌘← | Indent / outdent (same handlers as Tab / ⇧Tab) |
| ⌘↩ | From anywhere on the line, the same as Return at the end of that line. A list continues with that line’s marker (`-`, `1.`, `- [ ]`) and does not split at the caret. Quotes, fences, and table rows continue the same way. A plain line gets a newline at the end. |
| ⇧⌘↩ | Blank line above the current paragraph |
| Return on a list / quote / fence | At end: continue or pair markers. Mid-line: split at the caret (lists/quotes get a new marker). Indented continuation lines keep their indent; blank or whitespace-only lines start the next line at column 0. |
| ⇧⌘L | Cycle list marker (`-` / `*` / `+` / ordered / task, per style) |
| ⌃⇧L | Split the selection into one caret per line. Command-click adds a caret. Option-drag selects a rectangle. While several carets are active, typing, Return, Tab, delete, and the arrow keys apply to each. Shift-Left and Shift-Right, including Option and Command, select at each caret and stop at the line break. Shift-Up and Shift-Down return to the primary caret. Markdown commands return to the primary caret. |
| ⌥⌘= or ⌥⌘+ | Increase ATX heading level |
| ⌥⌘- | Decrease ATX heading level |
| ⇧⌘> / ⇧⌘< | Add / remove one blockquote level on each selected line |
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
    .package(url: "https://github.com/ttscoff/swift-markdown-editing-plus.git", from: "1.0.1")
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
| Shortcuts / paste | `smartURLPaste`, `smartListPaste`, `imageDrop`, `boldItalic`, `listMarkerCycle`, `headingLevel`, `blockquoteLevel`, `markdownLink`, `htmlComment`, `magicReferenceLink`, `magicFootnote`, `moveBlock`, `semanticSelection` |
| nvALT extras | `taskLists`, `checkboxClick`, `tabMagicLink`, `referenceCompletion`, `wikiCompletion` |
| Commands | `criticMarkup`, `cleanupLists`, `cleanupParagraphs`, `cleanupTables`, `cleanupSmartTypography` |
| Presentation | `syntaxHighlighting`, `showInvisibles`, `highlightGremlins`, `lineNumbers` |

**`imageDrop`** (default on) inserts `![name](path)` when an image file is dropped. Set `textView.markdownController.documentURL` to the open file so the path is relative to that folder. An unsaved document, or a file on another volume, gets an absolute path.

### Typing notes

- **`indentOutdent`** — enables Tab / Shift-Tab and ⌘] / ⌘[ (insert unit, indent, outdent). Off → AppKit’s default tab behavior, and the bracket shortcuts do nothing.
- **`softTabs`** — when indent mode is tabs or detect-from-document, Tab inserts spaces (`style.tabWidth`) instead of a literal tab.
- **`tabIndentsListItems`** (default on) — Tab / Shift-Tab and ⌘] / ⌘[ anywhere on a list item (or its indented continuation) indent or outdent that line instead of inserting a tab. Turn off if you want literal tabs inside list text.
- **`listContinuation`** — Return continues list markers; indented body lines under a list keep their indent on Return. **⌘↩** runs that same end-of-line continuation, so a caret in the middle of `- buy milk` still adds a new `- ` item after the line. Blank or whitespace-only lines do **not** inherit indent (next line starts at column 0). Empty markers (`- `, `> `, `## `) clean up when `emptyItemCleanup` / `headerContinuation` are on.

## Theming

Syntax colors are one JSON object, or a `MarkdownSyntaxHighlighter.Colors` value assigned to `textView.markdown.syntaxColors`. Font, background, body text, and line height stay on the text view. `.syntaxHighlighting` has to be on or the palette is never applied. It is off until you enable it.

### Syntax theme file

A theme file is a JSON object. Keys you leave out keep the built-in default. Unknown keys are ignored. When `emphasis` is present and `bold` or `italic` is left out, that role uses the emphasis color. Every heading level shares `heading`. Inline code and the body of a fenced block share `code`. `emphasis` colors the markers (`**`, `_`); `bold` and `italic` color the text inside them. `list` colors the marker, not the item text. `fence` colors the opening and closing fence lines. `comment` colors an HTML comment, markers and text, and defaults to a light gray (`tertiaryLabelColor`).

| Key | What it paints | Default |
|-----|----------------|---------|
| `heading` | ATX heading lines (`#` through `######`) | `systemBlue` |
| `emphasis` | Bold and italic markers | `systemPurple` |
| `bold` | Inner bold text | follows `emphasis` |
| `italic` | Inner italic text | follows `emphasis` |
| `code` | Inline code and fenced code bodies | `systemPink` |
| `link` | Inline links and reference links | `systemTeal` |
| `quote` | Blockquote lines | `systemGray` |
| `list` | List markers | `systemOrange` |
| `fence` | Opening and closing fence lines | `systemBrown` |
| `comment` | HTML comments, markers and text | `tertiaryLabelColor` |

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
  "comment": "tertiaryLabelColor"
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
| Ink | `ink.json` | Navy headings, burgundy code |
| Signal | `signal.json` | Red headings, green code, blue links |
| Hearth | `hearth.json` | Teal headings, coral markers, teal code |

Edit a file and run the demo again to see the change. **Editor theme** (Paper, Mono, Modern, Hearth) still only changes the font, background, and line height. Hearth’s page is cream `#f5dfbb` with brown `#562c2c` text; pair it with the Hearth syntax theme.

### Page appearance

The host sets the editor face. The library reads `textView.font` for emphasis styling and uses `markdownController.presentationBaseFont` as the size that headings scale from. Set that whenever the face changes, so a caret sitting in an H1 cannot become the document-wide size.

```swift
textView.font = font
textView.backgroundColor = background
textView.textColor = text
textView.insertionPointColor = text
textView.markdown.presentationBaseFont = font
```

`Demo/DemoEditorTheme.swift` is the sample: Paper, Mono, Modern, and Hearth set the font, background, body text, and line height, then the syntax theme paints on top.

Presentation features are off by default. Syntax highlighting uses layout-manager temporary attributes for colors, faux-bold stroke, and italic obliqueness. ATX headings also get a modest size scale from the host’s base font — this needs `isRichText = true` (plain-text views use a single document font). `highlightGremlins` only flags deceptive invisibles (NBSP, ZWSP, BOM, bidi controls, etc.) — not everyday Unicode like `—` or `⌘`.

Focus and typewriter scrolling are controller modes (`markdownController.focusMode`, `markdownController.typewriterMode`), not feature flags — the demo exposes them in Settings and the toolbar.

## Behavior sources

Reimplemented from public behavior and written specs — **not** copied from GPL-adjacent app sources or linked against proprietary static libraries:

- **Marked Dingus** — pairing, fence/list/quote Return, indent, paste, list cycle, renumber, emphasis, magic links/footnotes, move paragraph, semantic selection (`MarkdownDingusEditorSpec.md`)
- **nvALT** — task checkboxes, Tab magic-link completion, reference completion, optional `{ }` / `==` / `~~` wraps
- **nvUltra / SmartText public API** — table and header newline, critic-markup wrap/accept/reject, cleanup commands

Not included: live preview, Markdown processors, `nvalt://` wiki link attributes, find-bar UI, or change-tracking as document storage. Syntax colors load from JSON. Font, background, and line height stay with the host.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for tests, pull requests (against `main`), and commit messages.

## License

MIT
