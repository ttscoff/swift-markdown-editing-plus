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

    public static func accept(in context: EditingContext) -> TextEdit? {
        guard let span = span(at: context.selectedRange.location, in: context.text) else {
            return nil
        }
        let accepted: String
        switch span.kind {
        case .addition, .highlight:
            accepted = span.inner
        case .deletion, .comment:
            accepted = ""
        case .substitution:
            accepted = span.substitutionNew ?? span.inner
        }
        return TextEdit(
            range: span.range,
            replacement: accepted,
            selectedRange: NSRange(location: span.range.location + (accepted as NSString).length, length: 0)
        )
    }

    public static func reject(in context: EditingContext) -> TextEdit? {
        guard let span = span(at: context.selectedRange.location, in: context.text) else {
            return nil
        }
        let rejected: String
        switch span.kind {
        case .addition, .comment, .highlight:
            rejected = ""
        case .deletion:
            rejected = span.inner
        case .substitution:
            rejected = span.substitutionOld ?? ""
        }
        return TextEdit(
            range: span.range,
            replacement: rejected,
            selectedRange: NSRange(location: span.range.location + (rejected as NSString).length, length: 0)
        )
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
