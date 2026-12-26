import Foundation

public enum CharacterPairing {
    public struct Options: Sendable {
        public var enableStandardPairs: Bool
        public var enableBracePairing: Bool
        public var enableHighlightWrap: Bool
        public var enableStrikethroughWrap: Bool
        public var enableWikiLinkPairing: Bool
        /// A backtick over a selection that covers more than one line wraps a fenced block.
        public var enableCodeFenceWrap: Bool
        /// Typing `$` over a selection wraps inline math, or a `$$` block for a multi-line or whole-line selection.
        public var enableMathWrap: Bool
        /// After a backtick block wrap, leave the caret at the end of the opening fence.
        public var enableFenceWrapCaretOnOpener: Bool

        public init(
            enableStandardPairs: Bool = true,
            enableBracePairing: Bool = false,
            enableHighlightWrap: Bool = false,
            enableStrikethroughWrap: Bool = false,
            enableWikiLinkPairing: Bool = false,
            enableCodeFenceWrap: Bool = true,
            enableMathWrap: Bool = false,
            enableFenceWrapCaretOnOpener: Bool = true
        ) {
            self.enableStandardPairs = enableStandardPairs
            self.enableBracePairing = enableBracePairing
            self.enableHighlightWrap = enableHighlightWrap
            self.enableStrikethroughWrap = enableStrikethroughWrap
            self.enableWikiLinkPairing = enableWikiLinkPairing
            self.enableCodeFenceWrap = enableCodeFenceWrap
            self.enableMathWrap = enableMathWrap
            self.enableFenceWrapCaretOnOpener = enableFenceWrapCaretOnOpener
        }
    }

    private static let standardPairs: [(Character, Character)] = [
        ("\"", "\""),
        ("'", "'"),
        ("(", ")"),
        ("[", "]"),
        ("`", "`"),
        ("<", ">"),
        ("*", "*"),
        ("_", "_")
    ]

    public static func edit(
        inserting string: String,
        in context: EditingContext,
        options: Options
    ) -> TextEdit? {
        guard string.count == 1, let char = string.first else { return nil }
        let ns = context.text as NSString
        let loc = context.selectedRange.location
        let length = context.utf16Length

        if options.enableHighlightWrap, char == "=", context.hasSelection {
            return wrapSelection("==", "==", in: context)
        }
        if options.enableStrikethroughWrap, char == "~", context.hasSelection {
            return wrapSelection("~~", "~~", in: context)
        }
        if options.enableWikiLinkPairing, char == "[", !context.hasSelection,
           let wiki = wikiLinkPair(in: context) {
            return wiki
        }

        if char == " " {
            return spaceInEmptyPair(in: context, options: options)
        }

        if isClosing(char, options: options),
           !context.hasSelection,
           loc < length,
           ns.character(atUTF16Offset: loc) == char {
            return TextEdit.moveCursor(to: loc + 1)
        }

        if char == "`", options.enableCodeFenceWrap, context.hasSelection,
           selectionWantsBlockWrap(context) {
            return blockWrap(
                marker: "```",
                in: context,
                caretOnOpener: options.enableFenceWrapCaretOnOpener
            )
        }

        if options.enableMathWrap, char == "$", context.hasSelection {
            if selectionWantsBlockWrap(context) {
                return blockWrap(marker: "$$", in: context)
            }
            return wrapSelection("$", "$", in: context)
        }

        guard let closer = closer(for: char, options: options) else { return nil }

        if context.hasSelection {
            return wrapSelection(String(char), String(closer), in: context)
        }

        // Only auto-pair after whitespace / BOL, or Markdown link continuations
        // (`][` reference id, `](` inline URL). Keeps contractions and mid-word
        // * / _ from pairing.
        guard canStartPair(at: loc, inserting: char, in: ns) else {
            return nil
        }

        // Backtick exception: two backticks before cursor → insert single backtick
        if char == "`", loc >= 2 {
            let prev2 = ns.substring(with: NSRange(location: loc - 2, length: 2))
            if prev2 == "``" {
                return nil
            }
        }

        let pair = String(char) + String(closer)
        return TextEdit.insert(pair, at: loc, cursorOffset: 1)
    }

    public static func deleteBackward(in context: EditingContext, options: Options) -> TextEdit? {
        guard !context.hasSelection else { return nil }
        let loc = context.selectedRange.location
        guard loc > 0, loc < context.utf16Length else { return nil }
        let ns = context.text as NSString
        guard let left = ns.character(atUTF16Offset: loc - 1),
              let right = ns.character(atUTF16Offset: loc),
              let expected = closer(for: left, options: options),
              expected == right else {
            return nil
        }
        return TextEdit(
            range: NSRange(location: loc - 1, length: 2),
            replacement: "",
            selectedRange: NSRange(location: loc - 1, length: 0)
        )
    }

    /// True at document start, after whitespace/newline, or for Markdown link
    /// continuations where `[` or `(` follows a closing `]`. Never pairs when a
    /// non-whitespace character is immediately to the right of the caret.
    public static func canStartPair(at location: Int, inserting char: Character, in text: NSString) -> Bool {
        // `|testing` + `[` must not become `[]|testing`.
        if location < text.length {
            // A surrogate (emoji) is a real character, so it blocks pairing.
            guard let next = text.character(atUTF16Offset: location) else {
                return false
            }
            if !next.isWhitespace && !next.isNewline {
                return false
            }
        }

        if location <= 0 { return true }
        guard let prev = text.character(atUTF16Offset: location - 1) else {
            return false
        }
        if prev.isWhitespace || prev.isNewline { return true }
        // [label][id] and [label](url)
        if prev == "]", (char == "[" || char == "(") { return true }
        return false
    }

