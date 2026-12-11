import Foundation

public enum SemanticSelection {
    public enum Level: Int, CaseIterable, Sendable {
        case caret = 0
        case word
        case delimiter
        case sentence
        case cell
        case paragraph
        case block
        case structure
        case document
    }

    /// Expand to the next semantic unit that strictly contains the current selection.
    /// Ignores any stored level — growth is based only on `context.selectedRange`.
    public static func expand(in context: EditingContext, from level: Level = .caret) -> (range: NSRange, level: Level)? {
        _ = level // kept for API compatibility; selection drives expansion
        let current = context.selectedRange
        let anchor = expansionAnchor(for: current, in: context.text)

        for next in Level.allCases where next.rawValue > Level.caret.rawValue {
            guard let candidate = range(for: next, at: anchor, current: current, in: context.text) else {
                continue
            }
            if isStrictExpansion(from: current, to: candidate) {
                return (candidate, next)
            }
        }

        let doc = NSRange(location: 0, length: context.utf16Length)
        if isStrictExpansion(from: current, to: doc) {
            return (doc, .document)
        }
        return nil
    }

    public static func shrink(
        in context: EditingContext,
        stack: [NSRange]
    ) -> (range: NSRange, stack: [NSRange])? {
        var stack = stack
        guard let previous = stack.popLast() else { return nil }
        _ = context
        return (previous, stack)
    }

    public static func range(
        for level: Level,
        at location: Int,
        current: NSRange,
        in text: String
    ) -> NSRange? {
        let ns = text as NSString
        let loc = min(max(0, location), ns.length)
        switch level {
        case .caret:
            return NSRange(location: loc, length: 0)
        case .word:
            return ns.rangeOfWord(at: loc)
        case .delimiter:
            return innermostDelimiter(containing: current, at: loc, in: text)
        case .sentence:
            return sentenceRange(at: loc, in: text)
        case .cell:
            return tableCellInterior(at: loc, in: text)
        case .paragraph:
            return ns.paragraphRange(for: NSRange(location: loc, length: 0))
        case .block:
            if let item = listItem(at: loc, in: text) {
                return item
            }
            return contiguousBlock(at: loc, in: text)
        case .structure:
            return structuralBlock(at: loc, in: text)
        case .document:
            return NSRange(location: 0, length: ns.length)
        }
    }

    // MARK: - Helpers

    private static func expansionAnchor(for selection: NSRange, in text: String) -> Int {
        let ns = text as NSString
        if selection.length == 0 {
            return min(max(0, selection.location), ns.length)
        }
        // Prefer a point inside the selection so delimiter/word probes stay meaningful.
        return min(selection.location + selection.length / 2, max(0, ns.length - 1))
    }

    private static func isStrictExpansion(from current: NSRange, to candidate: NSRange) -> Bool {
        guard candidate.length > current.length else { return false }
        if current.length == 0 {
            // Caret: candidate must cover the caret position (at end-of-doc, location == length is OK).
            return candidate.location <= current.location
                && current.location <= NSMaxRange(candidate)
        }
        let union = NSUnionRange(current, candidate)
        return NSEqualRanges(union, candidate)
    }

    private static func sentenceRange(at location: Int, in text: String) -> NSRange? {
        let ns = text as NSString
        let para = ns.paragraphRange(for: NSRange(location: location, length: 0))
        // A sentence in a table stays inside the current cell.
        let limit = tableCellInterior(at: location, in: text) ?? para
        var start = limit.location
        var end = NSMaxRange(limit)
        let punctuation = CharacterSet(charactersIn: ".!?")
        var foundStart = false
        var foundEnd = false

        var i = location
        while i > limit.location {
            let ch = ns.character(at: i - 1)
            if let scalar = UnicodeScalar(ch), punctuation.contains(scalar) {
                start = i
                foundStart = true
                break
            }
            i -= 1
        }
        i = location
        while i < NSMaxRange(limit) {
            let ch = ns.character(at: i)
            if let scalar = UnicodeScalar(ch), punctuation.contains(scalar) {
                end = i + 1
                foundEnd = true
                break
            }
            i += 1
        }

        // No sentence boundaries in this paragraph — skip this level so expand
        // goes word → paragraph instead of a fake "sentence" that is the paragraph.
        if !foundStart, !foundEnd {
            return nil
        }

        let range = NSRange(location: start, length: end - start)
        return range.length > 0 ? range : nil
    }

    /// Text between the pipes of the cell containing `location`, not the pipes.
    /// Nil outside a table, inside a fence, on a pipe, or in an empty cell.
    private static func tableCellInterior(at location: Int, in text: String) -> NSRange? {
        guard !LineHelpers.locationIsInsideFence(in: text, location: location) else { return nil }
        let line = LineHelpers.line(in: text, containing: location)
        guard let parsed = TableEditing.lineRow(line) else { return nil }
        let local = location - line.range.location
        guard let span = TableEditing.span(in: parsed.spans, containing: local) else { return nil }
        let start = line.range.location + span.start + 1
        let end = line.range.location + span.end
        guard end > start else { return nil }
        let range = NSRange(location: start, length: end - start)
        guard location >= range.location, location <= NSMaxRange(range) else { return nil }
        return range
    }

