import Foundation

public enum EmphasisBehavior {
    public static func toggleBold(in context: EditingContext) -> TextEdit {
        toggle(isBold: true, in: context)
    }

    public static func toggleItalic(in context: EditingContext) -> TextEdit {
        toggle(isBold: false, in: context)
    }

    public static func insertMarkdownLink(in context: EditingContext, image: Bool = false) -> TextEdit {
        let bang = image ? "!" : ""
        let bangLength = (bang as NSString).length
        if context.hasSelection {
            let selected = context.selectedString
            let replacement = "\(bang)[\(selected)]()"
            let cursor = context.selectedRange.location + bangLength + (selected as NSString).length + 3
            return TextEdit(
                range: context.selectedRange,
                replacement: replacement,
                selectedRange: NSRange(location: cursor, length: 0)
            )
        }
        let insertion = "\(bang)[]()"
        return TextEdit.insert(
            insertion,
            at: context.selectedRange.location,
            cursorOffset: bangLength + 1
        )
    }

    public static func adjustHeadingLevel(in context: EditingContext, delta: Int) -> TextEdit? {
        let line = LineHelpers.line(in: context.text, containing: context.selectedRange.location)
        let indent = line.indent
        var body = LineHelpers.stripLeadingWhitespace(line.content)
        var level = 0
        while body.hasPrefix("#") {
            level += 1
            body = String(body.dropFirst())
        }
        if body.hasPrefix(" ") {
            body = String(body.dropFirst())
        }
        let newLevel = min(6, max(0, level + delta))
        let newContent: String
        if newLevel == 0 {
            newContent = indent + body
        } else {
            newContent = indent + String(repeating: "#", count: newLevel) + " " + body
        }
        let trailing = line.hasTrailingNewline ? "\n" : ""
        let cursorOffset = min(
            context.selectedRange.location - line.range.location,
            (newContent as NSString).length
        )
        return TextEdit(
            range: line.range,
            replacement: newContent + trailing,
            selectedRange: NSRange(location: line.range.location + max(0, cursorOffset), length: 0)
        )
    }

    // MARK: - Toggle

    private static func toggle(isBold: Bool, in context: EditingContext) -> TextEdit {
        let preferred = isBold ? context.style.boldDelimiter : context.style.italicDelimiter
        let contentRange: NSRange
        if context.hasSelection {
            contentRange = context.selectedRange
        } else if let word = wordRange(at: context.selectedRange.location, in: context.text) {
            contentRange = word
        } else {
            // Empty caret with no word: insert a marker pair.
            return TextEdit.insert(
                preferred + preferred,
                at: context.selectedRange.location,
                cursorOffset: (preferred as NSString).length
            )
        }

        if let unwrap = unwrap(isBold: isBold, contentRange: contentRange, in: context) {
            return unwrap
        }

        return wrap(marker: preferred, contentRange: contentRange, in: context)
    }

    private static func wrap(marker: String, contentRange: NSRange, in context: EditingContext) -> TextEdit {
        let ns = context.text as NSString
        let selected = ns.substring(with: contentRange)
        let markerLen = (marker as NSString).length
        let replacement = marker + selected + marker
        return TextEdit(
            range: contentRange,
            replacement: replacement,
            selectedRange: NSRange(
                location: contentRange.location + markerLen,
                length: contentRange.length
            )
        )
    }

