import Foundation

public enum CleanupCommands {
    public static func cleanupLists(in context: EditingContext) -> TextEdit? {
        let range = effectiveRange(in: context)
        let ns = context.text as NSString
        let slice = ns.substring(with: range)
        var lines = slice.components(separatedBy: "\n")
        var changed = false
        for i in lines.indices {
            let line = lines[i]
            guard let match = LineHelpers.listMatch(in: line) else { continue }
            let indent = LineHelpers.leadingWhitespace(of: line)
            let normalized: String
            switch match.kind {
            case .unordered(let bullet):
                normalized = indent + "\(bullet) " + match.content
            case .ordered(let number, let delim):
                normalized = indent + "\(number)\(delim) " + match.content
            case .task(let checked, let bullet):
                let box = checked ? "[x]" : "[ ]"
                normalized = indent + "\(bullet) \(box) " + match.content
            }
            if normalized != line {
                lines[i] = normalized
                changed = true
            }
        }
        guard changed else { return nil }
        // Also renumber within slice
        var rebuilt = lines.joined(separator: "\n")
        if let renumbered = ListRenumber.renumber(in: rebuilt, tabWidth: context.style.tabWidth) {
            rebuilt = renumbered.replacement
        }
        return TextEdit(
            range: range,
            replacement: rebuilt,
            selectedRange: NSRange(location: range.location, length: (rebuilt as NSString).length)
        )
    }

    public static func cleanupParagraphs(in context: EditingContext) -> TextEdit? {
        let range = effectiveRange(in: context)
        let ns = context.text as NSString
        let slice = ns.substring(with: range)
        // Join hard-wrapped lines within paragraphs (lines that don't end structural markers)
        var paragraphs: [String] = []
        var current: [String] = []
        func flush() {
            guard !current.isEmpty else { return }
            paragraphs.append(current.joined(separator: " "))
            current = []
        }
        for line in slice.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                flush()
                paragraphs.append("")
                continue
            }
            if LineHelpers.listMatch(in: line) != nil
                || LineHelpers.blockquotePrefix(of: line) != nil
                || LineHelpers.isFenceLine(line) != nil
                || line.contains("|") {
                flush()
                paragraphs.append(line)
                continue
            }
            current.append(line.trimmingCharacters(in: .whitespaces))
        }
        flush()
        // Rebuild with blank lines between paragraphs
        var output: [String] = []
        for (index, part) in paragraphs.enumerated() {
            if part.isEmpty {
                if output.last != "" { output.append("") }
            } else {
                if index > 0, output.last != "", !part.hasPrefix("#"),
                   LineHelpers.listMatch(in: part) == nil {
                    // already handled
                }
                output.append(part)
            }
        }
        let rebuilt = output.joined(separator: "\n")
        guard rebuilt != slice else { return nil }
        return TextEdit(
            range: range,
            replacement: rebuilt,
            selectedRange: NSRange(location: range.location, length: (rebuilt as NSString).length)
        )
    }

    public static func cleanupTables(in context: EditingContext) -> TextEdit? {
        let range = effectiveRange(in: context)
        let ns = context.text as NSString
        let slice = ns.substring(with: range)
        let lines = slice.components(separatedBy: "\n")
        var parsed: [(Int, TableLayout.Row)] = []
        for (index, line) in lines.enumerated() {
            guard let row = TableLayout.cleanupRow(line) else { continue }
            parsed.append((index, row))
        }
        guard !parsed.isEmpty else { return nil }
        let formatted = TableLayout.format(parsed.map(\.1))
        let formattedLines = formatted.components(separatedBy: "\n")
        var newLines = lines
        for (offset, entry) in parsed.enumerated() {
            newLines[entry.0] = formattedLines[offset]
        }
        let rebuilt = newLines.joined(separator: "\n")
        guard rebuilt != slice else { return nil }
        return TextEdit(
            range: range,
            replacement: rebuilt,
            selectedRange: NSRange(location: range.location, length: (rebuilt as NSString).length)
        )
    }

    public static func cleanupSmartTypography(in context: EditingContext) -> TextEdit? {
        let range = effectiveRange(in: context)
        let ns = context.text as NSString
        var slice = ns.substring(with: range)
        let replacements: [(String, String)] = [
            ("\u{201C}", "\""), ("\u{201D}", "\""),
            ("\u{2018}", "'"), ("\u{2019}", "'"),
            ("\u{2014}", "--"), ("\u{2013}", "-"),
            ("\u{2026}", "..."),
            ("\u{00A0}", " ")
        ]
        var changed = false
        for (from, to) in replacements {
            if slice.contains(from) {
                slice = slice.replacingOccurrences(of: from, with: to)
                changed = true
            }
        }
        guard changed else { return nil }
        return TextEdit(
            range: range,
            replacement: slice,
            selectedRange: NSRange(location: range.location, length: (slice as NSString).length)
        )
    }

    public static func cleanupFull(in context: EditingContext) -> TextEdit? {
        var current = context
        var didChange = false
        if let edit = cleanupSmartTypography(in: current) {
            current = apply(edit, to: current)
            didChange = true
        }
        if let edit = cleanupLists(in: current) {
            current = apply(edit, to: current)
            didChange = true
        }
        if let edit = cleanupTables(in: current) {
            current = apply(edit, to: current)
            didChange = true
        }
        if let edit = cleanupParagraphs(in: current) {
            current = apply(edit, to: current)
            didChange = true
        }
        guard didChange else { return nil }
        return TextEdit(
            range: NSRange(location: 0, length: context.utf16Length),
            replacement: current.text,
            selectedRange: current.selectedRange
        )
    }

    private static func apply(_ edit: TextEdit, to context: EditingContext) -> EditingContext {
        let ns = context.text as NSString
        let newText = ns.replacingCharacters(in: edit.range, with: edit.replacement)
        return EditingContext(text: newText, selectedRange: edit.selectedRange, style: context.style)
    }

    private static func effectiveRange(in context: EditingContext) -> NSRange {
        if context.hasSelection {
            return context.selectedRange
        }
        return NSRange(location: 0, length: context.utf16Length)
    }

}