    private static func contiguousBlock(at location: Int, in text: String) -> NSRange {
        let ns = text as NSString
        var startLine = LineHelpers.line(in: text, containing: location)
        var endLine = startLine
        while startLine.range.location > 0 {
            let prev = LineHelpers.line(in: text, containing: startLine.range.location - 1)
            if LineHelpers.isBlankOrWhitespace(prev.content) { break }
            startLine = prev
        }
        while NSMaxRange(endLine.range) < ns.length {
            let next = LineHelpers.line(in: text, containing: NSMaxRange(endLine.range))
            if LineHelpers.isBlankOrWhitespace(next.content) { break }
            endLine = next
        }
        return NSRange(
            location: startLine.range.location,
            length: NSMaxRange(endLine.range) - startLine.range.location
        )
    }

    /// The list item under the caret, including indented continuation lines.
    /// A caret on a continuation line belongs to the marker above it.
    private static func listItem(at location: Int, in text: String) -> NSRange? {
        guard let marker = owningListMarker(at: location, in: text) else { return nil }
        let ns = text as NSString
        let base = LineHelpers.indentColumn(of: marker.indent, tabWidth: 4)
        var end = marker
        var position = NSMaxRange(marker.range)
        while position < ns.length {
            let next = LineHelpers.line(in: text, containing: position)
            if next.range.location <= end.range.location { break }
            if LineHelpers.isBlankOrWhitespace(next.content) { break }
            let column = LineHelpers.indentColumn(of: next.indent, tabWidth: 4)
            if LineHelpers.listMatch(in: next.content) != nil, column <= base { break }
            if LineHelpers.listMatch(in: next.content) == nil, column <= base { break }
            end = next
            position = NSMaxRange(next.range)
        }
        return NSRange(
            location: marker.range.location,
            length: NSMaxRange(end.range) - marker.range.location
        )
    }

    private static func owningListMarker(at location: Int, in text: String) -> LineInfo? {
        var line = LineHelpers.line(in: text, containing: location)
        if LineHelpers.listMatch(in: line.content) != nil {
            return line
        }
        while line.range.location > 0 {
            let previous = LineHelpers.line(in: text, containing: line.range.location - 1)
            if previous.range.location >= line.range.location { return nil }
            if LineHelpers.isBlankOrWhitespace(previous.content) { return nil }
            if LineHelpers.listMatch(in: previous.content) != nil {
                let markerColumn = LineHelpers.indentColumn(of: previous.indent, tabWidth: 4)
                let lineColumn = LineHelpers.indentColumn(of: line.indent, tabWidth: 4)
                return lineColumn > markerColumn ? previous : nil
            }
            if previous.indent.isEmpty { return nil }
            line = previous
        }
        return nil
    }

    private static func structuralBlock(at location: Int, in text: String) -> NSRange {
        if let marker = owningListMarker(at: location, in: text) {
            return listStructure(at: marker.range.location, in: text)
        }
        let line = LineHelpers.line(in: text, containing: location)
        if LineHelpers.blockquotePrefix(of: line.content) != nil
            || LineHelpers.isFenceLine(line.content) != nil
            || LineHelpers.locationIsInsideFence(in: text, location: location) {
            return contiguousBlock(at: location, in: text)
        }
        return contiguousBlock(at: location, in: text)
    }

    /// Whole list run: contiguous list items (and their nested continuations) around `location`.
    private static func listStructure(at location: Int, in text: String) -> NSRange {
        let ns = text as NSString
        var startLine = LineHelpers.line(in: text, containing: location)
        var endLine = startLine

        while startLine.range.location > 0 {
            let prev = LineHelpers.line(in: text, containing: startLine.range.location - 1)
            if LineHelpers.isBlankOrWhitespace(prev.content) { break }
            if LineHelpers.listMatch(in: prev.content) == nil,
               LineHelpers.leadingWhitespace(of: prev.content).isEmpty {
                break
            }
            startLine = prev
        }
        while NSMaxRange(endLine.range) < ns.length {
            let next = LineHelpers.line(in: text, containing: NSMaxRange(endLine.range))
            if LineHelpers.isBlankOrWhitespace(next.content) { break }
            if LineHelpers.listMatch(in: next.content) == nil,
               LineHelpers.leadingWhitespace(of: next.content).isEmpty {
                break
            }
            endLine = next
        }
        return NSRange(
            location: startLine.range.location,
            length: NSMaxRange(endLine.range) - startLine.range.location
        )
    }