    /// True at document start, or when the previous character is whitespace/newline.
    public static func canStartPair(at location: Int, in text: NSString) -> Bool {
        canStartPair(at: location, inserting: " ", in: text)
    }

    /// A second `[` closes a wiki link: `[[]]` with the caret between the pairs.
    private static func wikiLinkPair(in context: EditingContext) -> TextEdit? {
        let loc = context.selectedRange.location
        guard loc > 0 else { return nil }
        let ns = context.text as NSString
        guard ns.character(atUTF16Offset: loc - 1) == "[" else { return nil }
        if loc < context.utf16Length, ns.character(atUTF16Offset: loc) == "]" {
            return TextEdit(
                range: NSRange(location: loc - 1, length: 2),
                replacement: "[[]]",
                selectedRange: NSRange(location: loc + 1, length: 0)
            )
        }
        return TextEdit.insert("[]]", at: loc, cursorOffset: 1)
    }

    /// A block wrap is for a selection that spans lines, or that covers one whole line.
    /// Trailing whitespace after the selection still counts as the whole line.
    /// A trailing newline on a partial line does not.
    private static func selectionWantsBlockWrap(_ context: EditingContext) -> Bool {
        selectionCoversMultipleLines(context) || selectionCoversWholeLine(context)
    }

    /// The last selected character sits on a different line than the selection start.
    /// A trailing newline on a single line does not count.
    private static func selectionCoversMultipleLines(_ context: EditingContext) -> Bool {
        let range = context.selectedRange
        guard range.length > 0 else { return false }
        let start = LineHelpers.line(in: context.text, containing: range.location)
        let end = LineHelpers.line(in: context.text, containing: NSMaxRange(range) - 1)
        return start.range.location != end.range.location
    }

    /// The selection starts at the beginning of its line and reaches the end,
    /// ignoring whitespace that remains after the selection.
    private static func selectionCoversWholeLine(_ context: EditingContext) -> Bool {
        let range = context.selectedRange
        guard range.length > 0 else { return false }
        let line = LineHelpers.line(in: context.text, containing: range.location)
        guard range.location == line.range.location else { return false }
        let contentEnd = NSMaxRange(line.contentRange)
        let selectionEnd = NSMaxRange(range)
        if selectionEnd >= contentEnd { return true }
        let ns = context.text as NSString
        let tail = ns.substring(with: NSRange(location: selectionEnd, length: contentEnd - selectionEnd))
        return tail.allSatisfy { $0 == " " || $0 == "\t" }
    }

    /// Surrounds the selection with `marker` lines.
    /// `caretOnOpener` leaves the caret at the end of the opening marker; otherwise the caret sits on the line after the closing marker.
    private static func blockWrap(marker: String, in context: EditingContext, caretOnOpener: Bool = false) -> TextEdit {
        let ns = context.text as NSString
        let range = context.selectedRange
        let selected = context.selectedString
        var prefix = marker + "\n"
        if range.location > 0,
           let previous = ns.character(atUTF16Offset: range.location - 1),
           !previous.isNewline {
            prefix = "\n" + prefix
        }
        let beforeClosing = selected.hasSuffix("\n") || selected.hasSuffix("\r") ? "" : "\n"
        let end = NSMaxRange(range)
        let followingBreak = newlineLength(at: end, in: ns)
        let afterClosing = followingBreak == 0 ? "\n" : ""
        let replacement = prefix + selected + beforeClosing + marker + afterClosing
        let caret: Int
        if caretOnOpener {
            caret = range.location + (prefix as NSString).length - 1
        } else {
            caret = range.location + (replacement as NSString).length + followingBreak
        }
        return TextEdit(
            range: range,
            replacement: replacement,
            selectedRange: NSRange(location: caret, length: 0)
        )
    }

    private static func newlineLength(at location: Int, in text: NSString) -> Int {
        guard location < text.length,
              let character = text.character(atUTF16Offset: location),
              character.isNewline else {
            return 0
        }
        if character == "\r",
           location + 1 < text.length,
           text.character(atUTF16Offset: location + 1) == "\n" {
            return 2
        }
        return 1
    }

    private static func wrapSelection(_ prefix: String, _ suffix: String, in context: EditingContext) -> TextEdit {
        let selected = context.selectedString
        let replacement = prefix + selected + suffix
        let newSelection = NSRange(
            location: context.selectedRange.location + (prefix as NSString).length,
            length: context.selectedRange.length
        )
        return TextEdit(
            range: context.selectedRange,
            replacement: replacement,
            selectedRange: newSelection
        )
    }

    private static func spaceInEmptyPair(in context: EditingContext, options: Options) -> TextEdit? {
        guard !context.hasSelection else { return nil }
        let loc = context.selectedRange.location
        guard loc > 0, loc < context.utf16Length else { return nil }
        let ns = context.text as NSString
        guard let left = ns.character(atUTF16Offset: loc - 1),
              let right = ns.character(atUTF16Offset: loc),
              let expected = closer(for: left, options: options),
              expected == right else {
            return nil
        }
        return TextEdit(
            range: NSRange(location: loc, length: 1),
            replacement: " ",
            selectedRange: NSRange(location: loc + 1, length: 0)
        )
    }

    private static func closer(for open: Character, options: Options) -> Character? {
        if options.enableStandardPairs {
            for (o, c) in standardPairs where o == open {
                return c
            }
        }
        if options.enableBracePairing, open == "{" {
            return "}"
        }
        return nil
    }

    private static func isClosing(_ char: Character, options: Options) -> Bool {
        if options.enableStandardPairs {
            for (_, c) in standardPairs where c == char {
                return true
            }
        }
        if options.enableBracePairing, char == "}" {
            return true
        }
        return false
    }
}
