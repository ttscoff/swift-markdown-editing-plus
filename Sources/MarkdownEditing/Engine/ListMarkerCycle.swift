import Foundation

public enum ListMarkerCycle {
    public static func cycle(in context: EditingContext) -> TextEdit? {
        let lines = affectedLines(in: context)
        guard let line = lines.first else { return nil }
        if lines.count == 1 {
            return cycleLine(line, in: context)
        }
        return cycleLines(lines, in: context)
    }

    private static func cycleLine(_ line: LineInfo, in context: EditingContext) -> TextEdit? {
        let indent = line.indent
        let body = LineHelpers.stripLeadingWhitespace(line.content)
        let bullet = context.style.unorderedBullet.rawValue

        let newContent: String
        let cursorDelta: Int

        if let match = LineHelpers.listMatch(in: line.content) {
            switch match.kind {
            case .unordered, .task:
                let orderedNumber = previousOrderedNumber(
                    in: context.text,
                    indent: indent,
                    before: line.range.location
                ).map { $0 + 1 } ?? 1
                newContent = indent + "\(orderedNumber). " + match.content
                cursorDelta = (newContent as NSString).length - (line.content as NSString).length
            case .ordered:
                newContent = indent + match.content
                cursorDelta = (newContent as NSString).length - (line.content as NSString).length
            }
        } else if LineHelpers.isBlankOrWhitespace(line.content) {
            newContent = indent + "\(bullet) "
            cursorDelta = (newContent as NSString).length - (line.content as NSString).length
        } else {
            // Paragraph → unordered. **bold** is a paragraph.
            newContent = indent + "\(bullet) " + body
            cursorDelta = ( "\(bullet) " as NSString).length
        }

        let trailing = line.hasTrailingNewline ? "\n" : ""
        let newCursor = max(line.range.location, context.selectedRange.location + cursorDelta)
        return TextEdit(
            range: line.range,
            replacement: newContent + trailing,
            selectedRange: NSRange(location: min(newCursor, line.range.location + (newContent as NSString).length), length: 0)
        )
    }

    private static func previousOrderedNumber(in text: String, indent: String, before location: Int) -> Int? {
        guard location > 0 else { return nil }
        let line = LineHelpers.line(in: text, containing: location - 1)
        if line.indent == indent, let match = LineHelpers.listMatch(in: line.content),
           case .ordered(let number, _) = match.kind {
            return number
        }
        return nil
    }

    /// One step for the whole selection: paragraphs become bullets, bullets become
    /// a numbered list, numbered lines lose their markers. Mixed lines follow that
    /// same step instead of each line cycling on its own.
    private static func cycleLines(_ lines: [LineInfo], in context: EditingContext) -> TextEdit? {
        let classified = classify(lines, tabWidth: context.style.tabWidth)
        let items = classified.filter { $0.role == .item }
        guard !items.isEmpty else { return nil }
        let action = groupAction(for: items.map(\.line))
        var nextNumbers: [String: Int] = [:]
        var rebuilt = ""
        for entry in classified {
            let content: String
            if entry.role == .item {
                content = convert(entry.line, action: action, in: context, nextNumbers: &nextNumbers)
            } else {
                content = entry.line.content
            }
            rebuilt += content
            if entry.line.hasTrailingNewline {
                rebuilt += "\n"
            }
        }
        let full = NSRange(
            location: lines[0].range.location,
            length: NSMaxRange(lines[lines.count - 1].range) - lines[0].range.location
        )
        let original = (context.text as NSString).substring(with: full)
        guard rebuilt != original else { return nil }
        return TextEdit(
            range: full,
            replacement: rebuilt,
            selectedRange: NSRange(location: full.location, length: (rebuilt as NSString).length)
        )
    }

    private struct ClassifiedLine {
        var line: LineInfo
        var role: Role

        enum Role {
            case blank, continuation, item
        }
    }

