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
            if let closer = matchingCloser(after: line, opener: fence, in: context.text) {
                return TextEdit.moveCursor(to: NSMaxRange(closer.range))
            }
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
    /// drop to column 0 — match this line’s indent. A line that is only that
    /// indent is cleared, and the caret stays on it.
    private static func indentedContinuationNewline(
        in text: String,
        line: LineInfo,
        location: Int
    ) -> TextEdit? {
        // Real list / quote marker lines are handled above.
        if LineHelpers.listMatch(in: line.content) != nil { return nil }
        if LineHelpers.blockquotePrefix(of: line.content) != nil { return nil }

        // An indent-only line is the blank row left after continuing an indented
        // line. Clear it and stay there. Its line break is the blank line.
        let lineIsBlank = line.content.trimmingCharacters(in: .whitespaces).isEmpty
        if lineIsBlank {
            guard !line.indent.isEmpty else { return nil }
            let contentLength = (line.content as NSString).length
            guard contentLength > 0 else { return nil }
            return TextEdit(
                range: NSRange(location: line.range.location, length: contentLength),
                replacement: "",
                selectedRange: NSRange(location: line.range.location, length: 0)
            )
        }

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

    /// `⌘↩`: same as moving to the end of the current line and pressing Return.
    /// A list, quote, fence, or table row continues from that line. A plain line
    /// gets a newline at the end.
    public static func commandReturn(in context: EditingContext, options: Options = .init()) -> TextEdit {
        let line = LineHelpers.line(in: context.text, containing: context.selectedRange.location)
        let afterContent = line.range.location + (line.content as NSString).length
        let atEnd = EditingContext(
            text: context.text,
            selectedRange: NSRange(location: afterContent, length: 0),
            style: context.style
        )
        if let edit = edit(in: atEnd, options: options) {
            return edit
        }
        return TextEdit.insert("\n", at: afterContent)
    }

    /// TextMate `⇧⌘↩`: move to beginning of paragraph, move left, then insert a
    /// plain newline — opens a blank line above the current paragraph.
    public static func commandShiftReturn(in context: EditingContext) -> TextEdit {
        let ns = context.text as NSString
        let para = ns.paragraphRange(for: context.selectedRange)
        let insertAt = para.location > 0 ? para.location - 1 : 0
        return TextEdit.insert("\n", at: insertAt)
    }

    /// The first later fence that can close `opener`: same marker character, at least as long, and no language.
    private static func matchingCloser(
        after openerLine: LineInfo,
        opener: (marker: String, language: String),
        in text: String
    ) -> LineInfo? {
        let markerCharacter = opener.marker.first
        var pos = NSMaxRange(openerLine.range)
        let ns = text as NSString
        while pos < ns.length {
            let info = LineHelpers.line(in: text, containing: pos)
            if let fence = LineHelpers.isFenceLine(info.content),
               fence.marker.first == markerCharacter,
               fence.marker.count >= opener.marker.count,
               fence.language.isEmpty {
                return info
            }
            let next = NSMaxRange(info.range)
            if next <= pos { break }
            pos = next
        }
        return nil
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
        let afterContent = line.range.location + (line.content as NSString).length
        // Only continue the table when Return is at the end of the row.
        guard context.selectedRange.location >= afterContent else { return nil }
        guard let columns = recognizedTableColumns(in: context.text, line: line) else { return nil }

        let cells = tableCells(in: line.content)
        var widths = Array(repeating: 1, count: columns)
        if cells.count == columns {
            for (index, cell) in cells.enumerated() {
                widths[index] = max(1, (cell as NSString).length)
            }
        }
        let spaces = widths.map { String(repeating: " ", count: $0) }
        let ends = pipeEnds(of: line.content)
        var row = spaces.joined(separator: "|")
        if ends.leading { row = "|" + row }
        if ends.trailing { row += "|" }

        let indent = line.indent
        let insertion = "\n" + indent + row
        let firstCell = (indent as NSString).length + (ends.leading ? 1 : 0)
        return TextEdit(
            range: NSRange(location: afterContent, length: 0),
            replacement: insertion,
            selectedRange: NSRange(location: afterContent + 1 + firstCell, length: 0)
        )
    }

    /// Column count of a body row that sits under a header and a `---` separator.
    /// A lone line with pipes (a sentence, a header, the separator itself) is not a row.
    private static func recognizedTableColumns(in text: String, line: LineInfo) -> Int? {
        let trimmed = line.content.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|"), !isSeparatorLine(trimmed) else { return nil }

        var cursor = line
        while cursor.range.location > 0 {
            let prev = LineHelpers.line(in: text, containing: cursor.range.location - 1)
            if prev.range.location >= cursor.range.location { return nil }
            let body = prev.content.trimmingCharacters(in: .whitespaces)
            if body.isEmpty { return nil }
            if isSeparatorLine(body) {
                guard prev.range.location > 0 else { return nil }
                let header = LineHelpers.line(in: text, containing: prev.range.location - 1)
                let headerBody = header.content.trimmingCharacters(in: .whitespaces)
                guard !headerBody.isEmpty, !isSeparatorLine(headerBody) else { return nil }
                let columns = tableCells(in: body).count
                return columns >= 2 ? columns : nil
            }
            guard body.contains("|") else { return nil }
            cursor = prev
        }
        return nil
    }

    private static func pipeEnds(of line: String) -> (leading: Bool, trailing: Bool) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return (trimmed.hasPrefix("|"), trimmed.hasSuffix("|"))
    }

    private static func tableCells(in line: String) -> [String] {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") else {
            return trimmed.isEmpty ? [] : [trimmed]
        }
        var body = trimmed
        if body.hasPrefix("|") { body = String(body.dropFirst()) }
        if body.hasSuffix("|") { body = String(body.dropLast()) }
        return body.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
    }

    /// A GFM delimiter row: cells of 3+ dashes with optional alignment colons.
    private static func isSeparatorLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let cells = tableCells(in: trimmed)
        guard !cells.isEmpty, cells.allSatisfy(isSeparatorCell) else { return false }
        return cells.count >= 2 || trimmed.contains("|")
    }

    private static func isSeparatorCell(_ cell: String) -> Bool {
        let trimmed = cell.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        var index = trimmed.startIndex
        if trimmed[index] == ":" {
            index = trimmed.index(after: index)
            if index == trimmed.endIndex { return false }
        }
        var dashes = 0
        while index < trimmed.endIndex, trimmed[index] == "-" {
            dashes += 1
            index = trimmed.index(after: index)
        }
        guard dashes >= 3 else { return false }
        if index < trimmed.endIndex {
            guard trimmed[index] == ":" else { return false }
            index = trimmed.index(after: index)
        }
        return index == trimmed.endIndex
    }
}
