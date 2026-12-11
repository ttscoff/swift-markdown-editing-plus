import Foundation

/// Context for Markdown reference-link / wiki-link completion (nvALT-style).
public enum LinkCompletionKind: Sendable, Equatable {
    case none
    /// Inside `[text][partial` — suggest existing definition ids.
    case usage
    /// Inside a definition line `[partial` — suggest used ids that lack definitions.
    case definition
    /// Inside `[[partial` — suggest host-provided wiki titles.
    case wiki
    /// Inside inline `[^partial` — suggest footnote ids that have definitions.
    case footnoteUsage
    /// At the start of a line, inside `[^partial` — suggest referenced ids that have no definition.
    case footnoteDefinition
}

public struct LinkCompletionContext: Sendable, Equatable {
    public var kind: LinkCompletionKind
    /// Partial id/title range (UTF-16), from after the opening marker through the caret.
    public var range: NSRange

    public static let none = LinkCompletionContext(
        kind: .none,
        range: NSRange(location: NSNotFound, length: 0)
    )
}

public enum ReferenceLinkCompletion {
    public static func context(
        in document: String,
        at location: Int
    ) -> LinkCompletionContext {
        let ns = document as NSString
        guard location >= 0, location <= ns.length else { return .none }
        if LineHelpers.locationIsInsideFence(in: document, location: max(0, location - 1)) {
            return .none
        }

        if let wiki = wikiTitleRange(in: document, at: location) {
            return LinkCompletionContext(kind: .wiki, range: wiki)
        }

        let prefix = linePrefix(in: document, upTo: location)
        let lineStart = location - (prefix as NSString).length
        if let footnote = footnoteContext(in: prefix, lineStart: lineStart) {
            return footnote
        }

        let full = NSRange(location: 0, length: (prefix as NSString).length)

        if let usageRegex = try? NSRegularExpression(pattern: #"!?\[[^\]\n]*\]\[([^\]\n]*)$"#),
           let match = usageRegex.firstMatch(in: prefix, range: full),
           match.numberOfRanges > 1 {
            var query = match.range(at: 1)
            query.location += lineStart
            return LinkCompletionContext(kind: .usage, range: query)
        }

        if let defRegex = try? NSRegularExpression(pattern: #"^[ ]{0,3}\[([^\]\n]*)$"#),
           let match = defRegex.firstMatch(in: prefix, range: full),
           match.numberOfRanges > 1 {
            var query = match.range(at: 1)
            query.location += lineStart
            return LinkCompletionContext(kind: .definition, range: query)
        }

        return .none
    }

    public static func wikiTitleRange(in document: String, at location: Int) -> NSRange? {
        let ns = document as NSString
        guard location >= 0, location <= ns.length else { return nil }
        let prefixRange = linePrefixRange(in: document, upTo: location)
        guard location >= prefixRange.location + 2 else { return nil }

        let search = NSRange(location: prefixRange.location, length: location - prefixRange.location)
        let open = ns.range(of: "[[", options: [.backwards, .literal], range: search)
        guard open.location != NSNotFound else { return nil }

        let titleStart = open.location + 2
        guard titleStart <= location else { return nil }
        if titleStart < location,
           let first = ns.character(atUTF16Offset: titleStart),
           first.isWhitespace || first.isNewline {
            return nil
        }
        for index in titleStart..<location {
            if let ch = ns.character(atUTF16Offset: index),
               ch == "[" || ch == "]" || ch == "|" || ch == "#" {
                return nil
            }
        }
        return NSRange(location: titleStart, length: location - titleStart)
    }

    /// Just opened a usage `][` or a definition line `[`.
    public static func justOpened(in document: String, at location: Int) -> Bool {
        let ns = document as NSString
        guard location <= ns.length else { return false }
        if location >= 2 {
            let prev = ns.substring(with: NSRange(location: location - 2, length: 2))
            if prev == "][" { return true }
        }
        let prefix = linePrefix(in: document, upTo: location)
        return prefix.range(of: #"^[ ]{0,3}\[$"#, options: .regularExpression) != nil
    }

    public static func candidates(
        in document: String,
        kind: LinkCompletionKind,
        query: String,
        extraIDs: [String] = [],
        wikiTitles: [String] = [],
        caret: Int? = nil
    ) -> [String] {
        switch kind {
        case .none:
            return []
        case .wiki:
            return filter(wikiTitles, query: query)
        case .usage:
            let refs = collectReferences(in: document, ignoringUseAt: caret)
            var ids = refs.definitions
            ids.append(contentsOf: extraIDs)
            return filter(Array(Set(ids)), query: query)
        case .definition:
            let refs = collectReferences(in: document, ignoringUseAt: caret)
            let defined = Set(refs.definitions.map { normalizeKey($0) })
            var missing = refs.used.filter { !defined.contains(normalizeKey($0)) }
            missing.append(contentsOf: extraIDs.filter { !defined.contains(normalizeKey($0)) })
            return filter(Array(Set(missing)), query: query)
        case .footnoteUsage:
            return filter(
                collectFootnotes(in: document, ignoringUseAt: caret).defined,
                query: query
            )
        case .footnoteDefinition:
            let notes = collectFootnotes(in: document, ignoringUseAt: caret)
            let defined = Set(notes.defined.map { normalizeKey($0) })
            let missing = notes.used.filter { !defined.contains(normalizeKey($0)) }
            return filter(Array(Set(missing)), query: query)
        }
    }

    public static func footnoteInsertion(
        for label: String,
        hasClosingBracket: Bool,
        isDefinition: Bool
    ) -> String {
        if isDefinition {
            return hasClosingBracket ? label : label + "]: "
        }
        return hasClosingBracket ? label : label + "]"
    }

    /// Places the caret after `[^id]: ` once the id itself is in the document.
    /// Returns nil when the id is empty or the suffix is already present.
    public static func definitionTrailer(in document: String, at caret: Int) -> TextEdit? {
        let ns = document as NSString
        guard caret >= 0, caret <= ns.length else { return nil }
        if hasColonSpace(endingAt: caret, in: ns) { return nil }

        let probe: Int
        if caret < ns.length, ns.character(atUTF16Offset: caret) == "]" {
            probe = caret
        } else if caret > 0, ns.character(atUTF16Offset: caret - 1) == "]" {
            probe = caret - 1
        } else {
            probe = caret
        }
        let footnote = context(in: document, at: probe)
        guard footnote.kind == .footnoteDefinition, footnote.range.length > 0 else { return nil }

        if caret < ns.length, ns.character(atUTF16Offset: caret) == "]" {
            return trailerAfterBracket(in: ns, bracketAt: caret)
        }
        if caret > 0, ns.character(atUTF16Offset: caret - 1) == "]" {
            return trailerAfterBracket(in: ns, bracketAt: caret - 1)
        }
        return TextEdit.insert("]: ", at: caret)
    }

    public static func insertion(for label: String, hasClosingBracket: Bool) -> String {
        hasClosingBracket ? label : label + "]"
    }

    public static func wikiInsertion(for title: String, in document: String, after range: NSRange) -> String {
        let ns = document as NSString
        let end = NSMaxRange(range)
        if end + 2 <= ns.length {
            let next = ns.substring(with: NSRange(location: end, length: 2))
            if next == "]]" { return title }
        }
        if end < ns.length, ns.character(atUTF16Offset: end) == "]" {
            // single ] — still add one more for wiki
            return title + "]"
        }
        return title + "]]"
    }

    // MARK: - Internals

    private struct Refs {
        var definitions: [String]
        var used: [String]
    }

    private struct Footnotes {
        var defined: [String]
        var used: [String]
    }

    private static func footnoteContext(in prefix: String, lineStart: Int) -> LinkCompletionContext? {
        let full = NSRange(location: 0, length: (prefix as NSString).length)
        if let defRegex = try? NSRegularExpression(pattern: #"^[ ]{0,3}\[\^([^\]\n]*)$"#),
           let match = defRegex.firstMatch(in: prefix, range: full),
           match.numberOfRanges > 1 {
            var query = match.range(at: 1)
            query.location += lineStart
            return LinkCompletionContext(kind: .footnoteDefinition, range: query)
        }
        if let useRegex = try? NSRegularExpression(pattern: #"\[\^([^\]\n]*)$"#),
           let match = useRegex.firstMatch(in: prefix, range: full),
           match.numberOfRanges > 1 {
            var query = match.range(at: 1)
            query.location += lineStart
            return LinkCompletionContext(kind: .footnoteUsage, range: query)
        }
        return nil
    }

    private static func trailerAfterBracket(in ns: NSString, bracketAt: Int) -> TextEdit? {
        let after = bracketAt + 1
        if after + 1 < ns.length,
           ns.character(atUTF16Offset: after) == ":",
           ns.character(atUTF16Offset: after + 1) == " " {
            return TextEdit.moveCursor(to: after + 2)
        }
        if after < ns.length, ns.character(atUTF16Offset: after) == ":" {
            let next = after + 1
            if next == ns.length || ns.character(atUTF16Offset: next)?.isNewline == true {
                return TextEdit.insert(" ", at: next)
            }
            return TextEdit.moveCursor(to: next)
        }
        return TextEdit.insert(": ", at: after)
    }

    private static func hasColonSpace(endingAt caret: Int, in ns: NSString) -> Bool {
        guard caret >= 2 else { return false }
        return ns.substring(with: NSRange(location: caret - 2, length: 2)) == ": "
    }

    private static func collectFootnotes(in document: String, ignoringUseAt caret: Int? = nil) -> Footnotes {
        var defined: [String] = []
        var used: [String] = []
        var definedKeys = Set<String>()
        var usedKeys = Set<String>()
        var inFence = false
        var fenceChar: Character?

        LineHelpers.enumerateLines(in: document) { line in
            if let fence = LineHelpers.isFenceLine(line.content) {
                let marker = fence.marker.first
                if !inFence {
                    inFence = true
                    fenceChar = marker
                } else if marker == fenceChar {
                    inFence = false
                    fenceChar = nil
                }
                return
            }
            if inFence { return }

            let content = line.content
            let ns = content as NSString
            let full = NSRange(location: 0, length: ns.length)
            if let defRegex = try? NSRegularExpression(pattern: #"^[ ]{0,3}\[\^([^\]]+)\]:"#),
               let match = defRegex.firstMatch(in: content, range: full),
               match.numberOfRanges > 1 {
                let label = normalizeLabel(ns.substring(with: match.range(at: 1)))
                let key = normalizeKey(label)
                if !label.isEmpty, !definedKeys.contains(key) {
                    definedKeys.insert(key)
                    defined.append(label)
                }
                return
            }

            if let useRegex = try? NSRegularExpression(pattern: #"\[\^([^\]]+)\](?!:)"#) {
                for match in useRegex.matches(in: content, range: full) where match.numberOfRanges > 1 {
                    let docRange = NSRange(
                        location: line.contentRange.location + match.range.location,
                        length: match.range.length
                    )
                    // The paired `]` after the caret is the footnote being typed, not a use.
                    if let caret, caret >= docRange.location, caret < NSMaxRange(docRange) {
                        continue
                    }
                    let label = normalizeLabel(ns.substring(with: match.range(at: 1)))
                    let key = normalizeKey(label)
                    if !label.isEmpty, !usedKeys.contains(key) {
                        usedKeys.insert(key)
                        used.append(label)
                    }
                }
            }
        }

        return Footnotes(defined: defined, used: used)
    }

    /// `ignoringUseAt` is the caret inside a reference that is still being typed.
    /// Auto-pairing has already inserted the closing `]`, so that pair looks like
    /// a finished shortcut and would be offered back as the completion.
    private static func collectReferences(in document: String, ignoringUseAt caret: Int? = nil) -> Refs {
        var definitions: [String] = []
        var used: [String] = []
        var definedKeys = Set<String>()
        var usedKeys = Set<String>()
        var inFence = false
        var fenceChar: Character?

        LineHelpers.enumerateLines(in: document) { line in
            if let fence = LineHelpers.isFenceLine(line.content) {
                let marker = fence.marker.first
                if !inFence {
                    inFence = true
                    fenceChar = marker
                } else if marker == fenceChar {
                    inFence = false
                    fenceChar = nil
                }
                return
            }
            if inFence { return }

            let content = line.content
            let ns = content as NSString
            if let defRegex = try? NSRegularExpression(pattern: #"^[ ]{0,3}\[([^\]\n]+)\]:"#),
               let match = defRegex.firstMatch(in: content, range: NSRange(location: 0, length: ns.length)),
               match.numberOfRanges > 1 {
                let label = normalizeLabel(ns.substring(with: match.range(at: 1)))
                let key = normalizeKey(label)
                if !label.isEmpty, !definedKeys.contains(key) {
                    definedKeys.insert(key)
                    definitions.append(label)
                }
                return
            }

            if let usageRegex = try? NSRegularExpression(pattern: #"!?\[([^\]\n]*)\]\[([^\]\n]*)\]"#) {
                for match in usageRegex.matches(in: content, range: NSRange(location: 0, length: ns.length))
                where match.numberOfRanges >= 3 {
                    if containsCaret(caret, match: match.range, on: line) { continue }
                    let explicit = normalizeLabel(ns.substring(with: match.range(at: 2)))
                    let text = normalizeLabel(ns.substring(with: match.range(at: 1)))
                    let label = explicit.isEmpty ? text : explicit
                    let key = normalizeKey(label)
                    if !label.isEmpty, !usedKeys.contains(key) {
                        usedKeys.insert(key)
                        used.append(label)
                    }
                }
            }

            for shortcut in ReferenceLabels.shortcuts(in: content) where !usedKeys.contains(shortcut.key) {
                if containsCaret(caret, match: shortcut.range, on: line) { continue }
                usedKeys.insert(shortcut.key)
                used.append(shortcut.label)
            }
        }

        return Refs(definitions: definitions, used: used)
    }

    private static func containsCaret(_ caret: Int?, match: NSRange, on line: LineInfo) -> Bool {
        guard let caret else { return false }
        let doc = NSRange(location: line.contentRange.location + match.location, length: match.length)
        return caret >= doc.location && caret < NSMaxRange(doc)
    }

    private static func filter(_ source: [String], query: String) -> [String] {
        let filtered: [String]
        if query.isEmpty {
            filtered = source
        } else {
            filtered = source.filter {
                $0.range(of: query, options: .caseInsensitive) != nil
            }
        }
        return filtered.sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    private static func normalizeLabel(_ value: String) -> String {
        value
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func normalizeKey(_ value: String) -> String {
        ReferenceLabels.key(value)
    }

    private static func linePrefix(in document: String, upTo location: Int) -> String {
        let range = linePrefixRange(in: document, upTo: location)
        return (document as NSString).substring(with: range)
    }

    private static func linePrefixRange(in document: String, upTo location: Int) -> NSRange {
        let ns = document as NSString
        let loc = min(max(0, location), ns.length)
        if loc == 0 { return NSRange(location: 0, length: 0) }
        let newline = ns.rangeOfCharacter(
            from: .newlines,
            options: .backwards,
            range: NSRange(location: 0, length: loc)
        )
        let start = newline.location == NSNotFound ? 0 : NSMaxRange(newline)
        return NSRange(location: start, length: loc - start)
    }
}

/// A shortcut reference `[label]` that is not `[label][id]`, `[label](url)`, or a definition.
enum ReferenceLabels {
    struct Shortcut {
        var range: NSRange
        var label: String
        var key: String
    }

    static func key(_ value: String) -> String {
        display(value).lowercased()
    }

    static func display(_ value: String) -> String {
        value
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// The label of a link definition on this line, or nil.
    static func definitionKey(in line: String) -> String? {
        let ns = line as NSString
        guard let regex = try? NSRegularExpression(pattern: #"^[ ]{0,3}\[([^\]\n]+)\]:"#),
              let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1 else { return nil }
        let normalized = key(ns.substring(with: match.range(at: 1)))
        return normalized.isEmpty ? nil : normalized
    }

    static func shortcuts(in line: String) -> [Shortcut] {
        let ns = line as NSString
        guard let regex = try? NSRegularExpression(pattern: #"!?\[([^\]\n]+)\](?![:\[\(])"#) else {
            return []
        }
        return regex.matches(in: line, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            guard match.numberOfRanges > 1 else { return nil }
            let raw = ns.substring(with: match.range(at: 1))
            if raw.hasPrefix("^") { return nil }
            if isTaskCheckbox(match, in: line) { return nil }
            let label = display(raw)
            let normalized = key(raw)
            guard !normalized.isEmpty else { return nil }
            return Shortcut(range: match.range, label: label, key: normalized)
        }
    }

    private static func isTaskCheckbox(_ match: NSTextCheckingResult, in line: String) -> Bool {
        let ns = line as NSString
        let raw = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
        guard raw.isEmpty || raw == "x" || raw == "X" else { return false }
        let prefix = ns.substring(with: NSRange(location: 0, length: match.range.location))
        return prefix.range(
            of: #"^[\t ]*([-*+]|\d+[.)])[\t ]+$"#,
            options: .regularExpression
        ) != nil
    }
}
