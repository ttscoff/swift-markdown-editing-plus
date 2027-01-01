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
- Demo **Syntax theme** picker switches System, Paper, Ink, and Signal color files
- **Blockquote level** shortcuts add or remove one quote marker with Shift-Command-> and Shift-Command-<
- **⌘] / ⌘[** indent and outdent the current line or selection

### Changed

- **Syntax highlighting** draws inline code, fenced code, and fence lines in a monospaced font
- Demo **Hearth** editor theme and syntax theme are removed
- **⌘↩** continues a list, quote, fence, or table row from the end of the current line

### Fixed

- **Completion** inserts the closing `]` again when a suggestion is chosen, and `]: ` for a footnote definition at the start of a line
- Demo **Paper** theme is a light page in New York at 17 points, with gray headings, a centered measure, and paragraph focus
- Demo **Settings** gear button opens the settings window
- **⌘W** closes the Settings window when it is the focused window
- **Emoji** no longer stops pairing, wiki titles, selection, or paste
- **Return** adds a table row only under a real table, including tables without outer pipes
- **Table cleanup** keeps alignment colons such as `:---` and `:---:`
- **Shift-Command-L** cycles every line in the selection in one step, and leaves indented paragraphs under a list alone

## [1.0.10] - 2027-01-01

### Fixed

- Pasting a **URL** after `](` inserts the bare URL instead of wrapping it in angle brackets, even before the closing parenthesis

## [1.0.9] - 2026-12-26

### Changed

- Selecting a **whole line** and typing a backtick wraps a fenced code block, and trailing spaces after the selection still count

### New

- Typing **$** over a selection wraps inline math, and a whole line or several lines wrap a $$ block
- **mathWrap** starts off and can be turned on to wrap selections with $
- Typing a language after an opening **fence** offers GitHub Linguist names and aliases
- Choosing a **fence language** inserts that identifier and leaves the caret after it

### Improved

- Fence lines recognize languages such as **c++** and **c#**

## [1.0.8] - 2026-12-11

### Changed

- A host app can use the library with a minimum of **macOS 12**

## [1.0.7] - 2026-12-11

### Changed

- **Option-Command-Up** in a table selects the cell between the pipes after the sentence and before the row, and a sentence or paired characters stay inside that cell

## [1.0.6] - 2026-12-11

### Changed

- **Accept** and **Reject** change every CriticMarkup mark a selection touches, or the mark at the caret when nothing is selected
- **Control-Command-Left** and **Control-Command-Right** move the current table column, including its alignment marker, and still indent or outdent outside a table
- **Return** on a table row whose cells are only whitespace stays on that row
- **Return** on a line that is only an indent clears those spaces and stays there
- Pasting a **URL** wraps any scheme, so a hook:// link is wrapped the same way as https://

### New

- **CriticMarkup** is colored: additions in green, deletions struck through, highlights and comments in their existing colors, and a substitution splits the old side from the new
- **Accept All** and **Reject All** change every CriticMarkup mark in the document
- The demo **Edit** menu has a CriticMarkup submenu for wrapping, accepting, and rejecting
- Typing **backtick** over a multi-line selection wraps a fenced code block and leaves the caret on the line after the closing fence. A single line, including its trailing newline, still wraps as inline code
- The demo starter lists **table editing** shortcuts in a table, and table editing stays off until Settings

### Improved

- Removing the boxes keeps each line's own **bullet**

### Fixed

- **Option-Command-T** turns every selected line into a task, and removes the boxes when every line is already a task. A mix becomes tasks, and a line that is already a task stays as it is. A blank line and a line inside a fence stay as they are
- **Shift-Command-Return** in a table inserts a piped row when the caret is past the closing pipe
- **Option-Command-Up** selects the whole list item, including indented continuation lines, before the rest of the list
- **Option-Command-Up** matches paired characters only on the current line, and brackets inside backticks stay inside the code span
- The demo **text view** takes keyboard focus when the window opens

## [1.0.5] - 2026-12-10

### Changed

- **Return** in table editing moves to the first cell of the next row, skipping the alignment row

### New

- **Option-Command-Right** moves to the start of the next sentence, and Option-Command-Left moves to the start of this sentence or the previous one when the caret is already there. On by default
- **Command-D** checks every selected task line, and clears them when every box is already checked. A mix is checked, and the next press clears them. A task inside a code fence is left alone. On by default
- Detected **tables** draw in a monospaced face when syntax highlighting is on, so padded columns stay aligned. On by default
- With **table editing** on, Command-Return inserts a blank row below the current row and Shift-Command-Return inserts one above. The alignment row stays under the header

### Improved

- **Tab** on a line that is only an opening pipe and a word inserts the next pipe and the closing pipe, and further tabs add columns
- **Table padding** follows the alignment row, so a ---: column is right-aligned and a :---: column is centered. Cleanup and live realignment both do this

### Fixed

- **Keyboard symbols** and emoji stay visible when the face has no glyph for them, drawn with Apple Symbols and then Apple Color Emoji
- The demo has a **bundle id** and reports the text view as the focused accessibility element, so a completion tool can find the caret
- Switching a **table** to that monospaced face no longer draws the wrong glyphs
- A **reference label** you are still typing is not offered as its own completion, so the next letter stays inside the brackets

## [1.0.4] - 2026-12-10

### Changed

- A **definition line** offers labels used as `[label]` with no second pair of brackets, and skips task checkboxes
- **Cleanup Tables** keeps an escaped pipe inside one cell while it pads columns.

### New

- **Syntax highlighting** colors `[label]` as a link when a definition with the same label exists, ignoring case and extra spaces
- **Table editing** ships off, so Tab and Return stay as they are until a host turns it on.
- **Tab** moves to the next cell of an outer-pipe table, and **Shift-Tab** moves back.
- **Tab** in the last cell adds a column to every row of the table.
- **Return** moves down a table, inserts the alignment row, and leaves an empty last row.
- **Table editing** handles Tab and Return in the demo's Typing flags when the flag is on.
- Pasting **HTML** with a heading, list, quote, code block, table, or rule inserts Markdown, and a bold word or a plain paragraph stays plain text
- A multi-line paste on a **blockquote** keeps that line's quote prefix on every later line
- Typing a second `[` wraps a **wiki link** as `[[]]` and leaves the caret between the pairs
- **Spell checking** turns off inside inline code and fenced blocks, and comes back when the caret leaves
- **Syntax colors** cover strikethrough, highlight, wiki links, thematic breaks, and table pipes
- A **file drop** callback can insert its own Markdown, and image files still use an image link when that callback is blank

### Fixed

- **Table alignment** pads each column to the dash run, including the colons, so the pipes line up.
- **Cleanup Tables** keeps emoji and other non-BMP text intact when it aligns a row.
- **Tab** in a table starts from the opening pipe, and still leaves the indent alone.
- **Return** on an empty row under a separator leaves the table.
- **Tab** treats the pipe between two cells as the start of the next cell.
- The page no longer **scrolls** when the caret line is already visible
- The demo **Paper** column no longer jitters when the scrollbar appears
- Typing in a **fenced block** or inline code uses the monospaced face immediately, instead of a wrong glyph until you press space

## [1.0.3] - 2026-12-09

### Changed

- **Syntax highlighting** draws inline code, fenced code, and fence lines in a monospaced font
- Demo **Paper** is a light page in New York at 17 points, with gray headings, a centered measure, a gray selection, the Paper syntax theme, and paragraph focus
- Demo **Hearth** editor theme and syntax theme are removed

### New

- **Focus** dim color can be set on the controller
- Demo **Paper** syntax theme uses gray headings and terracotta links

### Fixed

- Choosing a **completion** inserts the closing `]` again
- A **footnote definition** at the start of a line inserts `]: ` when its id is chosen
- **Typewriter** mode keeps the host's side margins when the text inset changes

## [1.0.2] - 2026-12-09

### Changed

- **Block caret** keeps one width on every letter, so a proportional font does not resize it

### New

- **Shift-Left and Shift-Right** select at every caret. Option-Shift selects a word, Command-Shift selects to the line ends, and the selection stops at the line break.
- **Shortcuts** can be replaced or cleared. The chords in the table stay the defaults.
- **Settings** records a shortcut for each command, and Clear gives that key back.
- **HTML tag closing** fills in the nearest open tag when you type / right after <.
- **Caret style** draws the insertion caret as a bar, underline, half block, or block, with its own color and blink, steady, or pulse motion
- **Caret style editor** is a SwiftUI form a host can bind to shape, color, and motion
- Demo **Caret** settings choose the insertion caret's shape, color, and motion
- **Caret style** sets the insertion caret to a bar, underline, half block, or block, with its own color. The system bar stays until a host sets a style.
- **Caret motion** is blink, steady, or pulse. Blink hides the caret for half a second. Pulse fades over one second and stays steady when Reduce Motion is on.
- A **block caret** is a thick bar that keeps the same width on every letter. A half block is half that thickness, and both draw at 50% opacity.
- An **underline caret** is as wide as the next character.
- Extra carets share the **caret style** with the main caret.
- Demo **Settings** includes a Caret section for shape, color, and motion.

### Fixed

- **Blockquote shortcuts** stay greater-than and less-than when recorded again.
- **HTML tag closing** still finds the open tag when an attribute contains an emoji, and leaves the start of a comment alone.
- **HTML tag closing** ignores a tag that only appears inside an unfinished attribute.
- **Increase heading** still works with Option-Command-Plus.
- **Caret blink** clears a wide caret when the main range is a selection
- **HTML tag closing** still sees a comment or code span after an unfinished tag whose quote has closed.
- **Caret** redraws only when its blink phase changes, and a style change hops to the main actor without assuming it is already there
- **Caret** stops pulsing when the editor configuration is replaced
- **HTML tag closing** does not close a tag while the caret is in a comment, code span, or fence that follows an unfinished tag.
- **Caret** clears the old block when the insertion point moves, and Pulse starts when a bound style redraws
- **Caret blink** hides and shows the caret every half second
- **Caret** draws the whole underline and block instead of a one-point sliver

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

[1.0.10]: https://github.com/ttscoff/swift-markdown-editing-plus/releases/tag/v1.0.10
[1.0.9]: https://github.com/ttscoff/swift-markdown-editing-plus/releases/tag/v1.0.9
[1.0.8]: https://github.com/ttscoff/swift-markdown-editing-plus/releases/tag/v1.0.8
[1.0.7]: https://github.com/ttscoff/swift-markdown-editing-plus/releases/tag/v1.0.7
[1.0.6]: https://github.com/ttscoff/swift-markdown-editing-plus/releases/tag/v1.0.6
[1.0.5]: https://github.com/ttscoff/swift-markdown-editing-plus/releases/tag/v1.0.5
[1.0.4]: https://github.com/ttscoff/swift-markdown-editing-plus/releases/tag/v1.0.4
[1.0.3]: https://github.com/ttscoff/swift-markdown-editing-plus/releases/tag/v1.0.3
[1.0.2]: https://github.com/ttscoff/swift-markdown-editing-plus/releases/tag/v1.0.2
[1.0.1]: https://github.com/ttscoff/swift-markdown-editing-plus/releases/tag/v1.0.1
[1.0.0]: https://github.com/ttscoff/swift-markdown-editing-plus/releases/tag/v1.0.0
