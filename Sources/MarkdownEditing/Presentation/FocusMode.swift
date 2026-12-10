import AppKit
import Foundation

/// Dim-everything-but-the-current-unit presentation mode.
public enum MarkdownFocusMode: String, Sendable, CaseIterable, Identifiable {
    case off
    case sentence
    case paragraph

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .off: return "Off"
        case .sentence: return "Sentence"
        case .paragraph: return "Paragraph"
        }
    }
}

/// Computes the focused range for a caret/selection.
public enum FocusModeRanges {
    /// Range that should stay bright for `mode`, or `nil` when focus is off / empty.
    public static func focusRange(
        mode: MarkdownFocusMode,
        in text: String,
        selection: NSRange
    ) -> NSRange? {
        guard mode != .off else { return nil }
        let ns = text as NSString
        guard ns.length > 0 else { return nil }
        let loc = min(max(0, selection.location), ns.length)
        // Caret at end of document: still resolve against the last character.
        let probe = min(loc, max(0, ns.length - 1))

        switch mode {
        case .off:
            return nil
        case .paragraph:
            return ns.paragraphRange(for: NSRange(location: probe, length: 0))
        case .sentence:
            return sentenceRange(in: text, containing: probe)
        }
    }

    /// Localized sentence containing `location` (UTF-16).
    public static func sentenceRange(in text: String, containing location: Int) -> NSRange {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard full.length > 0 else { return full }
        let loc = min(max(0, location), max(0, ns.length - 1))

        var found = NSRange(location: loc, length: 0)
        ns.enumerateSubstrings(
            in: full,
            options: [.bySentences, .localized, .substringNotRequired]
        ) { _, substringRange, _, stop in
            // Half-open ranges: do not treat MaxRange as inside this sentence —
            // that index is the first character of the following sentence.
            if NSLocationInRange(loc, substringRange) {
                found = substringRange
                stop.pointee = true
            }
        }
        if found.length == 0 {
            // Fallback: current paragraph when enumeration finds nothing useful.
            found = ns.paragraphRange(for: NSRange(location: loc, length: 0))
        }
        return found
    }
}

/// Applies a dimmed temporary foreground outside the focused range.
@MainActor
public final class FocusModeHighlighter {
    /// Dim used when a host has not chosen a color.
    public static let standardDimColor = NSColor.secondaryLabelColor.withAlphaComponent(0.35)

    public var dimColor: NSColor = standardDimColor

    public func clear(in textView: NSTextView) {
        // Foreground temporary attributes are owned jointly with syntax highlighting;
        // the controller re-paints syntax first, then focus. Clearing here is a no-op
        // unless focus is the only presentation feature.
        guard let layoutManager = textView.layoutManager else { return }
        let full = NSRange(location: 0, length: (textView.string as NSString).length)
        // Only strip dims when turning focus off without a syntax refresh — use a
        // dedicated key so we can clear without wiping syntax colors.
        layoutManager.removeTemporaryAttribute(Self.dimKey, forCharacterRange: full)
    }

    public func refresh(
        in textView: NSTextView,
        mode: MarkdownFocusMode
    ) {
        guard let layoutManager = textView.layoutManager else { return }
        let text = textView.string
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        layoutManager.removeTemporaryAttribute(Self.dimKey, forCharacterRange: full)
        // Also clear any previous focus pass that wrote .foregroundColor dims when
        // syntax highlighting is off — scheduleHighlight re-applies syntax first when on.
        guard mode != .off, full.length > 0 else { return }

        guard let focus = FocusModeRanges.focusRange(
            mode: mode,
            in: text,
            selection: textView.selectedRange()
        ) else { return }

        let dim = dimColor
        // Dim [0, focus) and [focus.end, end) by painting temporary foreground.
        let before = NSRange(location: 0, length: focus.location)
        let afterLoc = NSMaxRange(focus)
        let after = NSRange(location: afterLoc, length: max(0, ns.length - afterLoc))

        for range in [before, after] where range.length > 0 {
            layoutManager.addTemporaryAttribute(
                .foregroundColor,
                value: dim,
                forCharacterRange: range
            )
            layoutManager.addTemporaryAttribute(
                Self.dimKey,
                value: true,
                forCharacterRange: range
            )
        }
    }

    private static let dimKey = NSAttributedString.Key("MarkdownEditing.FocusDim")
}
