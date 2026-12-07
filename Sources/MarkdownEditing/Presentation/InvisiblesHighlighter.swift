import AppKit

/// Draws invisible characters and marks gremlins with temporary attributes.
@MainActor
public final class InvisiblesHighlighter {
    public var invisibleColor: NSColor = NSColor.secondaryLabelColor.withAlphaComponent(0.45)
    public var gremlinBackground: NSColor = NSColor.systemRed.withAlphaComponent(0.18)
    public var badGremlinBackground: NSColor = NSColor.systemRed.withAlphaComponent(0.45)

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
                let scalar = UnicodeScalar(ns.character(at: i))!
                let ch = Character(scalar)
                if isBadInvisible(scalar) {
                    layoutManager.addTemporaryAttribute(
                        .backgroundColor,
                        value: badGremlinBackground,
                        forCharacterRange: NSRange(location: i, length: 1)
                    )
                } else if !scalar.isASCII, ch != "\t", ch != "\n", ch != "\r" {
                    layoutManager.addTemporaryAttribute(
                        .backgroundColor,
                        value: gremlinBackground,
                        forCharacterRange: NSRange(location: i, length: 1)
                    )
                }
            }
        }
    }

    private func isBadInvisible(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        case 0x200B, 0x200C, 0x200D, 0x2060, 0xFEFF, 0x00AD:
            return true
        default:
            return false
        }
    }
}
