import Foundation

/// The HTML tag that is still open before an index.
public enum HTMLTagClosing {
    public static func openTagName(in text: String, before location: Int) -> String? {
        let ns = text as NSString
        let limit = min(max(0, location), ns.length)
        let walked = walk(text, ns: ns, limit: limit)
        if walked.suppressed { return nil }
        return walked.stack.last
    }

    public static func edit(inserting string: String, in context: EditingContext) -> TextEdit? {
        guard string == "/", !context.hasSelection else { return nil }
        let ns = context.text as NSString
        let caret = context.selectedRange.location
        guard caret > 0, ns.character(atUTF16Offset: caret - 1) == "<" else { return nil }
        guard let name = openTagName(in: context.text, before: caret - 1) else { return nil }
        let includesCloser = caret < ns.length && ns.character(atUTF16Offset: caret) == ">"
        let length = includesCloser ? 2 : 1
        let replacement = "</" + name + ">"
        let start = caret - 1
        return TextEdit(
            range: NSRange(location: start, length: length),
            replacement: replacement,
            selectedRange: NSRange(location: start + (replacement as NSString).length, length: 0)
        )
    }

    private static let voidNames: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input",
        "link", "meta", "param", "source", "track", "wbr"
    ]

    private struct Walk {
        var stack: [String] = []
        var suppressed = false
    }

    private enum TagKind {
        case open(String, push: Bool)
        case close(String)
        case skip
    }

    private enum TagParse {
        case tag(TagKind, end: Int)
        case hideRest
        case notATag
        /// Keep walking here. The quoted interior of an unfinished tag stays unscanned.
        /// Also the start of a comment, code span, or fence that is not part of the tag.
        case resume(Int)
    }

    private static func walk(_ text: String, ns: NSString, limit: Int) -> Walk {
        var result = Walk()
        var i = 0
        var inFence = false
        var fenceMarker: Character?
        let end = ns.length

        while i < end {
            if atLineStart(i, ns: ns), let marker = fenceMarkerCharacter(at: i, text: text) {
                let lineEnd = NSMaxRange(LineHelpers.line(in: text, containing: i).range)
                if lineEnd <= i { break }
                let opening = !inFence
                if !inFence {
                    inFence = true
                    fenceMarker = marker
                } else if fenceMarker == marker {
                    inFence = false
                    fenceMarker = nil
                }
                // Opening and closing fence lines are outside the block. A different marker keeps the fence open.
                if caretBelongsToLine(limit: limit, lineStart: i, lineEnd: lineEnd, textEnd: end) {
                    if inFence && !opening {
                        result.suppressed = true
                    }
                    break
                }
                i = lineEnd
                continue
            }

            if inFence {
                let line = LineHelpers.line(in: text, containing: i)
                let lineEnd = NSMaxRange(line.range)
                if lineEnd <= i { break }
                if caretBelongsToLine(
                    limit: limit,
                    lineStart: line.range.location,
                    lineEnd: lineEnd,
                    textEnd: end
                ) {
                    result.suppressed = true
                    break
                }
                i = lineEnd
                continue
            }

            if i >= limit {
                // The caret sits on the first opening backtick. That index belongs to the span.
                if i == limit, closedCodeSpanEnd(at: i, ns: ns) != nil {
                    result.suppressed = true
                }
                // The `<` that starts `<!--` belongs to the comment.
                if i == limit, match("<!--", at: i, ns: ns) {
                    result.suppressed = true
                }
                break
            }

            if match("<!--", at: i, ns: ns) {
                let closer = indexOf("-->", from: i + 4, ns: ns)
                let commentEnd = closer.map { $0 + 3 } ?? end
                let contains = limit >= i && (closer == nil ? limit <= end : limit < commentEnd)
                if contains {
                    result.suppressed = true
                    break
                }
                i = commentEnd
                continue
            }

            if ns.character(atUTF16Offset: i) == "`" {
                let run = runLength("`", at: i, ns: ns)
                if let spanEnd = closedCodeSpanEnd(at: i, ns: ns) {
                    // [i, spanEnd) runs from the first opening backtick through the last closing one.
                    if limit < spanEnd {
                        result.suppressed = true
                        break
                    }
                    i = spanEnd
                    continue
                }
                // An unclosed run stays literal.
                let runEnd = i + run
                if limit < runEnd { break }
                i = runEnd
                continue
            }

            if ns.character(atUTF16Offset: i) == "<" {
                switch parseTag(at: i, ns: ns, limit: limit, text: text) {
                case .tag(let kind, let tagEnd):
                    apply(kind, to: &result)
                    i = tagEnd
                    continue
                case .hideRest:
                    return result
                case .notATag:
                    break
                case .resume(let index):
                    i = index > i ? index : i + 1
                    continue
                }
            }

            i += 1
        }

        return result
    }

    /// True when `limit` lies on the line. A caret at the end of the text belongs to the line that ends there.
    private static func caretBelongsToLine(limit: Int, lineStart: Int, lineEnd: Int, textEnd: Int) -> Bool {
        if limit >= lineStart && limit < lineEnd { return true }
        return limit == textEnd && lineEnd == textEnd && limit >= lineStart
    }

    private static func apply(_ kind: TagKind, to result: inout Walk) {
        switch kind {
        case .open(let name, let push):
            if push { result.stack.append(name) }
        case .close(let name):
            if let index = result.stack.lastIndex(where: {
                $0.compare(name, options: .caseInsensitive) == .orderedSame
            }) {
                result.stack.removeSubrange(index..<result.stack.endIndex)
            }
        case .skip:
            break
        }
    }

    private static func parseTag(at start: Int, ns: NSString, limit: Int, text: String) -> TagParse {
        var j = start + 1
        guard j < limit, let first = ns.character(atUTF16Offset: j) else { return .notATag }

        let closing = first == "/"
        if closing {
            j += 1
            guard j < limit, let nameStart = ns.character(atUTF16Offset: j), isNameStart(nameStart) else {
                return .notATag
            }
            let name = readName(from: &j, first: nameStart, ns: ns, limit: limit)
            while j < limit, let c = ns.character(atUTF16Offset: j), c == " " || c == "\t" || c == "\n" || c == "\r" {
                j += 1
            }
            guard j < limit, ns.character(atUTF16Offset: j) == ">" else { return .notATag }
            return .tag(.close(name), end: j + 1)
        }

        if first == "!" || first == "?" {
            var quote: Character?
            var closedQuoteEnd: Int?
            while j < limit {
                guard let c = ns.character(atUTF16Offset: j) else {
                    // A nil scalar is one UTF-16 unit of a non-BMP character, not the end of the tag.
                    j += 1
                    continue
                }
                if let q = quote {
                    if c == q {
                        quote = nil
                        closedQuoteEnd = j + 1
                    }
                    j += 1
                    continue
                }
                // An unquoted comment, code span, or fence is not part of the declaration.
                if let region = nonTagRegion(at: j, ns: ns, text: text) {
                    return .resume(region)
                }
                if c == "\"" || c == "'" {
                    quote = c
                    j += 1
                    continue
                }
                if c == ">" {
                    return .tag(.skip, end: j + 1)
                }
                j += 1
            }
            // The declaration reached the caret with no unquoted `>`.
            return resultAtCaret(openQuote: quote, closedQuoteEnd: closedQuoteEnd)
        }
        guard isNameStart(first) else { return .notATag }
        let name = readName(from: &j, first: first, ns: ns, limit: limit)
        guard j < limit, let next = ns.character(atUTF16Offset: j) else { return .notATag }

        if next == ">" {
            let push = !voidNames.contains(name.lowercased())
            return .tag(.open(name, push: push), end: j + 1)
        }
        if next == "/" {
            guard j + 1 < limit, ns.character(atUTF16Offset: j + 1) == ">" else { return .notATag }
            return .tag(.open(name, push: false), end: j + 2)
        }
        guard next == " " || next == "\t" || next == "\n" || next == "\r" else { return .notATag }

        var quote: Character?
        var closedQuoteEnd: Int?
        while j < limit {
            guard let c = ns.character(atUTF16Offset: j) else {
                // A nil scalar is one UTF-16 unit of a non-BMP character, not the end of the tag.
                j += 1
                continue
            }
            if let q = quote {
                if c == q {
                    quote = nil
                    closedQuoteEnd = j + 1
                }
                j += 1
                continue
            }
            // An unquoted comment, code span, or fence is not part of the tag.
            if let region = nonTagRegion(at: j, ns: ns, text: text) {
                return .resume(region)
            }
            if c == "\"" || c == "'" {
                quote = c
                j += 1
                continue
            }
            if c == ">" {
                let selfClosing = j > start && ns.character(atUTF16Offset: j - 1) == "/"
                let push = !selfClosing && !voidNames.contains(name.lowercased())
                return .tag(.open(name, push: push), end: j + 1)
            }
            j += 1
        }
        // The attribute list reached the caret with no unquoted `>`.
        return resultAtCaret(openQuote: quote, closedQuoteEnd: closedQuoteEnd)
    }

    /// Call only while no attribute quote is open.
    /// An unquoted `<!--`, backtick run, or fence line is not part of the tag.
    /// The walk resumes here, so a quote or `>` inside that region cannot end the tag
    /// or move the resume point. While a quote is open, those characters stay literal.
    private static func nonTagRegion(at index: Int, ns: NSString, text: String) -> Int? {
        if match("<!--", at: index, ns: ns) { return index }
        if atLineStart(index, ns: ns), fenceMarkerCharacter(at: index, text: text) != nil {
            return index
        }
        if ns.character(atUTF16Offset: index) == "`" { return index }
        return nil
    }

    /// An attribute or `<!` / `<?` loop hit the caret before an unquoted `>`.
    /// An open quote hides the rest. A quote that already closed resumes just after it.
    /// No quote at all is not a tag, so the walk can rescan.
    private static func resultAtCaret(openQuote: Character?, closedQuoteEnd: Int?) -> TagParse {
        if openQuote != nil { return .hideRest }
        if let closedQuoteEnd { return .resume(closedQuoteEnd) }
        return .notATag
    }

    private static func readName(from j: inout Int, first: Character, ns: NSString, limit: Int) -> String {
        var name = String(first)
        j += 1
        while j < limit, let c = ns.character(atUTF16Offset: j), isNameChar(c) {
            name.append(c)
            j += 1
        }
        return name
    }

    private static func isNameStart(_ c: Character) -> Bool {
        c.isASCII && c.isLetter
    }

    private static func isNameChar(_ c: Character) -> Bool {
        c.isASCII && (c.isLetter || c.isNumber || c == "-" || c == ":")
    }

    private static func fenceMarkerCharacter(at index: Int, text: String) -> Character? {
        let line = LineHelpers.line(in: text, containing: index)
        guard line.range.location == index else { return nil }
        guard let fence = LineHelpers.isFenceLine(line.content) else { return nil }
        return fence.marker.first
    }

    private static func atLineStart(_ index: Int, ns: NSString) -> Bool {
        if index == 0 { return true }
        guard let prev = ns.character(atUTF16Offset: index - 1) else { return false }
        if prev == "\n" { return true }
        if prev == "\r" { return ns.character(atUTF16Offset: index) != "\n" }
        return false
    }

    private static func match(_ needle: String, at index: Int, ns: NSString) -> Bool {
        let length = (needle as NSString).length
        guard index >= 0, index + length <= ns.length else { return false }
        return ns.substring(with: NSRange(location: index, length: length)) == needle
    }

    private static func indexOf(_ needle: String, from: Int, ns: NSString) -> Int? {
        indexOf(needle, from: from, to: ns.length, ns: ns)
    }

    private static func indexOf(_ needle: String, from: Int, to end: Int, ns: NSString) -> Int? {
        let length = (needle as NSString).length
        guard from >= 0, length > 0, from + length <= end, end <= ns.length else { return nil }
        let found = ns.range(of: needle, options: [], range: NSRange(location: from, length: end - from))
        guard found.location != NSNotFound else { return nil }
        return found.location
    }

    private static func runLength(_ character: Character, at index: Int, ns: NSString) -> Int {
        var i = index
        while i < ns.length, ns.character(atUTF16Offset: i) == character {
            i += 1
        }
        return i - index
    }

    /// Exclusive end of a closed backtick span starting at `index`, or nil when the run never closes.
    private static func closedCodeSpanEnd(at index: Int, ns: NSString) -> Int? {
        guard index < ns.length, ns.character(atUTF16Offset: index) == "`" else { return nil }
        let run = runLength("`", at: index, ns: ns)
        guard let close = backtickCloser(length: run, from: index + run, ns: ns) else { return nil }
        return close + run
    }

    private static func backtickCloser(length: Int, from: Int, ns: NSString) -> Int? {
        var i = from
        while i < ns.length {
            if ns.character(atUTF16Offset: i) == "`" {
                let run = runLength("`", at: i, ns: ns)
                if run == length { return i }
                i += run
            } else {
                i += 1
            }
        }
        return nil
    }
}
