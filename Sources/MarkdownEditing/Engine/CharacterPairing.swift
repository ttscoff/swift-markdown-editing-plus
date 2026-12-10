import Foundation

public enum CharacterPairing {
    public struct Options: Sendable {
        public var enableStandardPairs: Bool
        public var enableBracePairing: Bool
        public var enableHighlightWrap: Bool
        public var enableStrikethroughWrap: Bool
        public var enableWikiLinkPairing: Bool

        public init(
            enableStandardPairs: Bool = true,
            enableBracePairing: Bool = false,
            enableHighlightWrap: Bool = false,
            enableStrikethroughWrap: Bool = false,
            enableWikiLinkPairing: Bool = false
        ) {
            self.enableStandardPairs = enableStandardPairs
            self.enableBracePairing = enableBracePairing
            self.enableHighlightWrap = enableHighlightWrap
            self.enableStrikethroughWrap = enableStrikethroughWrap
            self.enableWikiLinkPairing = enableWikiLinkPairing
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
