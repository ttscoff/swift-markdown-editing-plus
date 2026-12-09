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
            } else if loc < lineEnd, end > content.location, NSMaxRange(content) <= end, loc <= NSMaxRange(content) {
                // Overlaps this line only in the line break, or the line is empty.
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
}
