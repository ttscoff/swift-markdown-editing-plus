import Foundation

public enum TableEditing {
    public static func tab(in context: EditingContext, backtab: Bool) -> TextEdit? {
        guard let block = Block.find(in: context) else { return nil }
        let columns = block.rows.map(\.cells.count).max() ?? 0
        var rows = TableLayout.rectangularize(block.rows)
        var grown = block
        grown.rows = rows
        if backtab {
            if block.column == 0 {
                return grown.edit(in: context, row: block.row, column: 0, offset: block.offset, atStart: false)
            }
            return grown.edit(in: context, row: block.row, column: block.column - 1, offset: 0, atStart: true)
        }
        if block.column + 1 >= columns {
            for index in rows.indices {
                let separator = !rows[index].cells.isEmpty && rows[index].cells.allSatisfy { $0.separator != nil }
                rows[index].cells.append(.empty(separator: separator))
            }
            grown.rows = rows
            return grown.edit(in: context, row: block.row, column: block.column + 1, offset: 0, atStart: true)
        }
        return grown.edit(in: context, row: block.row, column: block.column + 1, offset: 0, atStart: true)
    }
}

extension TableEditing {
    struct Span {
        var column: Int
        var start: Int
        var end: Int
        var contentStart: Int
        var contentLength: Int
    }

    struct Block {
        var range: NSRange
        var rows: [TableLayout.Row]
        var trailingNewline: Bool
        var row: Int
        var column: Int
        var offset: Int

        static func find(in context: EditingContext) -> Block? {
            let caret = context.selectedRange.location
            guard !LineHelpers.locationIsInsideFence(in: context.text, location: caret) else {
                return nil
            }
            let line = LineHelpers.line(in: context.text, containing: caret)
            guard let origin = lineRow(line) else { return nil }
            let local = caret - line.range.location
            // The opening pipe sits at the indent boundary. A caret on it is inside the first cell.
            guard local >= (origin.row.indent as NSString).length else { return nil }
            guard let span = TableEditing.span(in: origin.spans, containing: local, end: nil) else { return nil }

            if context.selectedRange.length > 0 {
                let end = NSMaxRange(context.selectedRange) - 1
                let endLine = LineHelpers.line(in: context.text, containing: end)
                guard endLine.range.location == line.range.location else { return nil }
                guard let endSpan = TableEditing.span(in: origin.spans, containing: end - line.range.location, end: nil),
                      endSpan.column == span.column else {
                    return nil
                }
            }

            var lines = [line]
            var rows = [origin.row]
            var cursor = line
            while cursor.range.location > 0 {
                let previous = LineHelpers.line(in: context.text, containing: cursor.range.location - 1)
                if previous.range.location >= cursor.range.location { break }
                guard let parsed = TableLayout.outerRow(previous.content) else { break }
                if LineHelpers.locationIsInsideFence(in: context.text, location: previous.range.location) {
                    break
                }
                lines.insert(previous, at: 0)
                rows.insert(parsed, at: 0)
                cursor = previous
            }
            let rowIndex = lines.count - 1
            cursor = line
            while true {
                let nextLocation = NSMaxRange(cursor.range)
                if nextLocation >= (context.text as NSString).length { break }
                let next = LineHelpers.line(in: context.text, containing: nextLocation)
                if next.range.location == cursor.range.location { break }
                guard let parsed = TableLayout.outerRow(next.content) else { break }
                if LineHelpers.locationIsInsideFence(in: context.text, location: next.range.location) {
                    break
                }
                lines.append(next)
                rows.append(parsed)
                cursor = next
            }
            let start = lines[0].range.location
            let end = NSMaxRange(lines[lines.count - 1].range)
            return Block(
                range: NSRange(location: start, length: end - start),
                rows: rows,
                trailingNewline: lines.last?.hasTrailingNewline ?? false,
                row: rowIndex,
                column: span.column,
                offset: span.offset(for: local)
            )
        }

