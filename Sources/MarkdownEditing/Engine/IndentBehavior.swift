import Foundation

public enum IndentBehavior {
    /// Insert one indent unit (tab or soft-tab spaces) at the caret.
    public static func insertUnit(in context: EditingContext) -> TextEdit {
        let unit = resolvedIndentUnit(in: context)
        let loc = min(max(0, context.selectedRange.location), context.utf16Length)
        return TextEdit.insert(unit, at: loc, cursorOffset: (unit as NSString).length)
    }

    /// Tab / Shift-Tab edit.
    /// - Selection: indent / outdent selected lines.
    /// - List item + `listItemTabIndent`: indent / outdent that item (no literal tab).
    /// - Shift-Tab elsewhere: outdent the current line.
    /// - Otherwise: insert a tab / soft-tab at the caret.
    public static func tabEdit(
        in context: EditingContext,
        outdent: Bool,
        listItemTabIndent: Bool = true
    ) -> TextEdit? {
        if context.hasSelection {
            return indent(in: context, outdent: outdent)
        }
        if listItemTabIndent, isInListItem(context) {
            return indent(in: context, outdent: outdent)
        }
        if outdent {
            return indent(in: context, outdent: true)
        }
        return insertUnit(in: context)
    }

    /// True when the caret (or selection start) sits on a list-marker line,
    /// or on an indented continuation that still belongs to a list item.
    public static func isInListItem(_ context: EditingContext) -> Bool {
        let line = LineHelpers.line(in: context.text, containing: context.selectedRange.location)
        if LineHelpers.listMatch(in: line.content) != nil {
            return true
        }
        // Indented body under a list item (no marker on this line).
        guard !line.indent.isEmpty,
              LineHelpers.blockquotePrefix(of: line.content) == nil else {
            return false
        }
        var pos = line.range.location - 1
        while pos >= 0 {
            let info = LineHelpers.line(in: context.text, containing: pos)
            let trimmed = info.content.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                // Blank line ends the list item body.
                return false
            }
            if LineHelpers.listMatch(in: info.content) != nil {
                return true
            }
            if info.indent.isEmpty {
                return false
            }
            let prev = info.range.location - 1
            if prev >= pos { break }
            pos = prev
        }
        return false
    }

    public static func indent(in context: EditingContext, outdent: Bool) -> TextEdit? {
        let unit = resolvedIndentUnit(in: context)
        let ns = context.text as NSString
        let selection = context.selectedRange
        let startLine = LineHelpers.line(in: context.text, containing: selection.location)
        let endLocation = max(selection.location, NSMaxRange(selection) - (selection.length > 0 ? 1 : 0))
        let endLine = LineHelpers.line(in: context.text, containing: endLocation)

        var lineRanges: [NSRange] = []
        var pos = startLine.range.location
        while pos <= endLine.range.location && pos < ns.length {
            let info = LineHelpers.line(in: context.text, containing: pos)
            lineRanges.append(info.range)
            let next = NSMaxRange(info.range)
            if next <= pos { break }
            if info.range.location >= endLine.range.location { break }
            pos = next
        }
        if lineRanges.isEmpty {
            lineRanges = [startLine.range]
        }

        var replacements: [(NSRange, String)] = []
        var deltaBeforeSelection = 0
        var totalDelta = 0

        for range in lineRanges {
            let info = LineHelpers.line(in: context.text, containing: range.location)
            let newContent: String
            if LineHelpers.blockquotePrefix(of: info.content) != nil,
               LineHelpers.listMatch(in: info.content) == nil {
                if outdent {
                    newContent = removeOneBlockquoteLevel(info.content)
                } else {
                    let stripped = LineHelpers.stripLeadingWhitespace(info.content)
                    newContent = info.indent + "> " + stripped
                }
            } else if outdent {
                newContent = outdentLine(info.content, unit: unit)
            } else {
                newContent = info.indent + unit + LineHelpers.stripLeadingWhitespace(info.content)
            }

            let trailing = info.hasTrailingNewline ? "\n" : ""
            let replacement = newContent + trailing
            let original = ns.substring(with: info.range)
            if replacement == original { continue }
            let delta = (replacement as NSString).length - info.range.length
            // Indent prepends at line start: caret on this line (including column 0) moves forward.
            // Outdent removes from line start: only carets after line start move backward.
            if info.range.location < selection.location
                || (!outdent && info.range.location == selection.location && delta > 0) {
                deltaBeforeSelection += delta
            }
            totalDelta += delta
            replacements.append((info.range, replacement))
        }

        guard !replacements.isEmpty else { return nil }

        // Apply from bottom to top as one combined edit covering whole span
        let first = replacements.first!.0.location
        let last = replacements.last!
        let fullRange = NSRange(
            location: first,
            length: NSMaxRange(last.0) - first
        )
        var rebuilt = ""
        var cursor = first
        for (range, text) in replacements {
            if range.location > cursor {
                rebuilt += ns.substring(with: NSRange(location: cursor, length: range.location - cursor))
            }
            rebuilt += text
            cursor = NSMaxRange(range)
        }
        if cursor < NSMaxRange(fullRange) {
            rebuilt += ns.substring(with: NSRange(location: cursor, length: NSMaxRange(fullRange) - cursor))
        }

        let newSelection: NSRange
        if selection.length == 0 {
            newSelection = NSRange(location: selection.location + deltaBeforeSelection, length: 0)
        } else {
            newSelection = NSRange(
                location: selection.location + deltaBeforeSelection,
                length: max(0, selection.length + totalDelta - deltaBeforeSelection)
            )
        }
        return TextEdit(range: fullRange, replacement: rebuilt, selectedRange: newSelection)
    }

    private static func resolvedIndentUnit(in context: EditingContext) -> String {
        switch context.style.indentMode {
        case .tabs:
            return "\t"
        case .spaces(let count):
            return String(repeating: " ", count: max(1, count))
        case .detectFromDocument:
            return LineHelpers.detectIndentUnit(
                in: context.text,
                around: context.selectedRange.location,
                tabWidth: context.style.tabWidth
            )
        }
    }

    private static func outdentLine(_ content: String, unit: String) -> String {
        let indent = LineHelpers.leadingWhitespace(of: content)
        let body = LineHelpers.stripLeadingWhitespace(content)
        if indent.hasPrefix(unit) {
            return String(indent.dropFirst(unit.count)) + body
        }
        if unit == "\t", indent.hasPrefix(" ") {
            let remove = min(indent.count, 4)
            return String(indent.dropFirst(remove)) + body
        }
        if indent.hasPrefix("\t") {
            return String(indent.dropFirst()) + body
        }
        if !indent.isEmpty {
            let remove = min(indent.count, max(1, unit.count))
            return String(indent.dropFirst(remove)) + body
        }
        return content
    }

    private static func removeOneBlockquoteLevel(_ content: String) -> String {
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
}
