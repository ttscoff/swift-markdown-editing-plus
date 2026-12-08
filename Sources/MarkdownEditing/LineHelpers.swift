import Foundation

public struct LineInfo: Sendable, Equatable {
    public var range: NSRange
    public var content: String
    public var indent: String
    public var hasTrailingNewline: Bool

    public var contentRange: NSRange {
        NSRange(location: range.location, length: (content as NSString).length)
    }
}

public enum LineHelpers {
    public static func lineRange(in text: String, containing location: Int) -> NSRange {
        let ns = text as NSString
        let length = ns.length
        let loc = min(max(0, location), length)
        return ns.lineRange(for: NSRange(location: loc, length: 0))
    }

    public static func line(in text: String, containing location: Int) -> LineInfo {
        let ns = text as NSString
        let range = lineRange(in: text, containing: location)
        var content = ns.substring(with: range)
        var hasTrailingNewline = false
        if content.hasSuffix("\n") {
            hasTrailingNewline = true
            content = String(content.dropLast())
            if content.hasSuffix("\r") {
                content = String(content.dropLast())
            }
        } else if content.hasSuffix("\r") {
            hasTrailingNewline = true
            content = String(content.dropLast())
        }
        let indent = leadingWhitespace(of: content)
        return LineInfo(
            range: range,
            content: content,
            indent: indent,
            hasTrailingNewline: hasTrailingNewline
        )
    }

    public static func leadingWhitespace(of line: String) -> String {
        var end = line.startIndex
        while end < line.endIndex {
            let ch = line[end]
            if ch == " " || ch == "\t" {
                end = line.index(after: end)
            } else {
                break
            }
        }
        return String(line[..<end])
    }

    public static func stripLeadingWhitespace(_ line: String) -> String {
        let indent = leadingWhitespace(of: line)
        return String(line.dropFirst(indent.count))
    }

    // MARK: - Patterns

    public static func isFenceLine(_ line: String) -> (marker: String, language: String)? {
        let body = stripLeadingWhitespace(line)
        guard let regex = try? NSRegularExpression(
            pattern: #"^(`{3,}|~{3,})\s*(\w*)\s*$"#
        ) else { return nil }
        let range = NSRange(location: 0, length: (body as NSString).length)
        guard let match = regex.firstMatch(in: body, range: range),
              match.numberOfRanges >= 3,
              let markerRange = Range(match.range(at: 1), in: body) else {
            return nil
        }
        let marker = String(body[markerRange])
        let language: String
        if let langRange = Range(match.range(at: 2), in: body) {
            language = String(body[langRange])
        } else {
            language = ""
        }
        return (marker, language)
    }

    public enum ListKind: Sendable, Equatable {
        case unordered(bullet: String)
        case ordered(number: Int, delimiter: String)
        case task(checked: Bool, bullet: String)
    }

    public struct ListMatch: Sendable, Equatable {
        public var kind: ListKind
        public var marker: String
        public var content: String
        public var markerLength: Int
    }

