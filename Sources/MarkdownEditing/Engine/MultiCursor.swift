import Foundation

public struct MultiCursor: Equatable, Sendable {
    public var range: NSRange
    public var preferredX: CGFloat?

    public init(range: NSRange, preferredX: CGFloat? = nil) {
        self.range = range
        self.preferredX = preferredX
    }
}

public enum MultiCursorEngine {
    public static func normalized(
        _ cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String
    ) -> (cursors: [MultiCursor], primaryIndex: Int) {
        let ns = text as NSString
        let length = ns.length
        struct Tagged {
            var cursor: MultiCursor
            var sources: Set<Int>
        }
        var tagged: [Tagged] = []
        for (index, cursor) in cursors.enumerated() {
            var range = cursor.range
            if range.location < 0 { range.location = 0 }
            if range.location > length { range.location = length }
            if NSMaxRange(range) > length { range.length = length - range.location }
            let pieces = withoutLineBreak(range, in: text)
            for piece in pieces {
                tagged.append(Tagged(
                    cursor: MultiCursor(range: piece, preferredX: cursor.preferredX),
                    sources: [index]
                ))
            }
        }
        tagged.sort { $0.cursor.range.location < $1.cursor.range.location }
        var merged: [Tagged] = []
        for item in tagged {
            guard let last = merged.last else {
                merged.append(item)
                continue
            }
            let lastEnd = NSMaxRange(last.cursor.range)
            if item.cursor.range.location <= lastEnd {
                let end = max(lastEnd, NSMaxRange(item.cursor.range))
                var combined = last
                combined.cursor.range = NSRange(location: last.cursor.range.location, length: end - last.cursor.range.location)
                combined.sources.formUnion(item.sources)
                let primaryInIncoming = item.sources.contains(primaryIndex)
                let primaryInLast = last.sources.contains(primaryIndex)
                if primaryInIncoming {
                    combined.cursor.preferredX = item.cursor.preferredX ?? last.cursor.preferredX
                } else if !primaryInLast {
                    combined.cursor.preferredX = last.cursor.preferredX ?? item.cursor.preferredX
                }
                merged[merged.count - 1] = combined
            } else {
                merged.append(item)
            }
        }
        let cursors = merged.map(\.cursor)
        let primary = merged.firstIndex { $0.sources.contains(primaryIndex) } ?? 0
        if cursors.isEmpty {
            return ([MultiCursor(range: NSRange(location: min(max(0, primaryIndex), length), length: 0))], 0)
        }
        return (cursors, min(primary, cursors.count - 1))
    }

    public static func withoutLineBreak(_ range: NSRange, in text: String) -> [NSRange] {
        let ns = text as NSString
        let length = ns.length
        var loc = min(max(0, range.location), length)
        let end = min(max(loc, NSMaxRange(range)), length)
        if range.length == 0 {
            return [NSRange(location: loc, length: 0)]
        }
        var pieces: [NSRange] = []
        while loc < end {
            let line = ns.lineRange(for: NSRange(location: loc, length: 0))
            let content = contentRange(of: line, in: ns)
            let pieceEnd = min(end, NSMaxRange(content))
            let pieceStart = max(loc, content.location)
            if pieceStart < pieceEnd {
                pieces.append(NSRange(location: pieceStart, length: pieceEnd - pieceStart))
            } else if content.length == 0, loc <= content.location, end > content.location {
                pieces.append(NSRange(location: content.location, length: 0))
            }
            let next = NSMaxRange(line)
            if next <= loc { break }
            loc = next
        }
        return pieces.isEmpty ? [NSRange(location: min(range.location, length), length: 0)] : pieces
    }

    /// One caret per logical line overlapped by `selection`.
    /// A zero-length selection returns that caret.
    /// A line the selection only ends on (end == line start) is omitted.
    public static func splitIntoLines(_ selection: NSRange, in text: String) -> [NSRange] {
        let ns = text as NSString
        let length = ns.length
        let loc = min(max(0, selection.location), length)
        let end = min(max(loc, NSMaxRange(selection)), length)
        if selection.length == 0 || loc == end {
            return [NSRange(location: loc, length: 0)]
        }
        var carets: [NSRange] = []
        var cursor = loc
        while cursor < end {
            let line = ns.lineRange(for: NSRange(location: cursor, length: 0))
            let lineEnd = NSMaxRange(line)
            let content = contentRange(of: line, in: ns)
            let overlapStart = max(loc, content.location)
            let overlapEnd = min(end, NSMaxRange(content))
            if overlapStart < overlapEnd {
                carets.append(NSRange(location: overlapEnd, length: 0))
            } else if loc < lineEnd, end > NSMaxRange(content) {
                // Overlaps the line break (content end through line end), including the LF of a CRLF pair.
                carets.append(NSRange(location: NSMaxRange(content), length: 0))
            }
            if lineEnd <= cursor { break }
            cursor = lineEnd
        }
        return carets.isEmpty ? [NSRange(location: loc, length: 0)] : carets
    }

    static func contentRange(of line: NSRange, in ns: NSString) -> NSRange {
        var end = NSMaxRange(line)
        while end > line.location {
            let ch = ns.character(at: end - 1)
            if ch == 0x0A || ch == 0x0D {
                end -= 1
            } else {
                break
            }
        }
        return NSRange(location: line.location, length: end - line.location)
    }