    /// Removes surrounding emphasis if present. Handles selection that includes
    /// markers, or markers immediately outside the content range.
    private static func unwrap(
        isBold: Bool,
        contentRange: NSRange,
        in context: EditingContext
    ) -> TextEdit? {
        let ns = context.text as NSString
        let markers = candidateMarkers(isBold: isBold, style: context.style)

        // 1. Selection / content already includes matching markers.
        for marker in markers {
            let markerLen = (marker as NSString).length
            guard contentRange.length >= markerLen * 2 else { continue }
            let prefix = ns.substring(with: NSRange(location: contentRange.location, length: markerLen))
            let suffix = ns.substring(
                with: NSRange(
                    location: NSMaxRange(contentRange) - markerLen,
                    length: markerLen
                )
            )
            if prefix == marker, suffix == marker {
                // Avoid treating `****` as italic `*` pairs when toggling italic.
                if !isBold, markerLen == 1, looksLikeBoldRun(
                    around: contentRange,
                    markerChar: marker.first!,
                    in: ns
                ) {
                    continue
                }
                let innerLen = contentRange.length - markerLen * 2
                let inner = ns.substring(
                    with: NSRange(location: contentRange.location + markerLen, length: innerLen)
                )
                return TextEdit(
                    range: contentRange,
                    replacement: inner,
                    selectedRange: NSRange(location: contentRange.location, length: innerLen)
                )
            }
        }

        // 2. Markers immediately outside the content range (typical Cmd-B on selected word).
        for marker in markers {
            let markerLen = (marker as NSString).length
            guard contentRange.location >= markerLen,
                  NSMaxRange(contentRange) + markerLen <= ns.length else {
                continue
            }
            let before = ns.substring(
                with: NSRange(location: contentRange.location - markerLen, length: markerLen)
            )
            let after = ns.substring(
                with: NSRange(location: NSMaxRange(contentRange), length: markerLen)
            )
            guard before == marker, after == marker else { continue }

            if !isBold, markerLen == 1 {
                // Don't strip one `*` from `**word**` when toggling italic.
                let leftExtra = contentRange.location >= markerLen + 1
                    && ns.character(atUTF16Offset: contentRange.location - markerLen - 1) == marker.first
                let rightExtra = NSMaxRange(contentRange) + markerLen < ns.length
                    && ns.character(atUTF16Offset: NSMaxRange(contentRange) + markerLen) == marker.first
                if leftExtra || rightExtra {
                    continue
                }
            }

            if isBold, markerLen == 2 {
                // Prefer stripping a full bold run even if more markers exist.
            }

            let envelope = NSRange(
                location: contentRange.location - markerLen,
                length: contentRange.length + markerLen * 2
            )
            let inner = ns.substring(with: contentRange)
            return TextEdit(
                range: envelope,
                replacement: inner,
                selectedRange: NSRange(location: envelope.location, length: contentRange.length)
            )
        }

        // 3. Empty pair under caret: `**|**` or `_|_`
        if !context.hasSelection {
            let loc = context.selectedRange.location
            for marker in markers {
                let markerLen = (marker as NSString).length
                guard loc >= markerLen, loc + markerLen <= ns.length else { continue }
                let before = ns.substring(with: NSRange(location: loc - markerLen, length: markerLen))
                let after = ns.substring(with: NSRange(location: loc, length: markerLen))
                if before == marker, after == marker {
                    return TextEdit(
                        range: NSRange(location: loc - markerLen, length: markerLen * 2),
                        replacement: "",
                        selectedRange: NSRange(location: loc - markerLen, length: 0)
                    )
                }
            }
        }

        return nil
    }

    private static func candidateMarkers(
        isBold: Bool,
        style: MarkdownEditingStyle
    ) -> [String] {
        if isBold {
            let preferred = style.boldDelimiter
            let alternate = preferred == "**" ? "__" : "**"
            return [preferred, alternate]
        }
        let preferred = style.italicDelimiter
        let alternate = preferred == "_" ? "*" : "_"
        return [preferred, alternate]
    }

    private static func looksLikeBoldRun(
        around range: NSRange,
        markerChar: Character,
        in ns: NSString
    ) -> Bool {
        // Selected `*word*` that is really part of `**word**`.
        guard range.location >= 1, NSMaxRange(range) < ns.length else { return false }
        guard let left = ns.character(atUTF16Offset: range.location - 1),
              let right = ns.character(atUTF16Offset: NSMaxRange(range)) else {
            return false
        }
        return left == markerChar && right == markerChar
    }

    private static func wordRange(at location: Int, in text: String) -> NSRange? {
        let ns = text as NSString
        let length = ns.length
        guard length > 0 else { return nil }
        let loc = min(max(0, location), length)
        let idx = loc == length ? loc - 1 : loc
        let letters = CharacterSet.alphanumerics.union(.init(charactersIn: "_-'"))
        var start = idx
        while start > 0 {
            guard let ch = ns.unicodeScalar(at: start - 1), letters.contains(ch) else { break }
            start -= 1
        }
        var end = idx
        // If caret is on a non-word char, don't expand.
        if loc < length {
            let isLetter = ns.unicodeScalar(at: loc).map { letters.contains($0) } ?? false
            if !isLetter, start == idx {
                // Caret between words or on punctuation — no word to wrap.
                let prevIsLetter = loc > 0
                    && (ns.unicodeScalar(at: loc - 1).map { letters.contains($0) } ?? false)
                if prevIsLetter {
                    // Use word to the left (caret at end of word).
                    end = loc
                    return NSRange(location: start, length: end - start)
                }
                return nil
            }
        }
        while end < length {
            guard let ch = ns.unicodeScalar(at: end), letters.contains(ch) else { break }
            end += 1
        }
        let range = NSRange(location: start, length: end - start)
        return range.length > 0 ? range : nil
    }
}
