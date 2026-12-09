import Foundation

public struct MultiCursor: Equatable, Sendable {
    public var range: NSRange
    public var preferredX: CGFloat?
    /// The end that stays put while Shift extends the range. A caret's anchor is its location.
    public var anchor: Int

    public init(range: NSRange, preferredX: CGFloat? = nil, anchor: Int? = nil) {
        self.range = range
        self.preferredX = preferredX
        self.anchor = anchor ?? range.location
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
                let pieceAnchor = min(max(cursor.anchor, piece.location), NSMaxRange(piece))
                tagged.append(Tagged(
                    cursor: MultiCursor(range: piece, preferredX: cursor.preferredX, anchor: pieceAnchor),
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
                let unionStart = combined.cursor.range.location
                let unionEnd = NSMaxRange(combined.cursor.range)
                let candidates = primaryInIncoming
                    ? [item.cursor.anchor, last.cursor.anchor]
                    : [last.cursor.anchor, item.cursor.anchor]
                combined.cursor.anchor = candidates.first { $0 == unionStart || $0 == unionEnd } ?? unionStart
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
        struct Edit {
            var source: Int
            var range: NSRange
            var text: String
            var caret: Int
        }
        enum Step {
            case edit(Int)
            case keep(source: Int, location: Int)
        }

        var edits: [Edit] = []
        var steps: [Step] = []
        for (index, cursor) in order {
            if let (range, string, caret) = edit(cursor), range.length > 0 || !string.isEmpty {
                steps.append(.edit(edits.count))
                edits.append(Edit(source: index, range: range, text: string, caret: caret))
            } else {
                steps.append(.keep(source: index, location: cursor.range.location))
            }
        }

        let grouped = coalescedReplacementGroups(ranges: edits.map(\.range), empty: edits.map { $0.text.isEmpty })
        var replacements: [MultiCursorChange.Replacement] = []
        var next: [MultiCursor] = Array(repeating: MultiCursor(range: .init()), count: cursors.count)
        var runningDelta = 0
        for step in steps {
            switch step {
            case let .keep(source, location):
                next[source] = MultiCursor(range: NSRange(location: location + runningDelta, length: 0))
            case let .edit(index):
                let group = grouped[index]
                guard index == group.leader else { continue }
                let written = edits[index]
                let caretBase = written.text.isEmpty ? group.range.location : written.caret
                let caret = caretBase + runningDelta
                for member in group.members {
                    next[edits[member].source] = MultiCursor(range: NSRange(location: caret, length: 0))
                }
                replacements.append(.init(range: group.range, text: written.text))
                runningDelta += (written.text as NSString).length - group.range.length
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

    /// Overlapping or nested empty deletions become one range. Non-empty edits stay separate.
    private static func coalescedReplacementGroups(
        ranges: [NSRange],
        empty: [Bool]
    ) -> [(leader: Int, range: NSRange, members: [Int])] {
        struct Cluster {
            var leader: Int
            var range: NSRange
            var members: [Int]
        }

        let count = ranges.count
        var grouped = (0..<count).map { index in
            (leader: index, range: ranges[index], members: [index])
        }
        let emptyIndices = (0..<count).filter { empty[$0] }.sorted { left, right in
            let lhs = ranges[left]
            let rhs = ranges[right]
            if lhs.location != rhs.location { return lhs.location < rhs.location }
            return left < right
        }

        var clusters: [Cluster] = []
        for index in emptyIndices {
            if let last = clusters.indices.last, rangesOverlap(clusters[last].range, ranges[index]) {
                clusters[last].range = unionRange(clusters[last].range, ranges[index])
                clusters[last].members.append(index)
                if index < clusters[last].leader {
                    clusters[last].leader = index
                }
            } else {
                clusters.append(Cluster(leader: index, range: ranges[index], members: [index]))
            }
        }
        for cluster in clusters {
            let group = (leader: cluster.leader, range: cluster.range, members: cluster.members)
            for member in cluster.members {
                grouped[member] = group
            }
        }
        return grouped
    }

    private static func rangesOverlap(_ lhs: NSRange, _ rhs: NSRange) -> Bool {
        max(lhs.location, rhs.location) < min(NSMaxRange(lhs), NSMaxRange(rhs))
    }

    private static func unionRange(_ lhs: NSRange, _ rhs: NSRange) -> NSRange {
        let location = min(lhs.location, rhs.location)
        let end = max(NSMaxRange(lhs), NSMaxRange(rhs))
        return NSRange(location: location, length: end - location)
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

    public static func moveLeft(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int) {
        step(cursors, primaryIndex: primaryIndex, in: text, edge: .start) { loc, ns in
            guard loc > 0 else { return loc }
            return ns.rangeOfComposedCharacterSequence(at: loc - 1).location
        }
    }

    public static func moveRight(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int) {
        step(cursors, primaryIndex: primaryIndex, in: text, edge: .end) { loc, ns in
            guard loc < ns.length else { return loc }
            return NSMaxRange(ns.rangeOfComposedCharacterSequence(at: loc))
        }
    }

    public static func moveWordLeft(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int) {
        step(cursors, primaryIndex: primaryIndex, in: text, edge: .start) { loc, _ in
            wordDeleteStart(before: loc, in: text) ?? loc
        }
    }

    public static func moveWordRight(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int) {
        step(cursors, primaryIndex: primaryIndex, in: text, edge: .end) { loc, _ in
            wordDeleteEnd(after: loc, in: text) ?? loc
        }
    }

    public static func moveToLineStart(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int) {
        let ns = text as NSString
        let destinations = cursors.map { cursor -> Int in
            let line = ns.lineRange(for: NSRange(location: min(cursor.range.location, ns.length), length: 0))
            return contentRange(of: line, in: ns).location
        }
        return placingCarets(cursors, primaryIndex: primaryIndex, at: destinations, in: text, keepPreferredX: false)
    }

    public static func moveToLineEnd(cursors: [MultiCursor], primaryIndex: Int, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int) {
        let ns = text as NSString
        // An empty string has no character to probe. Return a caret at 0 before lineRange/contentRange call character(at:).
        guard ns.length > 0 else {
            return placingCarets(
                cursors,
                primaryIndex: primaryIndex,
                at: Array(repeating: 0, count: cursors.count),
                in: text,
                keepPreferredX: false
            )
        }
        let destinations = cursors.map { cursor -> Int in
            let probe = min(NSMaxRange(cursor.range), ns.length)
            let line = ns.lineRange(for: NSRange(location: min(probe, ns.length - 1), length: 0))
            return NSMaxRange(contentRange(of: line, in: ns))
        }
        return placingCarets(cursors, primaryIndex: primaryIndex, at: destinations, in: text, keepPreferredX: false)
    }

    public static func moveToDocumentEdge(
        cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String,
        start: Bool
    ) -> (cursors: [MultiCursor], primaryIndex: Int) {
        let dest = start ? 0 : (text as NSString).length
        return placingCarets(
            cursors,
            primaryIndex: primaryIndex,
            at: Array(repeating: dest, count: cursors.count),
            in: text,
            keepPreferredX: false
        )
    }

    public static func extendLeft(
        cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String
    ) -> (cursors: [MultiCursor], primaryIndex: Int) {
        extend(cursors, primaryIndex: primaryIndex, in: text) { loc, ns in
            guard loc > 0 else { return loc }
            return ns.rangeOfComposedCharacterSequence(at: loc - 1).location
        }
    }

    public static func extendRight(
        cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String
    ) -> (cursors: [MultiCursor], primaryIndex: Int) {
        extend(cursors, primaryIndex: primaryIndex, in: text) { loc, ns in
            guard loc < ns.length else { return loc }
            return NSMaxRange(ns.rangeOfComposedCharacterSequence(at: loc))
        }
    }

    public static func extendWordLeft(
        cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String
    ) -> (cursors: [MultiCursor], primaryIndex: Int) {
        extend(cursors, primaryIndex: primaryIndex, in: text) { loc, _ in
            wordDeleteStart(before: loc, in: text) ?? loc
        }
    }

    public static func extendWordRight(
        cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String
    ) -> (cursors: [MultiCursor], primaryIndex: Int) {
        extend(cursors, primaryIndex: primaryIndex, in: text) { loc, _ in
            wordDeleteEnd(after: loc, in: text) ?? loc
        }
    }

    public static func extendToLineStart(
        cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String
    ) -> (cursors: [MultiCursor], primaryIndex: Int) {
        extend(cursors, primaryIndex: primaryIndex, in: text) { loc, ns in
            lineLimits(containing: loc, in: ns).0
        }
    }

    public static func extendToLineEnd(
        cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String
    ) -> (cursors: [MultiCursor], primaryIndex: Int) {
        extend(cursors, primaryIndex: primaryIndex, in: text) { loc, ns in
            lineLimits(containing: loc, in: ns).1
        }
    }

    public static func placingCarets(
        _ cursors: [MultiCursor],
        primaryIndex: Int,
        at destinations: [Int],
        in text: String,
        keepPreferredX: Bool
    ) -> (cursors: [MultiCursor], primaryIndex: Int) {
        let length = (text as NSString).length
        let next = zip(cursors, destinations).map { cursor, dest in
            let loc = min(max(0, dest), length)
            return MultiCursor(range: NSRange(location: loc, length: 0), preferredX: keepPreferredX ? cursor.preferredX : nil)
        }
        return normalized(next, primaryIndex: primaryIndex, in: text)
    }

    private enum CollapseEdge { case start, end }

    private static func extend(
        _ cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String,
        advance: (Int, NSString) -> Int
    ) -> (cursors: [MultiCursor], primaryIndex: Int) {
        let ns = text as NSString
        let next = cursors.map { cursor -> MultiCursor in
            let anchor = min(max(0, cursor.anchor), ns.length)
            let active = activeEnd(of: cursor, length: ns.length)
            let dest = clamp(advance(active, ns), toLineOf: anchor, in: ns)
            let start = min(anchor, dest)
            let end = max(anchor, dest)
            return MultiCursor(range: NSRange(location: start, length: end - start), anchor: anchor)
        }
        return normalized(next, primaryIndex: primaryIndex, in: text)
    }

    private static func activeEnd(of cursor: MultiCursor, length: Int) -> Int {
        let range = cursor.range
        if range.length == 0 { return min(max(0, range.location), length) }
        if cursor.anchor >= NSMaxRange(range) { return range.location }
        return NSMaxRange(range)
    }

    /// A selection stays on the anchor's line. The caret may sit on the line break, and the range does not include it.
    private static func clamp(_ destination: Int, toLineOf anchor: Int, in ns: NSString) -> Int {
        let limits = lineLimits(containing: anchor, in: ns)
        return min(max(destination, limits.0), limits.1)
    }

    private static func lineLimits(containing index: Int, in ns: NSString) -> (Int, Int) {
        let length = ns.length
        if length == 0 { return (0, 0) }
        if index >= length {
            let previous = ns.character(at: length - 1)
            if previous == 0x0A || previous == 0x0D { return (length, length) }
            let content = contentRange(of: ns.lineRange(for: NSRange(location: length - 1, length: 0)), in: ns)
            return (content.location, NSMaxRange(content))
        }
        let content = contentRange(of: ns.lineRange(for: NSRange(location: max(0, index), length: 0)), in: ns)
        return (content.location, NSMaxRange(content))
    }

    private static func step(
        _ cursors: [MultiCursor],
        primaryIndex: Int,
        in text: String,
        edge: CollapseEdge,
        advance: (Int, NSString) -> Int
    ) -> (cursors: [MultiCursor], primaryIndex: Int) {
        let ns = text as NSString
        let next = cursors.map { cursor -> MultiCursor in
            if cursor.range.length > 0 {
                let loc = edge == .start ? cursor.range.location : NSMaxRange(cursor.range)
                return MultiCursor(range: NSRange(location: loc, length: 0))
            }
            let loc = advance(cursor.range.location, ns)
            return MultiCursor(range: NSRange(location: loc, length: 0))
        }
        return normalized(next, primaryIndex: primaryIndex, in: text)
    }
}

public struct MultiCursorFragment: Equatable, Sendable {
    public var usedRect: CGRect
    public var contentRange: NSRange
    public init(usedRect: CGRect, contentRange: NSRange) {
        self.usedRect = usedRect
        self.contentRange = contentRange
    }
}

extension MultiCursorEngine {
    /// `insertionIndex` returns the UTF-16 insertion index for an x in that fragment.
    /// Fragments must already be top-to-bottom.
    public static func rangesInBox(
        _ box: CGRect,
        fragments: [MultiCursorFragment],
        insertionIndex: (CGFloat, MultiCursorFragment) -> Int
    ) -> [NSRange] {
        var ranges: [NSRange] = []
        for fragment in fragments {
            let used = fragment.usedRect
            if used.maxY < box.minY || used.minY > box.maxY { continue }
            let content = fragment.contentRange
            if box.minX >= used.maxX {
                ranges.append(NSRange(location: NSMaxRange(content), length: 0))
                continue
            }
            if box.maxX <= used.minX {
                ranges.append(NSRange(location: content.location, length: 0))
                continue
            }
            let leftX = min(max(box.minX, used.minX), used.maxX)
            let rightX = min(max(box.maxX, used.minX), used.maxX)
            var start = insertionIndex(leftX, fragment)
            var end = insertionIndex(rightX, fragment)
            if end < start { swap(&start, &end) }
            start = min(max(start, content.location), NSMaxRange(content))
            end = min(max(end, content.location), NSMaxRange(content))
            ranges.append(NSRange(location: start, length: end - start))
        }
        return ranges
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
