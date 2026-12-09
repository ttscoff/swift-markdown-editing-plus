import Foundation

public enum BlockquoteBehavior {
    private struct Change {
        var range: NSRange
        var replacement: String
        var delta: Int
        var indentLength: Int
    }

    /// Adds or removes one blockquote marker per `delta` on every line the selection touches.
    /// Positive `delta` wraps. Negative `delta` peels markers. A plain line is left alone when decreasing.
    public static func adjustLevel(in context: EditingContext, delta: Int) -> TextEdit? {
        guard delta != 0 else { return nil }
        let ns = context.text as NSString
        let selection = context.selectedRange
        let ranges = affectedLineRanges(in: context)

        var changes: [Change] = []
        for range in ranges {
            let info = LineHelpers.line(in: context.text, containing: range.location)
            guard let newContent = adjustedContent(info.content, delta: delta) else { continue }
            let trailing = info.hasTrailingNewline ? "\n" : ""
            let replacement = newContent + trailing
            let original = ns.substring(with: info.range)
            if replacement == original { continue }
            changes.append(Change(
                range: info.range,
                replacement: replacement,
                delta: (replacement as NSString).length - info.range.length,
                indentLength: (info.indent as NSString).length
            ))
        }
        guard let first = changes.first, let last = changes.last else { return nil }

        let fullRange = NSRange(location: first.range.location, length: NSMaxRange(last.range) - first.range.location)
        var rebuilt = ""
        var cursor = fullRange.location
        for change in changes {
            if change.range.location > cursor {
                rebuilt += ns.substring(with: NSRange(
                    location: cursor,
                    length: change.range.location - cursor
                ))
            }
            rebuilt += change.replacement
            cursor = NSMaxRange(change.range)
        }
        if cursor < NSMaxRange(fullRange) {
            rebuilt += ns.substring(with: NSRange(
                location: cursor,
                length: NSMaxRange(fullRange) - cursor
            ))
        }

        let start = map(selection.location, changes: changes, fallback: ns.length)
        let end = map(NSMaxRange(selection), changes: changes, fallback: ns.length)
        return TextEdit(
            range: fullRange,
            replacement: rebuilt,
            selectedRange: NSRange(location: start, length: max(0, end - start))
        )
    }

    private static func adjustedContent(_ content: String, delta: Int) -> String? {
        var current = content
        if delta > 0 {
            for _ in 0..<delta {
                let indent = LineHelpers.leadingWhitespace(of: current)
                let body = LineHelpers.stripLeadingWhitespace(current)
                current = indent + "> " + body
            }
            return current
        }
        var changed = false
        for _ in 0..<(-delta) {
            guard LineHelpers.blockquotePrefix(of: current) != nil else { break }
            current = removeOneLevel(current)
            changed = true
        }
        return changed ? current : nil
    }

    private static func removeOneLevel(_ content: String) -> String {
        let indent = LineHelpers.leadingWhitespace(of: content)
        var body = LineHelpers.stripLeadingWhitespace(content)
        if body.hasPrefix("> ") {
            body = String(body.dropFirst(2))
        } else if body.hasPrefix(">") {
            body = String(body.dropFirst())
            if body.hasPrefix(" ") {
                body = String(body.dropFirst())
            }
        }
        return indent + body
    }

    private static func affectedLineRanges(in context: EditingContext) -> [NSRange] {
        let ns = context.text as NSString
        let selection = context.selectedRange
        let startLine = LineHelpers.line(in: context.text, containing: selection.location)
        let endLocation = max(selection.location, NSMaxRange(selection) - (selection.length > 0 ? 1 : 0))
        let endLine = LineHelpers.line(in: context.text, containing: endLocation)

        var ranges: [NSRange] = []
        var pos = startLine.range.location
        while pos <= endLine.range.location, pos < ns.length {
            let info = LineHelpers.line(in: context.text, containing: pos)
            ranges.append(info.range)
            let next = NSMaxRange(info.range)
            if next <= pos { break }
            if info.range.location >= endLine.range.location { break }
            pos = next
        }
        if ranges.isEmpty {
            ranges = [startLine.range]
        }
        return ranges
    }

    /// Maps a document index through edits that insert or remove a marker at the end of each line's indent.
    private static func map(_ position: Int, changes: [Change], fallback: Int) -> Int {
        var shift = 0
        for change in changes {
            if NSMaxRange(change.range) <= position {
                shift += change.delta
                continue
            }
            guard position >= change.range.location, position < NSMaxRange(change.range) else {
                break
            }
            let offset = position - change.range.location
            let moved = offset >= change.indentLength ? offset + change.delta : offset
            let contentLength = max(0, change.range.length + change.delta)
            let newlineLength = change.replacement.hasSuffix("\n") ? 1 : 0
            let limit = max(0, contentLength - newlineLength)
            let clamped = min(max(0, moved), limit)
            return change.range.location + shift + clamped
        }
        return min(max(0, position + shift), fallback + max(0, changes.reduce(0) { $0 + $1.delta }))
    }
}
