# Contributing

Pull requests go to **`main`**. There is no development branch yet.

## Tests

Behavior changes need a test. Add it under `Tests/MarkdownEditingTests` as an `XCTestCase`, with `@testable import MarkdownEditing`. Name the method for the behavior (`testNoPairWhenCharacterTouchesCaretOnRight`), and keep one case per method.

Most typing behavior is a pure function. Build an `EditingContext` (document text and selected range) and assert the `TextEdit` that comes back: replacement string, replaced range, and the caret or selection afterward. `CharacterPairingTests` and `NewlineBehaviorTests` are the pattern. Prefer that over driving an `NSTextView` when the engine already returns an edit.

Use an `NSTextView` only when the change is AppKit-side: layout, scrolling, the ruler, temporary attributes, or a controller property. `SyntaxThemeTests.testControllerAppliesSyntaxColors` is an example. Those tests need a Mac.

Run the suite before opening the pull request:

```bash
swift test
swift test --filter CharacterPairingTests
```

The package targets macOS 12. `swift test` is enough; the demo app is not part of the suite.

## Pull requests

- One change per pull request. A bug fix and an unrelated feature should be two requests.
- Open the request against `main`.
- Describe what a user of the library or the demo would notice. Link an issue if there is one.
- Include the test that covers the change, or say why a test is not practical (a cursor-rect or hit-testing fix, for example).
- Run `swift test` and mention that it passed.
- Leave formatting, renaming, and drive-by cleanup out unless that is the whole request.

## Commit messages

The subject is one line, under 60 characters, and says what the commit does. No prefix, no emoji.

Leave a blank line, then one line per user-facing change. Start each of those lines with a tag. Bold the thing the line is about so a changelog scan can find it. Do not wrap a tagged line.

```
Skip pairing when text follows the caret

@fixed **Character pairing** no longer inserts a closer when a non-whitespace character is immediately to the right of the caret
```

Tags:

| Tag | Use it when |
|-----|-------------|
| `@new` | Something a user can do now that they could not do before |
| `@fixed` | Something that was wrong now works |
| `@changed` | Existing behavior works differently |
| `@improved` | The same behavior is better |
| `@breaking` | Existing callers have to update |

Tag only what a user of the library or the demo would notice. Implementation notes go after the tagged lines, or on their own lines, with no tag. Documentation-only edits get no tag. If the commit is docs alone, the subject line is enough.

Straight quotes and ASCII punctuation. No curly quotes, no emoji.

A subject that starts with `WIP:` is unfinished. Fold those notes into the real commit message instead of leaving them as the release note.
