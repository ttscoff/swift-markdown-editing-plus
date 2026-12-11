import Foundation

public enum TableEditing {
    public static func tab(in context: EditingContext, backtab: Bool) -> TextEdit? {
        guard let block = Block.find(in: context) else {
            if backtab { return nil }
            return startRow(in: context)
        }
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

    public static func newline(in context: EditingContext) -> TextEdit? {
        guard let block = Block.find(in: context) else { return nil }
        return block.newline(in: context)
    }

    /// Inserts a blank row below the current one. The following rows move down.
    public static func commandReturn(in context: EditingContext) -> TextEdit? {
        insertRow(in: context, above: false)
    }

    /// Inserts a blank row above or below the caret's row. Returns nil outside a table.
    /// The alignment row stays directly under the header.
    public static func insertRow(in context: EditingContext, above: Bool) -> TextEdit? {
        guard let block = blockForRowInsert(in: context) else { return nil }
        return block.insertRow(above: above, in: context)
    }

    /// The row under the caret, including a caret in the indent or past the closing pipe.
    /// A caret in either of those spots is still on the row, so inserting a row stays in the table.
    private static func blockForRowInsert(in context: EditingContext) -> Block? {
        if let block = Block.find(in: context) { return block }
        let caret = min(max(0, context.selectedRange.location), context.utf16Length)
        let line = LineHelpers.line(in: context.text, containing: caret)
        guard !LineHelpers.locationIsInsideFence(in: context.text, location: line.range.location) else {
            return nil
        }
        guard let origin = lineRow(line), let first = origin.spans.first, let last = origin.spans.last else {
            return nil
        }
        let local = caret - line.range.location
        let clamped = min(max(local, first.start), last.end)
        let probe = EditingContext(
            text: context.text,
            selectedRange: NSRange(location: line.range.location + clamped, length: 0),
            style: context.style
        )
        return Block.find(in: probe)
    }

    /// Swaps the caret's column with the neighbor on that side, in every row.
    /// The alignment marker moves with the column. Nil outside a table. At either
    /// edge the caret stays and the text is unchanged.
    public static func moveColumn(in context: EditingContext, right: Bool) -> TextEdit? {
        let probe = EditingContext(
            text: context.text,
            selectedRange: NSRange(location: context.selectedRange.location, length: 0),
            style: context.style
        )
        guard var block = Block.find(in: probe) else { return nil }
        let rows = TableLayout.rectangularize(block.rows)
        let count = rows.map(\.cells.count).max() ?? 0
        let destination = block.column + (right ? 1 : -1)
        guard destination >= 0, destination < count else {
            return TextEdit.moveCursor(to: context.selectedRange.location)
        }
        var swapped = rows
        for index in swapped.indices {
            swapped[index].cells.swapAt(block.column, destination)
        }
        block.rows = swapped
        return block.edit(
            in: context,
            row: block.row,
            column: destination,
            offset: block.offset,
            atStart: false
        )
    }

    /// `| word` is not a row yet. Tab closes that cell, adds the row's closing
    /// pipe, and leaves the caret in the new cell so the next Tab adds a column.
    private static func startRow(in context: EditingContext) -> TextEdit? {
        guard context.selectedRange.length == 0 else { return nil }
        let caret = context.selectedRange.location
        guard !LineHelpers.locationIsInsideFence(in: context.text, location: caret) else {
            return nil
        }
        let line = LineHelpers.line(in: context.text, containing: caret)
        let ns = line.content as NSString
        let indent = LineHelpers.leadingWhitespace(of: line.content)
        let indentLength = (indent as NSString).length
        let local = caret - line.range.location
        guard local >= indentLength, indentLength < ns.length else { return nil }
        guard ns.character(at: indentLength) == 124 else { return nil }

        var index = indentLength + 1
        var slashes = 0
        var hasWord = false
        while index < ns.length {
            let unit = ns.character(at: index)
            if unit == 92 {
                slashes += 1
                index += 1
                continue
            }
            if unit == 124, slashes % 2 == 0 { return nil }
            if let scalar = UnicodeScalar(unit), !CharacterSet.whitespaces.contains(scalar) {
                hasWord = true
            }
            slashes = 0
            index += 1
        }
        guard hasWord else { return nil }

        let inner = ns.substring(from: indentLength + 1)
        let row = TableLayout.Row(
            indent: indent,
            cells: [TableLayout.Cell(raw: inner), .empty(separator: false)]
        )
        let block = Block(
            range: line.range,
            rows: [row],
            trailingNewline: line.hasTrailingNewline,
            row: 0,
            column: 0,
            offset: 0
        )
        return block.edit(in: context, row: 0, column: 1, offset: 0, atStart: true)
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
            guard let span = TableEditing.span(in: origin.spans, containing: local) else { return nil }

            if context.selectedRange.length > 0 {
                let end = NSMaxRange(context.selectedRange) - 1
                let endLine = LineHelpers.line(in: context.text, containing: end)
                guard endLine.range.location == line.range.location else { return nil }
                guard let endSpan = TableEditing.span(in: origin.spans, containing: end - line.range.location),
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
            let replacement = formatted + (trailingNewline ? "\n" : "")
            let caret = caretLocation(in: lines, row: row, column: column, offset: offset, atStart: atStart)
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
        // `end` is the closing pipe. An interior pipe belongs to the next cell.
        // Only the row's final pipe belongs to the last cell.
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

    static func span(in spans: [Span], containing local: Int) -> Span? {
        for (index, span) in spans.enumerated() {
            let includesEnd = index == spans.count - 1
            let endMatch = includesEnd ? local <= span.end : local < span.end
            if local >= span.start, endMatch {
                return span
            }
        }
        return nil
    }
}

extension TableEditing.Span {
    func offset(for local: Int) -> Int {
        if local <= contentStart { return 0 }
        return min(contentLength, local - contentStart)
    }
}

extension TableEditing.Block {
    func newline(in context: EditingContext) -> TextEdit {
        var rows = TableLayout.rectangularize(self.rows)
        let contentIndexes = rows.indices.filter { index in
            rows[index].cells.contains { $0.separator == nil }
        }
        let isSeparator = !rows[row].cells.isEmpty && rows[row].cells.allSatisfy { $0.separator != nil }
        let indent = rows[row].indent

        if isSeparator {
            if let destination = contentIndexes.first(where: { $0 > row }) {
                var copy = self
                copy.rows = rows
                return copy.edit(in: context, row: destination, column: 0, offset: 0, atStart: true)
            }
            let count = rows.map(\.cells.count).max() ?? 1
            rows.append(TableLayout.Row(
                indent: indent,
                cells: Array(repeating: TableLayout.Cell.empty(separator: false), count: count)
            ))
            var copy = self
            copy.rows = rows
            return copy.edit(in: context, row: rows.count - 1, column: 0, offset: 0, atStart: true)
        }

        let firstContent = contentIndexes.first
        let hasSeparator = rows.contains { row in
            !row.cells.isEmpty && row.cells.allSatisfy { $0.separator != nil }
        }
        if firstContent == row, !hasSeparator {
            let count = rows.map(\.cells.count).max() ?? 1
            let separator = TableLayout.Row(
                indent: indent,
                cells: Array(repeating: TableLayout.Cell.empty(separator: true), count: count)
            )
            rows.insert(separator, at: row + 1)
            let later = rows.indices.first { index in
                index > row + 1 && rows[index].cells.contains { $0.separator == nil }
            }
            if let later {
                var copy = self
                copy.rows = rows
                return copy.edit(in: context, row: later, column: 0, offset: 0, atStart: true)
            }
            rows.insert(
                TableLayout.Row(indent: indent, cells: Array(repeating: TableLayout.Cell.empty(separator: false), count: count)),
                at: row + 2
            )
            var copy = self
            copy.rows = rows
            return copy.edit(in: context, row: row + 2, column: 0, offset: 0, atStart: true)
        }

        let empty = rows[row].cells.allSatisfy { $0.content.isEmpty }
        if empty {
            var copy = self
            copy.rows = rows
            return copy.edit(in: context, row: row, column: 0, offset: 0, atStart: true)
        }

        if let destination = rows.indices.first(where: { index in
            index > row && rows[index].cells.contains { $0.separator == nil }
        }) {
            var copy = self
            copy.rows = rows
            return copy.edit(in: context, row: destination, column: 0, offset: 0, atStart: true)
        }

        let count = rows.map(\.cells.count).max() ?? 1
        let blankRow = TableLayout.Row(
            indent: indent,
            cells: Array(repeating: TableLayout.Cell.empty(separator: false), count: count)
        )
        var insertAt = row + 1
        while insertAt < rows.count, rows[insertAt].cells.allSatisfy({ $0.separator != nil }) {
            insertAt += 1
        }
        rows.insert(blankRow, at: insertAt)
        var copy = self
        copy.rows = rows
        return copy.edit(in: context, row: insertAt, column: 0, offset: 0, atStart: true)
    }

    func insertRow(above: Bool, in context: EditingContext) -> TextEdit {
        var rows = TableLayout.rectangularize(self.rows)
        func isSeparator(_ index: Int) -> Bool {
            let cells = rows[index].cells
            return !cells.isEmpty && cells.allSatisfy { $0.separator != nil }
        }
        func blankRow(like index: Int) -> TableLayout.Row {
            let count = rows.map(\.cells.count).max() ?? 1
            return TableLayout.Row(
                indent: rows[index].indent,
                cells: Array(repeating: TableLayout.Cell.empty(separator: false), count: count)
            )
        }
        func place(_ blank: TableLayout.Row, at index: Int) -> TextEdit {
            rows.insert(blank, at: index)
            var copy = self
            copy.rows = rows
            return copy.edit(in: context, row: index, column: 0, offset: 0, atStart: true)
        }

        let anchor: Int
        let insertAbove: Bool
        if isSeparator(row) {
            if above, let previous = (0..<row).last(where: { !isSeparator($0) }) {
                anchor = previous
                insertAbove = true
            } else {
                var index = row + 1
                while index < rows.count, isSeparator(index) { index += 1 }
                return place(blankRow(like: row), at: index)
            }
        } else {
            anchor = row
            insertAbove = above
        }

        if !insertAbove {
            var index = anchor + 1
            while index < rows.count, isSeparator(index) { index += 1 }
            return place(blankRow(like: anchor), at: index)
        }

        let separatorFollows = anchor + 1 < rows.count && isSeparator(anchor + 1)
        let isFirstContent = !(0..<anchor).contains { !isSeparator($0) }
        if isFirstContent, separatorFollows {
            let blank = blankRow(like: anchor)
            rows.insert(blank, at: anchor)
            let separatorStart = anchor + 2
            var separatorEnd = separatorStart
            while separatorEnd < rows.count, isSeparator(separatorEnd) { separatorEnd += 1 }
            let separators = Array(rows[separatorStart..<separatorEnd])
            rows.removeSubrange(separatorStart..<separatorEnd)
            rows.insert(contentsOf: separators, at: anchor + 1)
            var copy = self
            copy.rows = rows
            return copy.edit(in: context, row: anchor, column: 0, offset: 0, atStart: true)
        }

        return place(blankRow(like: anchor), at: anchor)
    }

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
