import Foundation

public enum TaskLists {
    public static func toggleMarker(in context: EditingContext) -> TextEdit? {
        let line = LineHelpers.line(in: context.text, containing: context.selectedRange.location)
        if LineHelpers.locationIsInsideFence(in: context.text, location: context.selectedRange.location) {
            return nil
        }
        let indent = line.indent
        let bullet = context.style.unorderedBullet.rawValue
        let newContent: String

        if let match = LineHelpers.listMatch(in: line.content) {
            switch match.kind {
            case .task:
                // Remove checkbox, keep bullet list
                newContent = indent + "\(bullet) " + match.content
            case .unordered(let b):
                newContent = indent + "\(b) [ ] " + match.content
            case .ordered(_, let delim):
                if case .ordered(let number, _) = match.kind {
                    newContent = indent + "\(bullet) [ ] " + match.content
                    _ = number
                    _ = delim
                } else {
                    newContent = indent + "\(bullet) [ ] " + match.content
                }
            }
        } else {
            let body = LineHelpers.stripLeadingWhitespace(line.content)
            newContent = indent + "\(bullet) [ ] " + body
        }

        let trailing = line.hasTrailingNewline ? "\n" : ""
        return TextEdit(
            range: line.range,
            replacement: newContent + trailing,
            selectedRange: NSRange(
                location: line.range.location + (newContent as NSString).length,
                length: 0
            )
        )
    }

    /// Check every task line the selection covers.
    /// When every one of those boxes is already checked, clear them instead.
    /// A plain line, or a task inside a fence, is left as it is. Nil when the
    /// selection covers no task line.
    public static func markDone(in context: EditingContext) -> TextEdit? {
        let lines = coveredLines(in: context)
        let tasks = lines.filter { isTaskLine($0, in: context.text) }
        guard !tasks.isEmpty else { return nil }
        let markChecked = tasks.contains { task in
            guard let match = LineHelpers.listMatch(in: task.content),
                  case .task(let checked, _) = match.kind else {
                return false
            }
            return !checked
        }

        let ns = context.text as NSString
        let start = lines[0].range.location
        let end = NSMaxRange(lines[lines.count - 1].range)
        let span = NSRange(location: start, length: end - start)
        let replacement = lines.map { line -> String in
            let original = ns.substring(with: line.range)
            return rewritten(line, original: original, markChecked: markChecked, in: context.text)
        }.joined()
        guard replacement != ns.substring(with: span) else { return nil }
        return TextEdit(range: span, replacement: replacement, selectedRange: context.selectedRange)
    }

    /// Toggle checkbox at a character index (click on `[ ]` / `[x]`).
    public static func toggleCheckbox(at location: Int, in context: EditingContext) -> TextEdit? {
        let line = LineHelpers.line(in: context.text, containing: location)
        guard let match = LineHelpers.listMatch(in: line.content),
              case .task(let checked, let bullet) = match.kind,
              let boxRange = checkboxRange(in: line) else {
            return nil
        }
        // Allow a little slack so clicks on the brackets still count.
        let hit = NSRange(location: boxRange.location, length: boxRange.length)
        guard location >= hit.location, location < NSMaxRange(hit) || location == NSMaxRange(hit) else {
            return nil
        }
        let box = checked ? "[ ]" : "[x]"
        let newContent = line.indent + "\(bullet) \(box) " + match.content
        let trailing = line.hasTrailingNewline ? "\n" : ""
        return TextEdit(
            range: line.range,
            replacement: newContent + trailing,
            selectedRange: context.selectedRange
        )
    }

    /// Absolute UTF-16 range of the `[ ]` / `[x]` / `[X]` token on a task line.
    public static func checkboxRange(in line: LineInfo) -> NSRange? {
        let indentLength = (line.indent as NSString).length
        let body = LineHelpers.stripLeadingWhitespace(line.content) as NSString
        guard let regex = try? NSRegularExpression(pattern: #"^[-*+]\s+(\[[ xX]\])"#),
              let match = regex.firstMatch(
                in: body as String,
                range: NSRange(location: 0, length: body.length)
              ),
              match.numberOfRanges >= 2 else {
            return nil
        }
        let boxInBody = match.range(at: 1)
        return NSRange(
            location: line.range.location + indentLength + boxInBody.location,
            length: boxInBody.length
        )
    }

    private static func coveredLines(in context: EditingContext) -> [LineInfo] {
        let ns = context.text as NSString
        let selection = context.selectedRange
        let startLine = LineHelpers.line(in: context.text, containing: selection.location)
        let endLocation = max(selection.location, NSMaxRange(selection) - (selection.length > 0 ? 1 : 0))
        let endLine = LineHelpers.line(in: context.text, containing: endLocation)
        var lines: [LineInfo] = []
        var pos = startLine.range.location
        while pos <= endLine.range.location && pos < ns.length {
            let info = LineHelpers.line(in: context.text, containing: pos)
            lines.append(info)
            let next = NSMaxRange(info.range)
            if next <= pos { break }
            if info.range.location >= endLine.range.location { break }
            pos = next
        }
        if lines.isEmpty {
            lines = [startLine]
        }
        return lines
    }

    private static func isTaskLine(_ line: LineInfo, in text: String) -> Bool {
        guard !LineHelpers.locationIsInsideFence(in: text, location: line.range.location),
              let match = LineHelpers.listMatch(in: line.content),
              case .task = match.kind else {
            return false
        }
        return checkboxRange(in: line) != nil
    }

    /// Swaps the mark inside `[ ]` / `[x]` / `[X]` and leaves every other character.
    private static func rewritten(
        _ line: LineInfo,
        original: String,
        markChecked: Bool,
        in text: String
    ) -> String {
        guard isTaskLine(line, in: text),
              let match = LineHelpers.listMatch(in: line.content),
              case .task(let checked, _) = match.kind,
              checked != markChecked,
              let box = checkboxRange(in: line) else {
            return original
        }
        let local = box.location - line.range.location + 1
        let ns = original as NSString
        guard local >= 0, local < ns.length else { return original }
        let mutable = NSMutableString(string: original)
        mutable.replaceCharacters(in: NSRange(location: local, length: 1), with: markChecked ? "x" : " ")
        return mutable as String
    }
}
