import Foundation

/// Ranges where spelling, grammar, and substitution should stay quiet.
public enum CodeSpelling {
    /// True when `range` sits in inline code or a fenced block, including an unclosed fence.
    /// A caret (zero-length range) is inside only when it is strictly within the region.
    public static func contains(_ range: NSRange, in text: String) -> Bool {
        guard range.location >= 0, range.location != NSNotFound else { return false }
        for region in regions(in: text) {
            if range.length == 0 {
                if NSLocationInRange(range.location, region) { return true }
            } else if NSIntersectionRange(range, region).length > 0 {
                return true
            }
        }
        return false
    }

    private static func regions(in text: String) -> [NSRange] {
        var regions: [NSRange] = []
        var inFence = false
        var fenceCharacter: Character?
        LineHelpers.enumerateLines(in: text) { line in
            if let fence = LineHelpers.isFenceLine(line.content) {
                let marker = fence.marker.first
                if !inFence {
                    inFence = true
                    fenceCharacter = marker
                    regions.append(line.range)
                } else if marker == fenceCharacter {
                    inFence = false
                    fenceCharacter = nil
                    regions.append(line.range)
                } else {
                    regions.append(line.range)
                }
                return
            }
            if inFence {
                regions.append(line.range)
            }
        }
        let ns = text as NSString
        if let regex = try? NSRegularExpression(pattern: #"`[^`\n]+`"#) {
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                if regions.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) { continue }
                regions.append(match.range)
            }
        }
        return regions
    }
}
