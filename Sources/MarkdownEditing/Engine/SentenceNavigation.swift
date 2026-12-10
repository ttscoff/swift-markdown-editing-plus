import Foundation

/// Caret movement by sentence. A sentence starts at its first character that
/// is not whitespace. Blank lines between sentences are not stops.
public enum SentenceNavigation {
    /// The caret lands at the start of the next sentence.
    /// A selection uses its end. Nil when there is no later sentence.
    public static func moveForward(in context: EditingContext) -> TextEdit? {
        let starts = contentStarts(in: context.text)
        let caret = min(NSMaxRange(context.selectedRange), context.utf16Length)
        guard let next = starts.first(where: { $0 > caret }) else { return nil }
        return .moveCursor(to: next)
    }

    /// The caret lands at the start of the sentence it is in.
    /// When it is already there, it lands at the start of the previous sentence.
    /// A selection uses its start. Nil when there is no earlier start.
    public static func moveBackward(in context: EditingContext) -> TextEdit? {
        let starts = contentStarts(in: context.text)
        let caret = min(max(0, context.selectedRange.location), context.utf16Length)
        guard let index = starts.lastIndex(where: { $0 <= caret }) else { return nil }
        if caret > starts[index] {
            return .moveCursor(to: starts[index])
        }
        guard index > 0 else { return nil }
        return .moveCursor(to: starts[index - 1])
    }

    /// First non-whitespace index of each localized sentence, in order.
    private static func contentStarts(in text: String) -> [Int] {
        let ns = text as NSString
        guard ns.length > 0 else { return [] }
        var starts: [Int] = []
        ns.enumerateSubstrings(
            in: NSRange(location: 0, length: ns.length),
            options: [.bySentences, .localized, .substringNotRequired]
        ) { _, range, _, _ in
            if let start = firstContentIndex(in: range, ns: ns) {
                starts.append(start)
            }
        }
        return starts
    }

    private static func firstContentIndex(in range: NSRange, ns: NSString) -> Int? {
        let substring = ns.substring(with: range)
        var utf16 = 0
        for scalar in substring.unicodeScalars {
            if !CharacterSet.whitespacesAndNewlines.contains(scalar) {
                return range.location + utf16
            }
            utf16 += scalar.utf16.count
        }
        return nil
    }
}
