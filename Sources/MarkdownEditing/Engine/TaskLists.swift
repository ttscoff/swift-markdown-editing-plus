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
}
