import AppKit

/// Draws invisible characters and marks dangerous gremlins with temporary attributes.
@MainActor
public final class InvisiblesHighlighter {
    public var invisibleColor: NSColor = NSColor.secondaryLabelColor.withAlphaComponent(0.45)
    public var gremlinBackground: NSColor = NSColor.systemRed.withAlphaComponent(0.35)

    private static let invisibleKey = NSAttributedString.Key("MarkdownEditing.Invisible")

    public func clear(in textView: NSTextView) {
        guard let layoutManager = textView.layoutManager else { return }
        let full = NSRange(location: 0, length: (textView.string as NSString).length)
        layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: full)
        layoutManager.removeTemporaryAttribute(Self.invisibleKey, forCharacterRange: full)
    }

    public func refresh(in textView: NSTextView, showInvisibles: Bool, highlightGremlins: Bool) {
        guard let layoutManager = textView.layoutManager else { return }
        let text = textView.string
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: full)
        layoutManager.removeTemporaryAttribute(Self.invisibleKey, forCharacterRange: full)
        guard ns.length > 0 else { return }

        if showInvisibles {
            for i in 0..<ns.length {
                let ch = ns.character(at: i)
                if ch == 32 { // space → mid-dot via foreground hint
                    layoutManager.addTemporaryAttribute(
                        Self.invisibleKey,
                        value: "·",
                        forCharacterRange: NSRange(location: i, length: 1)
                    )
                    layoutManager.addTemporaryAttribute(
                        .foregroundColor,
                        value: invisibleColor,
                        forCharacterRange: NSRange(location: i, length: 1)
                    )
                } else if ch == 9 { // tab
                    layoutManager.addTemporaryAttribute(
                        Self.invisibleKey,
                        value: "→",
                        forCharacterRange: NSRange(location: i, length: 1)
                    )
                    layoutManager.addTemporaryAttribute(
                        .foregroundColor,
                        value: invisibleColor,
                        forCharacterRange: NSRange(location: i, length: 1)
                    )
                } else if ch == 10 || ch == 13 {
                    layoutManager.addTemporaryAttribute(
                        Self.invisibleKey,
                        value: "↵",
                        forCharacterRange: NSRange(location: i, length: 1)
                    )
                }
            }
        }

        if highlightGremlins {
            for i in 0..<ns.length {
                // UTF-16 unit is enough for the BMP gremlins we care about.
                guard let scalar = UnicodeScalar(ns.character(at: i)) else { continue }
                if MarkdownGremlins.isGremlin(scalar) {
                    layoutManager.addTemporaryAttribute(
                        .backgroundColor,
                        value: gremlinBackground,
                        forCharacterRange: NSRange(location: i, length: 1)
                    )
                }
            }
        }
    }
}

/// Invisible / deceptive Unicode that should be called out in Markdown source.
public enum MarkdownGremlins {
    /// Zero-width, bidi controls, NBSP, soft hyphen, line/paragraph separators, BOM.
    public static func isGremlin(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        // Latin-1 invisibles that look like normal spaces/hyphens
        case 0x00A0, // NO-BREAK SPACE
             0x00AD: // SOFT HYPHEN
            return true
        // Zero-width and word-joiners
        case 0x200B, // ZERO WIDTH SPACE
             0x200C, // ZERO WIDTH NON-JOINER
             0x200D, // ZERO WIDTH JOINER
             0x2060, // WORD JOINER
             0xFEFF: // BOM / ZERO WIDTH NO-BREAK SPACE
            return true
        // Direction marks and bidi controls (can reorder text invisibly)
        case 0x200E, 0x200F, // LTR / RTL mark
             0x202A, 0x202B, 0x202C, 0x202D, 0x202E, // embedding / override
             0x2066, 0x2067, 0x2068, 0x2069: // isolates
            return true
        // Line / paragraph separators (not plain \n / \r)
        case 0x2028, 0x2029:
            return true
        default:
            return false
        }
    }
}
