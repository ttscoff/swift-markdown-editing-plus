import Foundation

public enum SemanticSelection {
    public enum Level: Int, CaseIterable, Sendable {
        case caret = 0
        case word
        case delimiter
        case sentence
        case paragraph
        case block
        case structure
        case document
    }

    public static func expand(in context: EditingContext, from level: Level) -> (range: NSRange, level: Level)? {
        let nextCases = Level.allCases.filter { $0.rawValue > level.rawValue }
        let loc = context.selectedRange.length == 0
            ? context.selectedRange.location
            : context.selectedRange.location
        for next in nextCases {
            if let range = range(for: next, at: loc, current: context.selectedRange, in: context.text),
               range.length > context.selectedRange.length
                || (range.location != context.selectedRange.location && range.length >= context.selectedRange.length) {
                if range != context.selectedRange {
                    return (range, next)
                }
            }
        }
        let doc = NSRange(location: 0, length: context.utf16Length)
        if context.selectedRange != doc {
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
            return innermostDelimiter(at: loc, in: text) ?? ns.rangeOfWord(at: loc)
        case .sentence:
            return sentenceRange(at: loc, in: text)
        case .paragraph:
            return ns.paragraphRange(for: NSRange(location: loc, length: 0))
        case .block:
            return contiguousBlock(at: loc, in: text)
        case .structure:
            return structuralBlock(at: loc, in: text)
        case .document:
            return NSRange(location: 0, length: ns.length)
        }
    }

    private static func sentenceRange(at location: Int, in text: String) -> NSRange {
        let ns = text as NSString
        let para = ns.paragraphRange(for: NSRange(location: location, length: 0))
        var start = para.location
        var end = NSMaxRange(para)
        let punctuation = CharacterSet(charactersIn: ".!?")
        var i = location
        while i > para.location {
            let ch = ns.character(at: i - 1)
            if let scalar = UnicodeScalar(ch), punctuation.contains(scalar) {
                start = i
                break
            }
            i -= 1
        }
        i = location
        while i < NSMaxRange(para) {
            let ch = ns.character(at: i)
            if let scalar = UnicodeScalar(ch), punctuation.contains(scalar) {
                end = i + 1
                break
            }
            i += 1
        }
        return NSRange(location: start, length: end - start)
    }

    private static func contiguousBlock(at location: Int, in text: String) -> NSRange {
        let ns = text as NSString
        var startLine = LineHelpers.line(in: text, containing: location)
        var endLine = startLine
        // expand up
        while startLine.range.location > 0 {
            let prev = LineHelpers.line(in: text, containing: startLine.range.location - 1)
            if LineHelpers.isBlankOrWhitespace(prev.content) { break }
            startLine = prev
        }
        // expand down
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

    private static func structuralBlock(at location: Int, in text: String) -> NSRange {
        let line = LineHelpers.line(in: text, containing: location)
        if LineHelpers.listMatch(in: line.content) != nil
            || LineHelpers.blockquotePrefix(of: line.content) != nil
            || LineHelpers.isFenceLine(line.content) != nil
            || LineHelpers.locationIsInsideFence(in: text, location: location) {
            return contiguousBlock(at: location, in: text)
        }
        return contiguousBlock(at: location, in: text)
    }

    private static func innermostDelimiter(at location: Int, in text: String) -> NSRange? {
        let pairs: [(Character, Character)] = [
            ("`", "`"), ("*", "*"), ("_", "_"),
            ("\"", "\""), ("'", "'"),
            ("(", ")"), ("[", "]"), ("{", "}"), ("<", ">")
        ]
        let ns = text as NSString
        var best: NSRange?
        for (open, close) in pairs {
            var stack: [Int] = []
            for i in 0..<ns.length {
                let ch = Character(UnicodeScalar(ns.character(at: i))!)
                if ch == open {
                    if open == close, let start = stack.last, location > start && location <= i {
                        let range = NSRange(location: start, length: i - start + 1)
                        if best == nil || range.length < best!.length {
                            best = range
                        }
                        _ = stack.popLast()
                    } else if open != close {
                        stack.append(i)
                    } else {
                        stack.append(i)
                    }
                } else if ch == close, open != close, let start = stack.popLast() {
                    if location > start && location <= i {
                        let range = NSRange(location: start, length: i - start + 1)
                        if best == nil || range.length < best!.length {
                            best = range
                        }
                    }
                }
            }
        }
        return best
    }
}

private extension NSString {
    func rangeOfWord(at location: Int) -> NSRange {
        let loc = min(max(0, location), length)
        guard length > 0 else { return NSRange(location: 0, length: 0)}
        let idx = loc == length ? loc - 1 : loc
        return self.rangeOfNode(
            at: idx,
            start: { CharacterSet.alphanumerics.union(.init(charactersIn: "_-")).contains($0) },
            continueForward: { CharacterSet.alphanumerics.union(.init(charactersIn: "_-")).contains($0) }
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
                return NSRange(location: j, length: 1)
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
