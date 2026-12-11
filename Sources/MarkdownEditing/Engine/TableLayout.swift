import Foundation

enum TableLayout {
    struct Separator: Equatable {
        var leftColon: Bool
        var rightColon: Bool

        static func parse(_ trimmed: String) -> Separator? {
            guard !trimmed.isEmpty else { return nil }
            var body = trimmed
            var left = false
            var right = false
            if body.first == ":" {
                left = true
                body.removeFirst()
            }
            if body.last == ":" {
                guard !body.isEmpty else { return nil }
                right = true
                body.removeLast()
            }
            guard !body.isEmpty, body.allSatisfy({ $0 == "-" }) else { return nil }
            return Separator(leftColon: left, rightColon: right)
        }
    }

    struct Cell: Equatable {
        var content: String
        var separator: Separator?

        init(raw: String) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            content = trimmed
            separator = Separator.parse(trimmed)
        }

        static func empty(separator: Bool) -> Cell {
            if separator {
                return Cell(raw: "---")
            }
            return Cell(raw: "")
        }
    }

    struct Row: Equatable {
        var indent: String
        var cells: [Cell]
    }

    static func outerRow(_ line: String) -> Row? {
        let indent = LineHelpers.leadingWhitespace(of: line)
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2, trimmed.hasPrefix("|"), trimmed.hasSuffix("|") else {
            return nil
        }
        let inner = String(trimmed.dropFirst().dropLast())
        return Row(indent: indent, cells: splitFields(inner).map(Cell.init(raw:)))
    }

    /// A cleanup line: any line with two or more cells. Indent is dropped by the caller.
    static func cleanupRow(_ line: String) -> Row? {
        guard line.contains("|") else { return nil }
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        var body = trimmed.hasPrefix("|") ? String(trimmed.dropFirst()) : trimmed
        if body.hasSuffix("|") { body.removeLast() }
        let cells = splitFields(body).map(Cell.init(raw:))
        guard cells.count >= 2 else { return nil }
        return Row(indent: "", cells: cells)
    }

    static func splitFields(_ inner: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var index = inner.startIndex
        while index < inner.endIndex {
            let character = inner[index]
            if character == "\\" {
                var slashes = 0
                while index < inner.endIndex, inner[index] == "\\" {
                    current.append("\\")
                    slashes += 1
                    index = inner.index(after: index)
                }
                if slashes % 2 == 1, index < inner.endIndex, inner[index] == "|" {
                    current.append("|")
                    index = inner.index(after: index)
                }
                continue
            }
            if character == "|" {
                fields.append(current)
                current = ""
                index = inner.index(after: index)
                continue
            }
            current.append(character)
            index = inner.index(after: index)
        }
        fields.append(current)
        return fields
    }

    static func rectangularize(_ rows: [Row]) -> [Row] {
        let columns = rows.map(\.cells.count).max() ?? 0
        return rows.map { row in
            var copy = row
            let padSeparator = !row.cells.isEmpty && row.cells.allSatisfy { $0.separator != nil }
            while copy.cells.count < columns {
                copy.cells.append(.empty(separator: padSeparator))
            }
            return copy
        }
    }

    enum ColumnAlignment {
        case left, center, right
    }

    static func format(_ rows: [Row]) -> String {
        let widths = columnWidths(rows)
        let alignments = columnAlignments(rows, count: widths.count)
        return rows.map { formatLine($0, widths: widths, alignments: alignments) }.joined(separator: "\n")
    }

    /// The first separator cell in a column sets its alignment. A column with none stays left.
    static func columnAlignments(_ rows: [Row], count: Int) -> [ColumnAlignment] {
        var alignments = Array(repeating: ColumnAlignment.left, count: count)
        var seen = Array(repeating: false, count: count)
        for row in rows {
            for (index, cell) in row.cells.enumerated() where index < count {
                guard !seen[index], let separator = cell.separator else { continue }
                seen[index] = true
                alignments[index] = alignment(of: separator)
            }
        }
        return alignments
    }

    static func alignment(of separator: Separator) -> ColumnAlignment {
        if separator.leftColon, separator.rightColon { return .center }
        if separator.rightColon { return .right }
        return .left
    }

    static func columnWidths(_ rows: [Row]) -> [Int] {
        let count = rows.map(\.cells.count).max() ?? 0
        var widths = Array(repeating: 0, count: count)
        for row in rows {
            for (index, cell) in row.cells.enumerated() {
                let length: Int
                if let separator = cell.separator {
                    let markers = (separator.leftColon ? 1 : 0) + (separator.rightColon ? 1 : 0)
                    length = max(cell.content.count, 3 + markers)
                } else {
                    length = cell.content.count
                }
                widths[index] = max(widths[index], length)
            }
        }
        return widths
    }

    static func formatLine(_ row: Row, widths: [Int], alignments: [ColumnAlignment]) -> String {
        let rendered = row.cells.enumerated().map { index, cell in
            render(
                cell,
                width: index < widths.count ? widths[index] : cell.content.count,
                alignment: index < alignments.count ? alignments[index] : .left
            )
        }
        return row.indent + "|" + rendered.joined(separator: "|") + "|"
    }

    static func render(_ cell: Cell, width: Int, alignment: ColumnAlignment) -> String {
        if let separator = cell.separator {
            let markers = (separator.leftColon ? 1 : 0) + (separator.rightColon ? 1 : 0)
            let dashes = max(3, width - markers)
            let body = (separator.leftColon ? ":" : "")
                + String(repeating: "-", count: dashes)
                + (separator.rightColon ? ":" : "")
            return " " + body + " "
        }
        let shortfall = max(0, width - cell.content.count)
        let leading: Int
        let trailing: Int
        switch alignment {
        case .left:
            leading = 0
            trailing = shortfall
        case .right:
            leading = shortfall
            trailing = 0
        case .center:
            leading = shortfall / 2
            trailing = shortfall - leading
        }
        let padded = String(repeating: " ", count: leading)
            + cell.content
            + String(repeating: " ", count: trailing)
        return " " + padded + " "
    }
}