    /// Blank lines stay blank. A line with no marker that is indented past the
    /// items is a continuation paragraph and stays one. Marker lines always cycle,
    /// including nested items. After markers are gone, only the shallowest indent
    /// is treated as items, so a continuation keeps its indent.
    private static func classify(_ lines: [LineInfo], tabWidth: Int) -> [ClassifiedLine] {
        func column(_ line: LineInfo) -> Int {
            LineHelpers.indentColumn(of: line.indent, tabWidth: tabWidth)
        }
        let markerColumns = lines.compactMap { line -> Int? in
            guard !LineHelpers.isBlankOrWhitespace(line.content),
                  LineHelpers.listMatch(in: line.content) != nil else { return nil }
            return column(line)
        }
        let contentColumns = lines.compactMap { line -> Int? in
            guard !LineHelpers.isBlankOrWhitespace(line.content) else { return nil }
            return column(line)
        }
        let base = markerColumns.min() ?? contentColumns.min() ?? 0
        return lines.map { line in
            if LineHelpers.isBlankOrWhitespace(line.content) {
                return ClassifiedLine(line: line, role: .blank)
            }
            let isMarker = LineHelpers.listMatch(in: line.content) != nil
            if !isMarker, column(line) > base {
                return ClassifiedLine(line: line, role: .continuation)
            }
            return ClassifiedLine(line: line, role: .item)
        }
    }

    private enum MarkerKind {
        case plain, bullet, ordered
    }

    private enum GroupAction {
        case addBullet, number, remove
    }

    private static func markerKind(of content: String) -> MarkerKind {
        guard let match = LineHelpers.listMatch(in: content) else { return .plain }
        switch match.kind {
        case .ordered:
            return .ordered
        case .unordered, .task:
            return .bullet
        }
    }

    private static func groupAction(for lines: [LineInfo]) -> GroupAction {
        var plain = 0
        var bullet = 0
        var ordered = 0
        for line in lines {
            switch markerKind(of: line.content) {
            case .plain: plain += 1
            case .bullet: bullet += 1
            case .ordered: ordered += 1
            }
        }
        let remove = (plain > 0 && (bullet > 0 || ordered > 0)) || (ordered > 0 && bullet == 0)
        if remove { return .remove }
        if bullet > 0 { return .number }
        return .addBullet
    }

    private static func convert(
        _ line: LineInfo,
        action: GroupAction,
        in context: EditingContext,
        nextNumbers: inout [String: Int]
    ) -> String {
        let indent = line.indent
        let bullet = context.style.unorderedBullet.rawValue
        switch action {
        case .addBullet:
            if LineHelpers.listMatch(in: line.content) != nil { return line.content }
            if LineHelpers.isBlankOrWhitespace(line.content) {
                return indent + "\(bullet) "
            }
            let body = LineHelpers.stripLeadingWhitespace(line.content)
            return indent + "\(bullet) " + body
        case .number:
            guard let match = LineHelpers.listMatch(in: line.content) else { return line.content }
            let number = nextOrderedNumber(
                indent: indent,
                before: line.range.location,
                in: context.text,
                nextNumbers: &nextNumbers
            )
            return indent + "\(number). " + match.content
        case .remove:
            guard let match = LineHelpers.listMatch(in: line.content) else { return line.content }
            return indent + match.content
        }
    }

    private static func nextOrderedNumber(
        indent: String,
        before location: Int,
        in text: String,
        nextNumbers: inout [String: Int]
    ) -> Int {
        if let number = nextNumbers[indent] {
            nextNumbers[indent] = number + 1
            return number
        }
        let number = (previousOrderedNumber(in: text, indent: indent, before: location) ?? 0) + 1
        nextNumbers[indent] = number + 1
        return number
    }

    private static func affectedLines(in context: EditingContext) -> [LineInfo] {
        let ns = context.text as NSString
        let selection = context.selectedRange
        let startLine = LineHelpers.line(in: context.text, containing: selection.location)
        if ns.length == 0 { return [startLine] }
        let endLocation = max(selection.location, NSMaxRange(selection) - (selection.length > 0 ? 1 : 0))
        let endLine = LineHelpers.line(in: context.text, containing: min(endLocation, ns.length))

        var lines: [LineInfo] = []
        var pos = startLine.range.location
        while pos <= endLine.range.location, pos < ns.length {
            let info = LineHelpers.line(in: context.text, containing: pos)
            lines.append(info)
            let next = NSMaxRange(info.range)
            if next <= pos { break }
            if info.range.location >= endLine.range.location { break }
            pos = next
        }
        return lines.isEmpty ? [startLine] : lines
    }
}
