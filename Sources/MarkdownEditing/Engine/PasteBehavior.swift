import Foundation

public enum PasteBehavior {
    public static func urlPaste(url: String, in context: EditingContext) -> TextEdit? {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isURL(trimmed) else { return nil }
        if context.hasSelection {
            let selected = context.selectedString
            let replacement = "[\(selected)](\(trimmed))"
            return TextEdit(
                range: context.selectedRange,
                replacement: replacement,
                selectedRange: NSRange(
                    location: context.selectedRange.location + (replacement as NSString).length,
                    length: 0
                )
            )
        }
        let replacement = "<\(trimmed)>"
        return TextEdit.insert(replacement, at: context.selectedRange.location)
    }

    public static func listPaste(clipboard: String, in context: EditingContext) -> TextEdit? {
        let lines = clipboard.components(separatedBy: .newlines)
        guard !lines.isEmpty else { return nil }
        let listLines = lines.filter { LineHelpers.listMatch(in: $0) != nil }
        guard listLines.count >= 1, listLines.count >= max(1, lines.count / 2) else {
            return nil
        }

        let unit = context.style.indentUnit(
            preferredDetected: LineHelpers.detectIndentUnit(
                in: context.text,
                around: context.selectedRange.location,
                tabWidth: context.style.tabWidth
            )
        )
        let pasteUnit = detectPasteIndent(lines)
        let currentLine = LineHelpers.line(in: context.text, containing: context.selectedRange.location)
        let baseIndent = currentLine.indent

        var converted: [String] = []
        for (index, line) in lines.enumerated() {
            if line.isEmpty {
                converted.append("")
                continue
            }
            let indent = LineHelpers.leadingWhitespace(of: line)
            let body = LineHelpers.stripLeadingWhitespace(line)
            let level = indentLevel(indent, unit: pasteUnit)
            let newIndent = baseIndent + String(repeating: unit, count: level)
            if index == 0,
               LineHelpers.listMatch(in: currentLine.content) != nil,
               let pastedList = LineHelpers.listMatch(in: line) {
                let replacementLine = currentLine.indent + pastedList.marker + pastedList.content
                converted.append(replacementLine)
            } else {
                converted.append(newIndent + body)
            }
        }

        let replacement = converted.joined(separator: "\n")
        if context.hasSelection {
            return TextEdit(
                range: context.selectedRange,
                replacement: replacement,
                selectedRange: NSRange(
                    location: context.selectedRange.location + (replacement as NSString).length,
                    length: 0
                )
            )
        }
        // Replace current line when pasting a list onto a list line
        if LineHelpers.listMatch(in: currentLine.content) != nil {
            return TextEdit(
                range: currentLine.contentRange,
                replacement: replacement,
                selectedRange: NSRange(
                    location: currentLine.range.location + (replacement as NSString).length,
                    length: 0
                )
            )
        }
        return TextEdit.insert(replacement, at: context.selectedRange.location)
    }

    private static func isURL(_ string: String) -> Bool {
        if string.contains(" "), !string.contains("%20") { return false }
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased() else {
            return false
        }
        return ["http", "https", "mailto", "ftp"].contains(scheme)
    }

    private static func detectPasteIndent(_ lines: [String]) -> String {
        var tabs = 0
        var spaces2 = 0
        var spaces4 = 0
        for line in lines {
            let indent = LineHelpers.leadingWhitespace(of: line)
            guard !indent.isEmpty else { continue }
            if indent.contains("\t") {
                tabs += 1
            } else if indent.count % 4 == 0 {
                spaces4 += 1
            } else if indent.count % 2 == 0 {
                spaces2 += 1
            }
        }
        if tabs >= spaces2 && tabs >= spaces4 && tabs > 0 { return "\t" }
        if spaces4 >= spaces2 && spaces4 > 0 { return "    " }
        if spaces2 > 0 { return "  " }
        return "\t"
    }

    private static func indentLevel(_ indent: String, unit: String) -> Int {
        if unit == "\t" {
            return indent.filter { $0 == "\t" }.count
                + indent.filter { $0 == " " }.count / 4
        }
        let width = max(1, unit.count)
        return LineHelpers.leadingWhitespace(of: indent).count / width
    }
}
