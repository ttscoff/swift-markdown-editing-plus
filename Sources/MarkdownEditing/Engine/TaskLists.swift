import Foundation

public enum TaskLists {
    /// Turns every selected line into a task. When every one of those lines is
    /// already a task, the boxes come off instead. A mix becomes tasks, and a
    /// line that is already a task stays as it is. A blank line and a line
    /// inside a fence stay as they are.
    public static func toggleMarker(in context: EditingContext) -> TextEdit? {
        let lines = coveredLines(in: context)
        let editable = lines.filter { participatesInTaskToggle($0, in: context.text) }
        guard !editable.isEmpty else { return nil }
        let makeTasks = editable.contains { !isTaskLine($0, in: context.text) }

        let ns = context.text as NSString
        let start = lines[0].range.location
        let end = NSMaxRange(lines[lines.count - 1].range)
        let span = NSRange(location: start, length: end - start)
        let replacement = lines.map { line -> String in
            let original = ns.substring(with: line.range)
            guard participatesInTaskToggle(line, in: context.text) else { return original }
            if makeTasks {
                guard !isTaskLine(line, in: context.text) else { return original }
                return taskLine(from: line, style: context.style)
            }
            return plainLine(from: line)
        }.joined()
        guard replacement != ns.substring(with: span) else { return nil }

        let selected: NSRange
        if context.selectedRange.length == 0, lines.count == 1 {
            let caretText = replacement.hasSuffix("\n") ? String(replacement.dropLast()) : replacement
            selected = NSRange(location: span.location + (caretText as NSString).length, length: 0)
        } else {
            selected = NSRange(location: span.location, length: (replacement as NSString).length)
        }
        return TextEdit(range: span, replacement: replacement, selectedRange: selected)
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

    private static func participatesInTaskToggle(_ line: LineInfo, in text: String) -> Bool {
        guard !LineHelpers.locationIsInsideFence(in: text, location: line.range.location) else {
            return false
        }
        return !line.content.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func taskLine(from line: LineInfo, style: MarkdownEditingStyle) -> String {
        let indent = line.indent
        let bullet = style.unorderedBullet.rawValue
        let body: String
        if let match = LineHelpers.listMatch(in: line.content) {
            switch match.kind {
            case .unordered(let marker):
                body = "\(marker) [ ] " + match.content
            case .ordered, .task:
                body = "\(bullet) [ ] " + match.content
            }
        } else {
            body = "\(bullet) [ ] " + LineHelpers.stripLeadingWhitespace(line.content)
        }
        let trailing = line.hasTrailingNewline ? "\n" : ""
        return indent + body + trailing
    }

    private static func plainLine(from line: LineInfo) -> String {
        let trailing = line.hasTrailingNewline ? "\n" : ""
        guard let match = LineHelpers.listMatch(in: line.content),
              case .task(_, let marker) = match.kind else {
            return line.content + trailing
        }
        return line.indent + "\(marker) " + match.content + trailing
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
