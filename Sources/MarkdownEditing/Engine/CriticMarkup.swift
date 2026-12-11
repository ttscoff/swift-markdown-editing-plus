import Foundation

public enum CriticMarkupKind: String, Sendable, CaseIterable {
    case addition
    case deletion
    case highlight
    case comment
    case substitution
}

public enum CriticMarkup {
    public static func wrap(_ kind: CriticMarkupKind, in context: EditingContext) -> TextEdit {
        let selected = context.hasSelection ? context.selectedString : ""
        let (prefix, suffix): (String, String)
        switch kind {
        case .addition:
            prefix = "{++"
            suffix = "++}"
        case .deletion:
            prefix = "{--"
            suffix = "--}"
        case .highlight:
            prefix = "{=="
            suffix = "==}"
        case .comment:
            prefix = "{>>"
            suffix = "<<}"
        case .substitution:
            // substitution uses {~~old~>new~~}; with selection treat as old, empty new
            let replacement = "{~~\(selected)~>" + "~~}"
            if context.hasSelection {
                let cursor = context.selectedRange.location + 3 + (selected as NSString).length + 2
                return TextEdit(
                    range: context.selectedRange,
                    replacement: replacement,
                    selectedRange: NSRange(location: cursor, length: 0)
                )
            }
            return TextEdit.insert("{~~~>~~}", at: context.selectedRange.location, cursorOffset: 3)
        }
        if context.hasSelection {
            let replacement = prefix + selected + suffix
            return TextEdit(
                range: context.selectedRange,
                replacement: replacement,
                selectedRange: NSRange(
                    location: context.selectedRange.location + (prefix as NSString).length,
                    length: context.selectedRange.length
                )
            )
        }
        let pair = prefix + suffix
        return TextEdit.insert(pair, at: context.selectedRange.location, cursorOffset: (prefix as NSString).length)
    }

    /// Accepts every mark the selection touches. A caret with no selection accepts
    /// the mark that contains it.
    public static func accept(in context: EditingContext) -> TextEdit? {
        resolve(in: context, accepting: true, entireDocument: false)
    }

    /// Rejects every mark the selection touches. A caret with no selection rejects
    /// the mark that contains it.
    public static func reject(in context: EditingContext) -> TextEdit? {
        resolve(in: context, accepting: false, entireDocument: false)
    }

    /// Accepts every CriticMarkup mark in the document.
    public static func acceptAll(in context: EditingContext) -> TextEdit? {
        resolve(in: context, accepting: true, entireDocument: true)
    }

    /// Rejects every CriticMarkup mark in the document.
    public static func rejectAll(in context: EditingContext) -> TextEdit? {
        resolve(in: context, accepting: false, entireDocument: true)
    }

    private static func resolve(
        in context: EditingContext,
        accepting: Bool,
        entireDocument: Bool
    ) -> TextEdit? {
        let spans = allSpans(in: context.text)
        let chosen: [Span]
        if entireDocument {
            chosen = spans
        } else if context.selectedRange.length == 0 {
            chosen = span(at: context.selectedRange.location, in: context.text).map { [$0] } ?? []
        } else {
            let selection = context.selectedRange
            chosen = spans.filter { NSIntersectionRange($0.range, selection).length > 0 }
        }
        return edit(spans: chosen, accepting: accepting, in: context.text)
    }

    private static func edit(spans: [Span], accepting: Bool, in text: String) -> TextEdit? {
        let sorted = spans.sorted { $0.range.location < $1.range.location }
        var chosen: [Span] = []
        var cursor = 0
        for span in sorted {
            if !chosen.isEmpty, span.range.location < cursor { continue }
            chosen.append(span)
            cursor = NSMaxRange(span.range)
        }
        guard let first = chosen.first, let last = chosen.last else { return nil }
        let ns = text as NSString
        let start = first.range.location
        let end = NSMaxRange(last.range)
        var built = ""
        var position = start
        for span in chosen {
            if span.range.location > position {
                built += ns.substring(with: NSRange(location: position, length: span.range.location - position))
            }
            built += accepting ? accepted(span) : rejected(span)
            position = NSMaxRange(span.range)
        }
        let range = NSRange(location: start, length: end - start)
        guard built != ns.substring(with: range) else { return nil }
        return TextEdit(
            range: range,
            replacement: built,
            selectedRange: NSRange(location: start + (built as NSString).length, length: 0)
        )
    }

    private static func accepted(_ span: Span) -> String {
        switch span.kind {
        case .addition, .highlight:
            return span.inner
        case .deletion, .comment:
            return ""
        case .substitution:
            return span.substitutionNew ?? span.inner
        }
    }

    private static func rejected(_ span: Span) -> String {
        switch span.kind {
        case .addition, .comment, .highlight:
            return ""
        case .deletion:
            return span.inner
        case .substitution:
            return span.substitutionOld ?? ""
        }
    }

    public static func selectNext(in context: EditingContext, backward: Bool) -> TextEdit? {
        let spans = allSpans(in: context.text)
        guard !spans.isEmpty else { return nil }
        let loc = context.selectedRange.location
        if backward {
            if let found = spans.last(where: { $0.range.location < loc }) {
                return TextEdit(
                    range: NSRange(location: found.range.location, length: 0),
                    replacement: "",
                    selectedRange: found.range
                )
            }
            if let last = spans.last {
                return TextEdit(
                    range: NSRange(location: last.range.location, length: 0),
                    replacement: "",
                    selectedRange: last.range
                )
            }
        } else {
            if let found = spans.first(where: { $0.range.location > loc }) {
                return TextEdit(
                    range: NSRange(location: found.range.location, length: 0),
                    replacement: "",
                    selectedRange: found.range
                )
            }
            if let first = spans.first {
                return TextEdit(
                    range: NSRange(location: first.range.location, length: 0),
                    replacement: "",
                    selectedRange: first.range
                )
            }
        }
        return nil
    }

    struct Span {
        var kind: CriticMarkupKind
        var range: NSRange
        var inner: String
        var substitutionOld: String?
        var substitutionNew: String?
    }

    private static func span(at location: Int, in text: String) -> Span? {
        allSpans(in: text).first { NSLocationInRange(location, $0.range) || location == $0.range.location }
    }

    private static func allSpans(in text: String) -> [Span] {
        let patterns: [(CriticMarkupKind, String)] = [
            (.addition, #"\{\+\+([\s\S]*?)\+\+\}"#),
            (.deletion, #"\{--([\s\S]*?)--\}"#),
            (.highlight, #"\{==([\s\S]*?)==\}"#),
            (.comment, #"\{>>([\s\S]*?)<<\}"#),
            (.substitution, #"\{~~([\s\S]*?)~>([\s\S]*?)~~\}"#)
        ]
        let ns = text as NSString
        var result: [Span] = []
        for (kind, pattern) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                if kind == .substitution, match.numberOfRanges >= 3 {
                    let old = ns.substring(with: match.range(at: 1))
                    let new = ns.substring(with: match.range(at: 2))
                    result.append(Span(
                        kind: kind,
                        range: match.range,
                        inner: old,
                        substitutionOld: old,
                        substitutionNew: new
                    ))
                } else if match.numberOfRanges >= 2 {
                    result.append(Span(
                        kind: kind,
                        range: match.range,
                        inner: ns.substring(with: match.range(at: 1)),
                        substitutionOld: nil,
                        substitutionNew: nil
                    ))
                }
            }
        }
        return result.sorted { $0.range.location < $1.range.location }
    }
}
