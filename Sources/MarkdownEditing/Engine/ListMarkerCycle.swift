import Foundation

public enum ListMarkerCycle {
    public static func cycle(in context: EditingContext) -> TextEdit? {
        let line = LineHelpers.line(in: context.text, containing: context.selectedRange.location)
        let indent = line.indent
        let body = LineHelpers.stripLeadingWhitespace(line.content)
        let bullet = context.style.unorderedBullet.rawValue

        let newContent: String
        let cursorDelta: Int

        if let match = LineHelpers.listMatch(in: line.content) {
            switch match.kind {
            case .unordered, .task:
                let orderedNumber = previousOrderedNumber(
                    in: context.text,
                    indent: indent,
                    before: line.range.location
                ).map { $0 + 1 } ?? 1
                newContent = indent + "\(orderedNumber). " + match.content
                cursorDelta = (newContent as NSString).length - (line.content as NSString).length
            case .ordered:
                newContent = indent + match.content
                cursorDelta = (newContent as NSString).length - (line.content as NSString).length
            }
        } else if LineHelpers.isBlankOrWhitespace(line.content) {
            newContent = indent + "\(bullet) "
            cursorDelta = (newContent as NSString).length - (line.content as NSString).length
        } else {
            // Paragraph → unordered. **bold** is a paragraph.
            newContent = indent + "\(bullet) " + body
            cursorDelta = ( "\(bullet) " as NSString).length
        }

        let trailing = line.hasTrailingNewline ? "\n" : ""
        let newCursor = max(line.range.location, context.selectedRange.location + cursorDelta)
        return TextEdit(
            range: line.range,
            replacement: newContent + trailing,
            selectedRange: NSRange(location: min(newCursor, line.range.location + (newContent as NSString).length), length: 0)
        )
    }

    private static func previousOrderedNumber(in text: String, indent: String, before location: Int) -> Int? {
        guard location > 0 else { return nil }
        let line = LineHelpers.line(in: text, containing: location - 1)
        if line.indent == indent, let match = LineHelpers.listMatch(in: line.content),
           case .ordered(let number, _) = match.kind {
            return number
        }
        return nil
    }
}