    private static func innermostDelimiter(
        containing current: NSRange,
        at location: Int,
        in text: String
    ) -> NSRange? {
        let pairs: [(Character, Character)] = [
            ("`", "`"), ("*", "*"), ("_", "_"),
            ("\"", "\""), ("'", "'"),
            ("(", ")"), ("[", "]"), ("{", "}"), ("<", ">")
        ]
        let ns = text as NSString
        // A pair on another line is not a step between a word and the sentence.
        // Brackets inside inline code are not pairs either: `[[` must not match
        // the `]` in `][` on the next line.
        let hidden = inlineCodeInteriors(in: ns)
        let cellBoundaries = tableCellBoundaries(in: text)
        var best: NSRange?
        for (open, close) in pairs {
            let isCodeMarker = open == "`"
            var stack: [Int] = []
            for i in 0..<ns.length {
                guard let ch = ns.character(atUTF16Offset: i) else { continue }
                if ch == "\n" || ch == "\r" || cellBoundaries.contains(i) {
                    stack.removeAll()
                    continue
                }
                if !isCodeMarker, hidden[i] { continue }
                if ch == open {
                    if open == close, let start = stack.last {
                        let range = NSRange(location: start, length: i - start + 1)
                        if delimiterCandidate(range, contains: current, orCaret: location) {
                            if best == nil || range.length < best!.length {
                                best = range
                            }
                        }
                        _ = stack.popLast()
                    } else {
                        stack.append(i)
                    }
                } else if ch == close, open != close, let start = stack.popLast() {
                    let range = NSRange(location: start, length: i - start + 1)
                    if delimiterCandidate(range, contains: current, orCaret: location) {
                        if best == nil || range.length < best!.length {
                            best = range
                        }
                    }
                }
            }
        }
        return best
    }

    /// Pipe indexes that separate table cells. A pair must not cross one.
    private static func tableCellBoundaries(in text: String) -> Set<Int> {
        var bounds = Set<Int>()
        let ns = text as NSString
        var position = 0
        while position < ns.length {
            let line = LineHelpers.line(in: text, containing: position)
            if !LineHelpers.locationIsInsideFence(in: text, location: line.range.location),
               let parsed = TableEditing.lineRow(line) {
                for span in parsed.spans {
                    bounds.insert(line.range.location + span.start)
                    bounds.insert(line.range.location + span.end)
                }
            }
            let next = NSMaxRange(line.range)
            if next <= position { break }
            position = next
        }
        return bounds
    }

    /// Interiors of same-line backtick spans. The backticks themselves stay visible
    /// so the code span can still be selected.
    private static func inlineCodeInteriors(in ns: NSString) -> [Bool] {
        var hidden = Array(repeating: false, count: ns.length)
        var open: Int?
        for i in 0..<ns.length {
            guard let ch = ns.character(atUTF16Offset: i) else { continue }
            if ch == "\n" || ch == "\r" {
                open = nil
                continue
            }
            guard ch == "`" else { continue }
            if let start = open {
                if i > start + 1 {
                    for j in (start + 1)..<i {
                        hidden[j] = true
                    }
                }
                open = nil
            } else {
                open = i
            }
        }
        return hidden
    }

    private static func delimiterCandidate(
        _ range: NSRange,
        contains current: NSRange,
        orCaret location: Int
    ) -> Bool {
        if current.length == 0 {
            return location >= range.location && location < NSMaxRange(range)
        }
        let union = NSUnionRange(current, range)
        return NSEqualRanges(union, range) && range.length > current.length
    }
}

private extension NSString {
    func rangeOfWord(at location: Int) -> NSRange {
        let loc = min(max(0, location), length)
        guard length > 0 else { return NSRange(location: 0, length: 0) }
        let idx = loc == length ? loc - 1 : loc
        let wordChars = CharacterSet.alphanumerics.union(.init(charactersIn: "_-"))

        // If caret is on/after a word character, expand that word.
        // If caret is on whitespace/punctuation, prefer the word to the left,
        // then the word to the right — never a single punctuation "word".
        if loc > 0, let prev = unicodeScalar(at: loc - 1), wordChars.contains(prev) {
            return rangeOfNode(
                at: loc - 1,
                start: { wordChars.contains($0) },
                continueForward: { wordChars.contains($0) }
            )
        }
        if loc < length, let next = unicodeScalar(at: loc), wordChars.contains(next) {
            return rangeOfNode(
                at: loc,
                start: { wordChars.contains($0) },
                continueForward: { wordChars.contains($0) }
            )
        }
        // Fallback: character under caret when not adjacent to a word (still useful for expand).
        return rangeOfNode(
            at: idx,
            start: { wordChars.contains($0) },
            continueForward: { wordChars.contains($0) }
        )
    }

    func rangeOfNode(
        at index: Int,
        start: (UnicodeScalar) -> Bool,
        continueForward: (UnicodeScalar) -> Bool
    ) -> NSRange {
        var i = index
        while i > 0 {
            let ch = character(at: i - 1)
            guard let scalar = UnicodeScalar(ch), start(scalar) else { break }
            i -= 1
        }
        var j = index
        if j < length {
            let ch = character(at: j)
            if let scalar = UnicodeScalar(ch), !continueForward(scalar), i == j {
                // Not on a word character and didn't walk left — empty probe.
                return NSRange(location: j, length: 0)
            }
        }
        while j < length {
            let ch = character(at: j)
            guard let scalar = UnicodeScalar(ch), continueForward(scalar) else { break }
            j += 1
        }
        return NSRange(location: i, length: max(0, j - i))
    }
}
