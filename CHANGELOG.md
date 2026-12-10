# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### New

- **Caret style** sets the insertion caret to a bar, underline, half block, or block, with its own color and blink, steady, or pulse motion. A block is a thick bar that keeps the same width on every letter. Blink hides the caret every half second
- **Image drop** inserts `![name](path)` for a dropped image, relative to the saved document
- **Shift-Command-K** inserts an image link, the same as Command-K with a leading `!`
- **Syntax theme JSON** sets heading, emphasis, bold, italic, code, link, quote, list, and fence colors in one file
- Demo **Syntax theme** picker switches System, Ink, Signal, and Hearth color files
- Demo **Hearth** editor theme uses a cream page and brown text to match the Hearth syntax colors
- **Blockquote level** shortcuts add or remove one quote marker with Shift-Command-> and Shift-Command-<
- **⌘] / ⌘[** indent and outdent the current line or selection

### Changed

- **⌘↩** continues a list, quote, fence, or table row from the end of the current line

### Fixed

- Demo **Settings** gear button opens the settings window
- **⌘W** closes the Settings window when it is the focused window
- **Emoji** no longer stops pairing, wiki titles, selection, or paste
- **Return** adds a table row only under a real table, including tables without outer pipes
- **Table cleanup** keeps alignment colons such as `:---` and `:---:`
- **Shift-Command-L** cycles every line in the selection in one step, and leaves indented paragraphs under a list alone

## [1.0.1] - 2026-12-09

### Changed

- Demo **toolbar** uses menus for Focus, Typewriter, and Insert, and a gear for Settings
- **Command-Return** continues a list, quote, fence, or table from the end of the current line

### New

- **Syntax theme** JSON sets heading, emphasis, bold, italic, code, link, quote, list, and fence colors
- **Blockquote** shortcuts add or remove one level with Shift-Command-> and Shift-Command-<, with a space between markers (`> > text`)
- **HTML comment** shortcut Command-/ wraps the selection, or inserts `<!-- -->` and places the caret inside
- **Comment** highlighting colors `<!-- -->` spans, and syntax theme JSON can set a comment color
- Demo **syntax themes** System, Ink, Signal, and Hearth, plus a Hearth editor theme with a cream page and brown text
- **Indent** shortcuts Command-] and Command-[ indent and outdent the current line or selection
- **Split the selection into one caret per line** with Control-Shift-L.
- **Image drop** inserts ![name](path) for a dropped image, relative to the saved document
- **Shift-Command-K** inserts an image link, the same edit as Command-K with a leading !
- **Plain typing, Return, Tab, delete, and arrows apply at every caret.**
- **Command-click places another caret.**
- **Option-drag selects the on-screen rectangle.**
- **Split into Lines** is in the Markdown menu, on Control-Shift-L.

### Fixed

- **Character pairing** no longer inserts a closer when a non-whitespace character is immediately to the right of the caret
- **Line numbers** stay beside each line while scrolling, including larger headings
- **Typewriter** mode keeps the text clickable and shows an I-beam
- Demo **Settings** gear opens the window, and Command-W closes it when that window is focused
- **Emoji** in the text no longer stops pairing, wiki titles, selection, emphasis, or paste
- **Return** adds an empty table row only under a header and dash separator, including tables without outer pipes
- **Table cleanup** keeps alignment colons such as :--- and :---:
- **Shift-Command-L** cycles every line in the selection at once and leaves indented paragraphs under a list alone

## [1.0.0] - 2026-12-08

### New

- **MarkdownTextView** drop-in NSTextView with Dingus/nvALT/nvUltra typing behaviors
- **Feature flags** for every behavior, bindable to UserDefaults or live closures
- **Forwarding controller** so existing NSTextView subclasses can opt in without swizzling
- **Optional presentation** for syntax coloring, invisibles, gremlins, and line numbers
- **Demo app** with MarkdownTextView, open/save, and all features enabled
- **enableAllFeatures()** helper for turning on every editing flag at once
- **Reference link autocomplete** for ][ usages and definition lines, with auto-trigger
- **Focus mode** dims everything except the current sentence or paragraph
- **Typewriter mode** keeps the caret line at the top (20%), middle, or bottom (20%) of the view
- **Cmd-Return** inserts a plain newline at the end of the paragraph, and Shift-Cmd-Return opens a blank line above it
- **Heading sizes** scale from the editor font
- Demo **Settings** toggles features, style markers, focus, typewriter, and Paper, Mono, and Modern themes
- **tabIndentsListItems** flag so Tab/Shift-Tab indent or outdent list items instead of inserting a tab

### Changed

- **Tab** inserts a tab or soft-tab at the caret outside lists, and indents or outdents a list item when tabIndentsListItems is on

### Improved

- **Bullet and emphasis markers** bindable via UserDefaults or live closures
- **Magic link edits** scroll the caret into view after insert or jump
- Demo **Ref Link** / **Footnote** toolbar actions plus F6/F7 and Ctrl-Cmd-R/F shortcuts
- **Bold and italic** show weight and slant in the syntax highlighter

### Fixed

- **Demo launch** so the window activates when run via swift run
- **Character pairing** so apostrophes and other pairs only insert after whitespace or at line start
- **Character pairing** for `[` and `(` right after `]` so reference and inline links pair
- **Character pairing** no longer inserts a closer when a non-whitespace character is immediately to the right of the caret
- **Task checkbox clicks** with correct hit-testing for text insets
- **Bold/italic toggle** unwraps surrounding markers instead of stacking markup
- **URL paste** after `]:` inserts a bare URL without angle brackets
- **URL paste** inside link parentheses inserts a bare URL without angle brackets
- **Semantic selection** expands from the current caret/selection instead of jumping to the paragraph
- **Code fence detection** so carets before a later fence are not treated as inside it
- **Magic reference/footnote** works from the word at the caret, not only an explicit selection
- **Jump to definition** lands on the definition line instead of the blank line above
- **Return** in the middle of a list, quote, or indented continuation splits at the caret instead of jumping to the end of the line
- **Return** at the start of a list, quote, heading, fence, or table no longer skips to the end of the line
- **Empty headings** lose their marker on Return, and a blank indented line starts the next line at column 0
- **Syntax highlighting** updates as you type and stays inside inline code, matched fences, and complete links
- **Heading font** no longer becomes the document face when the caret sits in a heading
- **Gremlin highlighting** marks zero-width, bidi, and other invisible characters, not ordinary non-ASCII text
- **Tab** reaches the text view instead of moving SwiftUI focus

[Unreleased]: https://github.com/ttscoff/swift-markdown-editing-plus/commits/main

[1.0.1]: https://github.com/ttscoff/swift-markdown-editing-plus/releases/tag/v1.0.1
[1.0.0]: https://github.com/ttscoff/swift-markdown-editing-plus/releases/tag/v1.0.0
