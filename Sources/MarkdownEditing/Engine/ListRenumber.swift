import Foundation

public enum ListRenumber {
    /// Returns a single edit that renumbers all ordered lists, or nil if already correct.
    public static func renumber(in text: String, tabWidth: Int = 4) -> TextEdit? {
        let ns = text as NSString
        var counters: [Int: Int] = [:]
        var edits: [(NSRange, String)] = []

        LineHelpers.enumerateLines(in: text) { line in
            if LineHelpers.isBlankOrWhitespace(line.content) {
                return
            }
            if LineHelpers.isFenceLine(line.content) != nil {
                counters.removeAll()
                return
            }
            let col = LineHelpers.indentColumn(of: line.indent, tabWidth: tabWidth)
            guard let match = LineHelpers.listMatch(in: line.content) else {
                // Reset this indent and deeper
                counters = counters.filter { $0.key < col }
                return
            }

            switch match.kind {
            case .unordered, .task:
                counters[col] = 0
                counters = counters.filter { $0.key <= col }
            case .ordered(let number, let delimiter):
                let expected = (counters[col] ?? 0) + 1
                counters[col] = expected
                counters = counters.filter { $0.key <= col }
                if number != expected {
                    let body = match.content
                    let newMarker = "\(expected)\(delimiter) "
                    let newContent = line.indent + newMarker + body
                    let trailing = line.hasTrailingNewline ? "\n" : ""
                    edits.append((line.range, newContent + trailing))
                }
            }
        }

        guard !edits.isEmpty else { return nil }

        // Apply bottom-up into one replacement spanning all edits
        let sorted = edits.sorted { $0.0.location > $1.0.location }
        var result = text
        for (range, replacement) in sorted {
            let current = result as NSString
            result = current.replacingCharacters(in: range, with: replacement)
        }
        if result == text { return nil }
        return TextEdit(
            range: NSRange(location: 0, length: ns.length),
            replacement: result,
            selectedRange: NSRange(location: 0, length: 0)
        )
    }

    /// Renumber while preserving an approximate selection by UTF-16 offset clamp.
    public static func renumber(in context: EditingContext) -> TextEdit? {
        guard var edit = renumber(in: context.text, tabWidth: context.style.tabWidth) else {
            return nil
        }
        let newLen = (edit.replacement as NSString).length
        let loc = min(context.selectedRange.location, newLen)
        let maxLen = max(0, newLen - loc)
        let len = min(context.selectedRange.length, maxLen)
        edit.selectedRange = NSRange(location: loc, length: len)
        return edit
    }
}