    public static func listMatch(in line: String) -> ListMatch? {
        let indent = leadingWhitespace(of: line)
        let body = String(line.dropFirst(indent.count))
        let ns = body as NSString

        // Task: - [ ] / - [x]
        if let regex = try? NSRegularExpression(
            pattern: #"^([-*+])\s+\[([ xX])\]\s?(.*)$"#
        ),
           let match = regex.firstMatch(in: body, range: NSRange(location: 0, length: ns.length)),
           let bulletR = Range(match.range(at: 1), in: body),
           let checkR = Range(match.range(at: 2), in: body),
           let contentR = Range(match.range(at: 3), in: body) {
            let bullet = String(body[bulletR])
            let checked = body[checkR].lowercased() == "x"
            let content = String(body[contentR])
            let marker = String(body[..<contentR.lowerBound])
            return ListMatch(
                kind: .task(checked: checked, bullet: bullet),
                marker: marker,
                content: content,
                markerLength: (marker as NSString).length
            )
        }

        // Unordered: requires space after marker
        if let regex = try? NSRegularExpression(pattern: #"^([-*+])\s(.*)$"#),
           let match = regex.firstMatch(in: body, range: NSRange(location: 0, length: ns.length)),
           let bulletR = Range(match.range(at: 1), in: body),
           let contentR = Range(match.range(at: 2), in: body) {
            let bullet = String(body[bulletR])
            let content = String(body[contentR])
            let marker = String(body[..<contentR.lowerBound])
            return ListMatch(
                kind: .unordered(bullet: bullet),
                marker: marker,
                content: content,
                markerLength: (marker as NSString).length
            )
        }

        // Ordered: 1. or 1)
        if let regex = try? NSRegularExpression(pattern: #"^(\d+)([.)])\s?(.*)$"#),
           let match = regex.firstMatch(in: body, range: NSRange(location: 0, length: ns.length)),
           let numR = Range(match.range(at: 1), in: body),
           let delimR = Range(match.range(at: 2), in: body),
           let contentR = Range(match.range(at: 3), in: body) {
            let number = Int(body[numR]) ?? 1
            let delim = String(body[delimR])
            let content = String(body[contentR])
            // Require space after delimiter when content present, or allow empty "1."
            let afterDelim = body.index(delimR.upperBound, offsetBy: 0)
            if contentR.lowerBound > afterDelim {
                let between = body[afterDelim..<contentR.lowerBound]
                if !between.isEmpty && !between.allSatisfy({ $0 == " " }) {
                    return nil
                }
            }
            let marker = String(body[..<contentR.lowerBound])
            // Reject "1.thing" (no space, non-empty content starting immediately)
            if match.range(at: 3).length > 0 {
                let markerEnd = match.range(at: 2).location + match.range(at: 2).length
                if markerEnd < ns.length {
                    let next = ns.character(at: markerEnd)
                    if next != 32 && next != 9 { // must have whitespace
                        return nil
                    }
                }
            }
            return ListMatch(
                kind: .ordered(number: number, delimiter: delim),
                marker: marker,
                content: content,
                markerLength: (marker as NSString).length
            )
        }

        return nil
    }

    public static func blockquotePrefix(of line: String) -> (prefix: String, content: String)? {
        let indent = leadingWhitespace(of: line)
        let body = String(line.dropFirst(indent.count))
        guard body.contains(">") else { return nil }
        var idx = body.startIndex
        var prefixChars: [Character] = []
        var sawQuote = false
        while idx < body.endIndex {
            let ch = body[idx]
            if ch == ">" {
                sawQuote = true
                prefixChars.append(ch)
                idx = body.index(after: idx)
                if idx < body.endIndex, body[idx] == " " {
                    prefixChars.append(" ")
                    idx = body.index(after: idx)
                }
            } else if ch == " " || ch == "\t" {
                // allow spaces between > markers
                prefixChars.append(ch)
                idx = body.index(after: idx)
            } else {
                break
            }
        }
        guard sawQuote else { return nil }
        let prefix = indent + String(prefixChars)
        let content = String(body[idx...])
        return (prefix, content)
    }

    public static func isBlankOrWhitespace(_ line: String) -> Bool {
        line.allSatisfy { $0 == " " || $0 == "\t" || $0 == "\r" }
    }

    public static func indentColumn(of indent: String, tabWidth: Int) -> Int {
        var col = 0
        for ch in indent {
            if ch == "\t" {
                col += tabWidth
            } else {
                col += 1
            }
        }
        return col
    }

    public static func detectIndentUnit(in text: String, around location: Int, tabWidth: Int) -> String {
        let ns = text as NSString
        let length = ns.length
        let start = max(0, location - 500)
        let end = min(length, start + 1000)
        let slice = ns.substring(with: NSRange(location: start, length: end - start))
        var tabs = 0
        var spaces2 = 0
        var spaces4 = 0
        slice.enumerateLines { line, _ in
            let indent = leadingWhitespace(of: line)
            guard !indent.isEmpty, listMatch(in: line) != nil else { return }
            if indent.contains("\t") {
                tabs += 1
            } else if indent.count == 2 || indent.count % 2 == 0 && indent.count % 4 != 0 {
                spaces2 += 1
            } else if indent.count >= 4 {
                spaces4 += 1
            } else if indent.count == 2 {
                spaces2 += 1
            }
        }
        if tabs >= spaces2 && tabs >= spaces4 && tabs > 0 {
            return "\t"
        }
        if spaces4 >= spaces2 && spaces4 > 0 {
            return String(repeating: " ", count: 4)
        }
        if spaces2 > 0 {
            return String(repeating: " ", count: 2)
        }
        return "\t"
    }

    public static func nextOrderedNumber(
        in text: String,
        indent: String,
        before location: Int,
        tabWidth: Int
    ) -> Int {
        let targetCol = indentColumn(of: indent, tabWidth: tabWidth)
        let ns = text as NSString
        var search = min(location, ns.length)
        var expected = 1
        while search > 0 {
            let line = line(in: text, containing: search - 1)
            if line.range.location >= location {
                search = line.range.location
                continue
            }
            if isBlankOrWhitespace(line.content) {
                search = line.range.location
                if search == 0 { break }
                continue
            }
            let col = indentColumn(of: line.indent, tabWidth: tabWidth)
            if col < targetCol {
                break
            }
            if col == targetCol, let match = listMatch(in: line.content) {
                if case .ordered(let number, _) = match.kind {
                    expected = number + 1
                    break
                }
                if case .unordered = match.kind {
                    break
                }
                if case .task = match.kind {
                    break
                }
            }
            search = line.range.location
            if search == 0 { break }
        }
        return max(1, expected)
    }

    /// True when `location` falls on a content line between a matching fence pair.
    /// Opening/closing fence lines themselves are not "inside".
    public static func locationIsInsideFence(in text: String, location: Int) -> Bool {
        let ns = text as NSString
        guard ns.length > 0 else { return false }
        let loc = min(max(0, location), ns.length)
        var inFence = false
        var fenceMarker: String?
        var pos = 0
        while pos < ns.length {
            let info = line(in: text, containing: pos)
            let lineStart = info.range.location
            let lineEnd = NSMaxRange(info.range)
            // Caret at EOF counts as belonging to the last line.
            let containsLocation =
                (loc >= lineStart && loc < lineEnd)
                || (loc == ns.length && lineEnd == ns.length)

            if let fence = isFenceLine(info.content) {
                if !inFence {
                    // Opening fence.
                    inFence = true
                    fenceMarker = String(fence.marker.prefix(1))
                    if containsLocation { return false }
                } else if let marker = fenceMarker, fence.marker.hasPrefix(marker) {
                    // Closing fence.
                    if containsLocation { return false }
                    inFence = false
                    fenceMarker = nil
                } else if containsLocation {
                    // Fence-looking line with a different marker while open — still inside.
                    return true
                }
            } else if containsLocation {
                return inFence
            }

            // Once we've passed the line that contains `loc`, the answer is known.
            if lineEnd > loc || containsLocation {
                return false
            }

            let next = lineEnd
            if next <= pos { break }
            pos = next
        }
        return false
    }

    public static func enumerateLines(in text: String, body: (LineInfo) -> Void) {
        let ns = text as NSString
        var pos = 0
        while pos < ns.length {
            let info = line(in: text, containing: pos)
            body(info)
            let next = NSMaxRange(info.range)
            if next <= pos { break }
            pos = next
        }
        if ns.length == 0 {
            body(LineInfo(range: NSRange(location: 0, length: 0), content: "", indent: "", hasTrailingNewline: false))
        }
    }
}
