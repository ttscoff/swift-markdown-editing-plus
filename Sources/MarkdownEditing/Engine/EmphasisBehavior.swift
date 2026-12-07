import Foundation

public enum EmphasisBehavior {
    public static func toggleBold(in context: EditingContext) -> TextEdit {
        toggle(marker: context.style.boldDelimiter, in: context)
    }

    public static func toggleItalic(in context: EditingContext) -> TextEdit {
        toggle(marker: context.style.italicDelimiter, in: context)
    }

    public static func insertMarkdownLink(in context: EditingContext) -> TextEdit {
        if context.hasSelection {
            let selected = context.selectedString
            let replacement = "[\(selected)]()"
            let cursor = context.selectedRange.location + (selected as NSString).length + 3
            return TextEdit(
                range: context.selectedRange,
                replacement: replacement,
                selectedRange: NSRange(location: cursor, length: 0)
            )
        }
        let insertion = "[]()"
        return TextEdit.insert(insertion, at: context.selectedRange.location, cursorOffset: 1)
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

    private static func toggle(marker: String, in context: EditingContext) -> TextEdit {
        let markerLen = (marker as NSString).length
        if context.hasSelection {
            let selected = context.selectedString
            if selected.hasPrefix(marker), selected.hasSuffix(marker),
               (selected as NSString).length >= markerLen * 2 {
                let inner = (selected as NSString).substring(
                    with: NSRange(location: markerLen, length: (selected as NSString).length - markerLen * 2)
                )
                return TextEdit(
                    range: context.selectedRange,
                    replacement: inner,
                    selectedRange: NSRange(location: context.selectedRange.location, length: (inner as NSString).length)
                )
            }
            let wrapped = marker + selected + marker
            return TextEdit(
                range: context.selectedRange,
                replacement: wrapped,
                selectedRange: NSRange(
                    location: context.selectedRange.location + markerLen,
                    length: context.selectedRange.length
                )
            )
        }

        // No selection: try unwrap surrounding markers, else insert pair
        let loc = context.selectedRange.location
        let ns = context.text as NSString
        if loc >= markerLen, loc + markerLen <= ns.length {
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
        let pair = marker + marker
        return TextEdit.insert(pair, at: loc, cursorOffset: markerLen)
    }
}
