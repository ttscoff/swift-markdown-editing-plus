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
        // Already in a URL slot (`]: …`, `](`, or inside `(…)`) — paste the bare URL.
        let replacement = prefersBareURL(in: context)
            ? trimmed
            : "<\(trimmed)>"
        return TextEdit.insert(replacement, at: context.selectedRange.location)
    }

    private static func prefersBareURL(in context: EditingContext) -> Bool {
        isAfterDefinitionMarker(in: context)
            || isAfterLinkDestinationOpener(in: context)
            || isInsideParentheses(in: context)
    }

    /// True when the two characters before the caret are `](`, so the paste is a link or image destination.
    private static func isAfterLinkDestinationOpener(in context: EditingContext) -> Bool {
        let loc = context.selectedRange.location
        let ns = context.text as NSString
        guard loc >= 2, loc <= ns.length else { return false }
        return ns.character(atUTF16Offset: loc - 2) == "]"
            && ns.character(atUTF16Offset: loc - 1) == "("
    }

    /// True when the caret follows `]:` on the current line (optional spaces after).
    private static func isAfterDefinitionMarker(in context: EditingContext) -> Bool {
        let loc = context.selectedRange.location
        guard loc > 0 else { return false }
        let line = LineHelpers.line(in: context.text, containing: loc)
        let prefixLen = loc - line.range.location
        guard prefixLen > 0 else { return false }
        let prefix = (line.content as NSString).substring(
            with: NSRange(location: 0, length: min(prefixLen, (line.content as NSString).length))
        )
        let trimmedTrailing = prefix.replacingOccurrences(
            of: "\\s+$",
            with: "",
            options: .regularExpression
        )
        return trimmedTrailing.hasSuffix("]:")
    }

    /// True when the caret sits between a `(` and its matching `)` (e.g. `[text](|)`).
    private static func isInsideParentheses(in context: EditingContext) -> Bool {
        let loc = context.selectedRange.location
        let ns = context.text as NSString
        guard loc > 0, loc <= ns.length else { return false }

        var i = loc - 1
        var foundOpen = false
        while i >= 0 {
            if let ch = ns.character(atUTF16Offset: i) {
                if ch == ")" { return false }
                if ch == "(" {
                    foundOpen = true
                    break
                }
                if ch == "\n" { return false }
            }
            i -= 1
        }
        guard foundOpen else { return false }

        var j = loc
        while j < ns.length {
            if let ch = ns.character(atUTF16Offset: j) {
                if ch == "(" { return false }
                if ch == ")" { return true }
                if ch == "\n" { return false }
            }
            j += 1
        }
        return false
    }

    /// On a blockquote line, every pasted line after the first keeps that line's `>` prefix.
    /// A single-line paste, or a caret that is not on a quote, returns nil.
    public static func blockquotePaste(clipboard: String, in context: EditingContext) -> TextEdit? {
        guard clipboard.contains("\n") else { return nil }
        let line = LineHelpers.line(in: context.text, containing: context.selectedRange.location)
        guard let quote = LineHelpers.blockquotePrefix(of: line.content) else { return nil }
        var lines = clipboard.components(separatedBy: "\n")
        guard lines.count > 1 else { return nil }
        for index in 1..<lines.count {
            lines[index] = quote.prefix + lines[index]
        }
        let replacement = lines.joined(separator: "\n")
        let end = context.selectedRange.location + (replacement as NSString).length
        return TextEdit(
            range: context.selectedRange,
            replacement: replacement,
            selectedRange: NSRange(location: end, length: 0)
        )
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
        guard let url = URL(string: string),
              let scheme = url.scheme,
              isURLScheme(scheme),
              string.count > scheme.count + 1 else {
            return false
        }
        return true
    }

    /// RFC 3986 scheme: a letter, then letters, digits, `+`, `-`, or `.`.
    private static func isURLScheme(_ scheme: String) -> Bool {
        guard let first = scheme.unicodeScalars.first, CharacterSet.letters.contains(first) else {
            return false
        }
        let allowed = CharacterSet.letters
            .union(.decimalDigits)
            .union(.init(charactersIn: "+-."))
        return scheme.unicodeScalars.dropFirst().allSatisfy { allowed.contains($0) }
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