        func edit(
            in context: EditingContext,
            row: Int,
            column: Int,
            offset: Int,
            atStart: Bool
        ) -> TextEdit {
            let formatted = TableLayout.format(rows)
            let lines = formatted.components(separatedBy: "\n")
            if trailingNewline == false, lines.count == rows.count {
                // format() does not add a trailing newline. Keep that.
            }
            let replacement = formatted + (trailingNewline ? "\n" : "")
            let caret = caretLocation(in: formatted.components(separatedBy: "\n"), row: row, column: column, offset: offset, atStart: atStart)
            let original = (context.text as NSString).substring(with: range)
            // A caret in an already formatted row only moves. A selection still
            // replaces the block so the edit carries the cell text and clears the selection.
            if replacement == original, context.selectedRange.length == 0 {
                return TextEdit.moveCursor(to: range.location + caret)
            }
            return TextEdit(
                range: range,
                replacement: replacement,
                selectedRange: NSRange(location: range.location + caret, length: 0)
            )
        }
    }
}

extension TableEditing {
    struct LineRow {
        var row: TableLayout.Row
        var spans: [Span]
    }

    static func lineRow(_ line: LineInfo) -> LineRow? {
        guard let row = TableLayout.outerRow(line.content) else { return nil }
        let ns = line.content as NSString
        let indent = (row.indent as NSString).length
        guard indent < ns.length, ns.character(at: indent) == 124 else { return nil }
        var spans: [Span] = []
        var index = indent
        var column = 0
        // Opening pipe, then fields separated by unescaped pipes, then the final pipe.
        index += 1
        var fieldStart = index
        var slashes = 0
        while index < ns.length {
            let unit = ns.character(at: index)
            if unit == 92 {
                slashes += 1
                index += 1
                continue
            }
            if unit == 124, slashes % 2 == 0 {
                spans.append(span(column: column, rawStart: fieldStart, rawEnd: index, line: ns))
                column += 1
                index += 1
                fieldStart = index
                slashes = 0
                continue
            }
            slashes = 0
            index += 1
        }
        guard !spans.isEmpty else { return nil }
        // `end` is the closing pipe. A caret on that pipe belongs to the cell.
        // A caret in spaces after the row's final pipe is outside every span.
        return LineRow(row: row, spans: spans)
    }

    static func span(column: Int, rawStart: Int, rawEnd: Int, line: NSString) -> Span {
        let raw = line.substring(with: NSRange(location: rawStart, length: max(0, rawEnd - rawStart)))
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        let lead = (raw as NSString).rangeOfCharacter(from: CharacterSet.whitespaces.inverted).location
        let contentStart = lead == NSNotFound ? rawStart : rawStart + lead
        let contentLength = (trimmed as NSString).length
        return Span(
            column: column,
            start: rawStart - 1,
            end: rawEnd,
            contentStart: contentStart,
            contentLength: contentLength
        )
    }

    static func span(in spans: [Span], containing local: Int, end: Int?) -> Span? {
        spans.first { local >= $0.start && local <= $0.end }
    }
}

extension TableEditing.Span {
    func offset(for local: Int) -> Int {
        if local <= contentStart { return 0 }
        return min(contentLength, local - contentStart)
    }
}

extension TableEditing.Block {
    func caretLocation(in lines: [String], row: Int, column: Int, offset: Int, atStart: Bool) -> Int {
        var location = 0
        for index in 0..<row {
            location += (lines[index] as NSString).length + 1
        }
        let line = lines[row]
        let info = LineInfo(
            range: NSRange(location: 0, length: (line as NSString).length),
            content: line,
            indent: LineHelpers.leadingWhitespace(of: line),
            hasTrailingNewline: false
        )
        let parsed = TableEditing.lineRow(info)
        let span = parsed?.spans.first { $0.column == column } ?? parsed?.spans.last
        let origin = span?.contentStart ?? 0
        let placed = atStart ? origin : origin + min(offset, span?.contentLength ?? 0)
        return location + placed
    }
}
