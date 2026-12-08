import Foundation

public enum NewlineBehavior {
    public struct Options: Sendable {
        public var codeFencePairing: Bool
        public var listContinuation: Bool
        public var emptyItemCleanup: Bool
        public var blockquoteContinuation: Bool
        public var headerContinuation: Bool
        public var tableRowContinuation: Bool

        public init(
            codeFencePairing: Bool = true,
            listContinuation: Bool = true,
            emptyItemCleanup: Bool = true,
            blockquoteContinuation: Bool = true,
            headerContinuation: Bool = true,
            tableRowContinuation: Bool = true
        ) {
            self.codeFencePairing = codeFencePairing
            self.listContinuation = listContinuation
            self.emptyItemCleanup = emptyItemCleanup
            self.blockquoteContinuation = blockquoteContinuation
            self.headerContinuation = headerContinuation
            self.tableRowContinuation = tableRowContinuation
        }
    }

    public static func edit(in context: EditingContext, options: Options) -> TextEdit? {
        let loc = context.selectedRange.location
        let line = LineHelpers.line(in: context.text, containing: loc)

        if options.codeFencePairing,
           let fence = LineHelpers.isFenceLine(line.content),
           isOpeningFence(in: context.text, at: line.range.location) {
            // Pair only at end of an opening fence line — never yank the caret to EOL.
            let afterContent = line.range.location + (line.content as NSString).length
            guard loc >= afterContent else { return nil }
            let indent = line.indent
            let insertion = "\n\(indent)\n\(indent)\(fence.marker)"
            return TextEdit(
                range: NSRange(location: afterContent, length: 0),
                replacement: insertion,
                selectedRange: NSRange(location: afterContent + 1 + (indent as NSString).length, length: 0)
            )
        }

        if options.listContinuation || options.emptyItemCleanup,
           let list = LineHelpers.listMatch(in: line.content) {
            let onlyMarker = list.content.trimmingCharacters(in: .whitespaces).isEmpty
            if onlyMarker, options.emptyItemCleanup {
                return TextEdit(
                    range: line.range,
                    replacement: "\n",
                    selectedRange: NSRange(location: line.range.location, length: 0)
                )
            }
            if options.listContinuation {
                let indent = line.indent
                let nextMarker = nextListMarker(for: list, indent: indent, location: loc, context: context)
                let afterContent = line.range.location + (line.content as NSString).length
                let contentStart = line.range.location
                    + (indent as NSString).length
                    + list.markerLength

                // Start of line (or on the marker): default newline — do not jump to EOL.
                if loc <= line.range.location || loc < contentStart {
                    return nil
                }

                let prefix = "\n\(indent)\(nextMarker)"
                if loc >= afterContent {
                    return TextEdit.insert(prefix, at: afterContent)
                }

                // Mid-item: split so trailing text becomes the next list item.
                return splitLine(
                    in: context.text,
                    at: loc,
                    through: afterContent,
                    nextLinePrefix: prefix
                )
            }
        }

        if options.blockquoteContinuation,
           let quote = LineHelpers.blockquotePrefix(of: line.content) {
            let onlyMarker = quote.content.trimmingCharacters(in: .whitespaces).isEmpty
            if onlyMarker, options.emptyItemCleanup {
                return TextEdit(
                    range: line.range,
                    replacement: "\n",
                    selectedRange: NSRange(location: line.range.location, length: 0)
                )
            }
            let afterContent = line.range.location + (line.content as NSString).length
            let prefixLen = (line.indent as NSString).length + (quote.prefix as NSString).length
            let contentStart = line.range.location + prefixLen

            if loc <= line.range.location || loc < contentStart {
                return nil
            }

            let prefix = "\n\(quote.prefix)"
            if loc >= afterContent {
                return TextEdit.insert(prefix, at: afterContent)
            }

            return splitLine(
                in: context.text,
                at: loc,
                through: afterContent,
                nextLinePrefix: prefix
            )
        }

        if options.headerContinuation {
            let body = LineHelpers.stripLeadingWhitespace(line.content)
            if let header = headerMatch(body) {
                // Empty `# ` / `## ` lines: clear the marker on Return.
                // Non-empty headings must not intercept — inserting at end-of-line
                // made Return at the start jump below the heading instead of
                // opening a blank line above (or splitting at the caret).
                let onlyHashes = header.content.trimmingCharacters(in: .whitespaces).isEmpty
                if onlyHashes {
                    return TextEdit(
                        range: line.range,
                        replacement: "\n",
                        selectedRange: NSRange(location: line.range.location, length: 0)
                    )
                }
            }
        }

        if options.tableRowContinuation,
           let tableEdit = tableNewline(in: context, line: line) {
            return tableEdit
        }

        // Indented continuation under a list item (no marker on this line): keep indent.
        if options.listContinuation,
           let indentEdit = indentedContinuationNewline(
            in: context.text,
            line: line,
            location: loc
           ) {
            return indentEdit
        }

        return nil
    }

    /// Return on a wrapped/continuation paragraph inside a list item should not
    /// drop to column 0 — match this line’s indent. Blank / whitespace-only lines
    /// break out (next line starts at column 0).
    private static func indentedContinuationNewline(
        in text: String,
        line: LineInfo,
        location: Int
    ) -> TextEdit? {
        // Real list / quote marker lines are handled above.
        if LineHelpers.listMatch(in: line.content) != nil { return nil }
        if LineHelpers.blockquotePrefix(of: line.content) != nil { return nil }

        // Blank or indent-only: do not continue / stack indentation.
        let lineIsBlank = line.content.trimmingCharacters(in: .whitespaces).isEmpty
        if lineIsBlank { return nil }

        // Leave start-of-line Return alone (opens a blank line above).
        if location <= line.range.location { return nil }

        // Only continue when this line already carries indent + content.
        guard !line.indent.isEmpty else { return nil }

        let indent = line.indent
        let afterContent = line.range.location + (line.content as NSString).length
        let prefix = "\n\(indent)"
        if location >= afterContent {
            return TextEdit.insert(prefix, at: afterContent)
        }
        return splitLine(
            in: text,
            at: location,
            through: afterContent,
            nextLinePrefix: prefix
        )
    }