    public static func inserting(
        _ string: String,
        cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String
    ) -> MultiCursorChange {
        let delta = (string as NSString).length
        return replacing(cursors, primaryIndex: primaryIndex, in: text) { cursor in
            (cursor.range, string, cursor.range.location + delta)
        }
    }

    public static func deletingBackward(
        cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String
    ) -> MultiCursorChange {
        let ns = text as NSString
        return replacing(cursors, primaryIndex: primaryIndex, in: text) { cursor in
            if cursor.range.length > 0 {
                return (cursor.range, "", cursor.range.location)
            }
            let loc = cursor.range.location
            guard loc > 0 else { return nil }
            let cluster = ns.rangeOfComposedCharacterSequence(at: loc - 1)
            return (cluster, "", cluster.location)
        }
    }

    public static func deletingForward(
        cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String
    ) -> MultiCursorChange {
        let ns = text as NSString
        return replacing(cursors, primaryIndex: primaryIndex, in: text) { cursor in
            if cursor.range.length > 0 {
                return (cursor.range, "", cursor.range.location)
            }
            let loc = cursor.range.location
            guard loc < ns.length else { return nil }
            let cluster = ns.rangeOfComposedCharacterSequence(at: loc)
            return (cluster, "", loc)
        }
    }

    public static func deletingWordBackward(
        cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String
    ) -> MultiCursorChange {
        return replacing(cursors, primaryIndex: primaryIndex, in: text) { cursor in
            if cursor.range.length > 0 {
                return (cursor.range, "", cursor.range.location)
            }
            let loc = cursor.range.location
            guard let start = wordDeleteStart(before: loc, in: text), start < loc else { return nil }
            return (NSRange(location: start, length: loc - start), "", start)
        }
    }

    public static func deletingWordForward(
        cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String
    ) -> MultiCursorChange {
        return replacing(cursors, primaryIndex: primaryIndex, in: text) { cursor in
            if cursor.range.length > 0 {
                return (cursor.range, "", cursor.range.location)
            }
            let loc = cursor.range.location
            guard let end = wordDeleteEnd(after: loc, in: text), end > loc else { return nil }
            return (NSRange(location: loc, length: end - loc), "", loc)
        }
    }

    private static func replacing(
        _ cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String,
        edit: (MultiCursor) -> (NSRange, String, Int)?
    ) -> MultiCursorChange {
        let order = cursors.enumerated().sorted { $0.element.range.location < $1.element.range.location }
        var replacements: [MultiCursorChange.Replacement] = []
        var next: [MultiCursor] = Array(repeating: MultiCursor(range: .init()), count: cursors.count)
        var runningDelta = 0
        for (index, cursor) in order {
            if let (range, string, caret) = edit(cursor), range.length > 0 || !string.isEmpty {
                replacements.append(.init(range: range, text: string))
                next[index] = MultiCursor(range: NSRange(location: caret + runningDelta, length: 0))
                runningDelta += (string as NSString).length - range.length
            } else {
                next[index] = MultiCursor(range: NSRange(location: cursor.range.location + runningDelta, length: 0))
            }
        }
        replacements.sort { $0.range.location > $1.range.location }
        let normalized = normalized(next, primaryIndex: primaryIndex, in: textAfter(replacements, appliedTo: text))
        return MultiCursorChange(
            replacements: replacements,
            cursors: normalized.cursors,
            primaryIndex: normalized.primaryIndex
        )
    }

    private static func textAfter(
        _ replacements: [MultiCursorChange.Replacement],
        appliedTo text: String
    ) -> String {
        let ns = NSMutableString(string: text)
        for replacement in replacements.sorted(by: { $0.range.location > $1.range.location }) {
            guard replacement.range.location >= 0, NSMaxRange(replacement.range) <= ns.length else { continue }
            ns.replaceCharacters(in: replacement.range, with: replacement.text)
        }
        return ns as String
    }

    static func wordRanges(in text: String) -> [NSRange] {
        var ranges: [NSRange] = []
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: [.byWords]) { _, range, _, _ in
            let start = text.utf16.distance(from: text.utf16.startIndex, to: range.lowerBound)
            let end = text.utf16.distance(from: text.utf16.startIndex, to: range.upperBound)
            ranges.append(NSRange(location: start, length: max(0, end - start)))
        }
        return ranges
    }

    static func wordDeleteStart(before location: Int, in text: String) -> Int? {
        let words = wordRanges(in: text)
        if let inside = words.last(where: { $0.location < location && NSMaxRange($0) >= location && location > $0.location }) {
            return inside.location
        }
        return words.last(where: { NSMaxRange($0) <= location })?.location
    }

    static func wordDeleteEnd(after location: Int, in text: String) -> Int? {
        let words = wordRanges(in: text)
        if let inside = words.first(where: { $0.location <= location && NSMaxRange($0) > location }) {
            return NSMaxRange(inside)
        }
        return words.first(where: { $0.location >= location }).map(NSMaxRange)
    }
}

public struct MultiCursorChange: Equatable, Sendable {
    public var replacements: [Replacement]
    public var cursors: [MultiCursor]
    public var primaryIndex: Int

    public struct Replacement: Equatable, Sendable {
        public var range: NSRange
        public var text: String
        public init(range: NSRange, text: String) {
            self.range = range
            self.text = text
        }
    }
}