    private static func nextListMarker(
        for list: LineHelpers.ListMatch,
        indent: String,
        location: Int,
        context: EditingContext
    ) -> String {
        switch list.kind {
        case .unordered(let bullet):
            return "\(bullet) "
        case .ordered(_, let delim):
            let next = LineHelpers.nextOrderedNumber(
                in: context.text,
                indent: indent,
                before: location,
                tabWidth: context.style.tabWidth
            )
            if case .ordered(let number, _) = list.kind {
                return "\(number + 1)\(delim) "
            }
            return "\(next)\(delim) "
        case .task(_, let bullet):
            return "\(bullet) [ ] "
        }
    }

    /// Replace `location..<through` with `nextLinePrefix + trailing`, caret after the prefix.
    private static func splitLine(
        in text: String,
        at location: Int,
        through: Int,
        nextLinePrefix: String
    ) -> TextEdit {
        let ns = text as NSString
        let trailing = ns.substring(with: NSRange(location: location, length: through - location))
        let replacement = nextLinePrefix + trailing
        return TextEdit(
            range: NSRange(location: location, length: through - location),
            replacement: replacement,
            selectedRange: NSRange(location: location + (nextLinePrefix as NSString).length, length: 0)
        )
    }

    /// TextMate `⌘↩`: move to end of paragraph, then insert a plain newline
    /// (no list / quote / heading continuation).
    public static func commandReturn(in context: EditingContext) -> TextEdit {
        let insertAt = endOfParagraphContent(in: context.text, containing: context.selectedRange)
        return TextEdit.insert("\n", at: insertAt)
    }

    /// TextMate `⇧⌘↩`: move to beginning of paragraph, move left, then insert a
    /// plain newline — opens a blank line above the current paragraph.
    public static func commandShiftReturn(in context: EditingContext) -> TextEdit {
        let ns = context.text as NSString
        let para = ns.paragraphRange(for: context.selectedRange)
        let insertAt = para.location > 0 ? para.location - 1 : 0
        return TextEdit.insert("\n", at: insertAt)
    }

    /// End of paragraph content (before a trailing paragraph separator, if any).
    private static func endOfParagraphContent(in text: String, containing range: NSRange) -> Int {
        let ns = text as NSString
        let para = ns.paragraphRange(for: range)
        var end = NSMaxRange(para)
        if end > para.location {
            let last = ns.character(at: end - 1)
            if last == 10 || last == 13 || last == 0x2029 {
                end -= 1
            }
        }
        return end
    }

    private static func isOpeningFence(in text: String, at location: Int) -> Bool {
        var count = 0
        var pos = 0
        let ns = text as NSString
        while pos < location && pos < ns.length {
            let info = LineHelpers.line(in: text, containing: pos)
            if info.range.location >= location { break }
            if LineHelpers.isFenceLine(info.content) != nil {
                count += 1
            }
            let next = NSMaxRange(info.range)
            if next <= pos { break }
            pos = next
        }
        return count % 2 == 0
    }

    private static func headerMatch(_ body: String) -> (level: Int, content: String)? {
        guard let regex = try? NSRegularExpression(pattern: #"^(#{1,6})\s+(.*)$"#),
              let match = regex.firstMatch(
                in: body,
                range: NSRange(location: 0, length: (body as NSString).length)
              ),
              let hashes = Range(match.range(at: 1), in: body),
              let content = Range(match.range(at: 2), in: body) else {
            return nil
        }
        return (String(body[hashes]).count, String(body[content]))
    }

    private static func tableNewline(in context: EditingContext, line: LineInfo) -> TextEdit? {
        let content = line.content
        guard content.contains("|"),
              content.trimmingCharacters(in: .whitespaces).hasPrefix("|")
                || content.contains("|") else {
            return nil
        }
        // Simple pipe table row: split cells and create empty row with same structure
        let trimmed = content.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") else { return nil }
        let parts = content.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count >= 3 else { return nil }
        var newCells: [String] = []
        for (index, part) in parts.enumerated() {
            if index == 0 || index == parts.count - 1 {
                newCells.append(String(part))
            } else {
                let width = max(1, part.count)
                newCells.append(String(repeating: " ", count: width))
            }
        }
        // If this looks like a separator row, don't continue
        let inner = parts.dropFirst().dropLast()
        if inner.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).allSatisfy { $0 == "-" || $0 == ":" || $0 == " " } }) {
            return nil
        }
        let afterContent = line.range.location + (line.content as NSString).length
        // Only continue the table when Return is at end of the row.
        guard context.selectedRange.location >= afterContent else { return nil }
        let newRow = newCells.joined(separator: "|")
        let insertion = "\n\(newRow)"
        // Place cursor in first cell
        let firstCellOffset = 1 + (newCells.first?.count ?? 0)
        return TextEdit(
            range: NSRange(location: afterContent, length: 0),
            replacement: insertion,
            selectedRange: NSRange(location: afterContent + 1 + firstCellOffset, length: 0)
        )
    }
}
