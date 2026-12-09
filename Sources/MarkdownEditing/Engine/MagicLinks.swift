import Foundation

public enum MagicLinkKind: Sendable {
    case reference
    case footnote
}

public enum MagicLinks {
    public static func handle(kind: MagicLinkKind, in context: EditingContext) -> TextEdit? {
        if LineHelpers.locationIsInsideFence(in: context.text, location: context.selectedRange.location) {
            return nil
        }

        if let jump = jumpIfOnExisting(kind: kind, in: context) {
            return jump
        }

        switch kind {
        case .reference:
            return insertReference(in: context)
        case .footnote:
            return insertFootnote(in: context)
        }
    }

    public static func tabMagicLink(in context: EditingContext, backtab: Bool) -> TextEdit? {
        let loc = context.selectedRange.location
        let ns = context.text as NSString
        guard ns.length > 0 else { return nil }

        let insertAt: Int
        if loc > 0, ns.character(atUTF16Offset: loc - 1) == "]" {
            insertAt = loc
        } else if loc < ns.length, ns.character(atUTF16Offset: loc) == "]" {
            insertAt = loc + 1
        } else {
            return nil
        }

        if backtab {
            let insertion = "(http://)"
            return TextEdit(
                range: NSRange(location: insertAt, length: 0),
                replacement: insertion,
                selectedRange: NSRange(location: insertAt + 1, length: 7) // select http://
            )
        }

        // Tab: [] for reference id, or : http:// if ] alone on line
        let line = LineHelpers.line(in: context.text, containing: max(0, insertAt - 1))
        let stripped = LineHelpers.stripLeadingWhitespace(line.content)
        if stripped == "]" {
            return TextEdit.insert(": http://", at: insertAt, cursorOffset: 2)
        }
        return TextEdit(
            range: NSRange(location: insertAt, length: 0),
            replacement: "[]",
            selectedRange: NSRange(location: insertAt + 1, length: 0)
        )
    }

    private static func insertReference(in context: EditingContext) -> TextEdit? {
        let ns = context.text as NSString
        let target: NSRange
        if context.hasSelection {
            target = context.selectedRange
        } else if let word = wordRange(at: context.selectedRange.location, in: context.text) {
            target = word
        } else {
            // Nothing to wrap — insert an empty reference placeholder at the caret.
            target = NSRange(location: context.selectedRange.location, length: 0)
        }
        guard NSMaxRange(target) <= ns.length else { return nil }
        let selected = ns.substring(with: target)

        let n = nextNumber(kind: .reference, in: context.text)
        let inline = "[\(selected)][\(n)]"
        let definition = "[\(n)]: "
        // Surgical edit: rewrite from the target through EOF, leave the prefix alone.
        // Full-document replaces are flaky with NSTextView + highlighting.
        let afterTarget = ns.substring(
            with: NSRange(location: NSMaxRange(target), length: ns.length - NSMaxRange(target))
        )
        let bodyWithoutDef = ns.substring(with: NSRange(location: 0, length: target.location))
            + inline
            + afterTarget
        let leadingNewlines = appendNewlinesNeeded(in: bodyWithoutDef)
        let replacement = inline + afterTarget + leadingNewlines + definition
        let range = NSRange(location: target.location, length: ns.length - target.location)
        let defCursor = target.location
            + (inline as NSString).length
            + (afterTarget as NSString).length
            + (leadingNewlines as NSString).length
            + (definition as NSString).length
        return TextEdit(
            range: range,
            replacement: replacement,
            selectedRange: NSRange(location: defCursor, length: 0)
        )
    }

    private static func wordRange(at location: Int, in text: String) -> NSRange? {
        let ns = text as NSString
        guard ns.length > 0 else { return nil }
        let loc = min(max(0, location), ns.length)
        let letters = CharacterSet.alphanumerics.union(.init(charactersIn: "_-'"))
        var start = loc
        if start == ns.length { start -= 1 }
        guard start >= 0 else { return nil }

        // Prefer word containing caret, else word to the left.
        if start < ns.length {
            let isLetter = ns.unicodeScalar(at: start).map { letters.contains($0) } ?? false
            if !isLetter {
                let prevIsLetter = start > 0
                    && (ns.unicodeScalar(at: start - 1).map { letters.contains($0) } ?? false)
                if prevIsLetter {
                    start -= 1
                } else {
                    return nil
                }
            }
        }
        var i = start
        while i > 0, let prev = ns.unicodeScalar(at: i - 1), letters.contains(prev) {
            i -= 1
        }
        var j = start
        while j < ns.length, let ch = ns.unicodeScalar(at: j), letters.contains(ch) {
            j += 1
        }
        let range = NSRange(location: i, length: j - i)
        return range.length > 0 ? range : nil
    }

    private static func insertFootnote(in context: EditingContext) -> TextEdit {
        let n = nextNumber(kind: .footnote, in: context.text)
        let ns = context.text as NSString
        if context.hasSelection {
            let target = context.selectedRange
            let selected = context.selectedString
            let inline = "[^\(n)]"
            let definition = "[^\(n)]: \(selected)"
            let afterSel = ns.substring(
                with: NSRange(location: NSMaxRange(target), length: ns.length - NSMaxRange(target))
            )
            let bodyWithoutDef = ns.substring(with: NSRange(location: 0, length: target.location))
                + inline
                + afterSel
            let leading = appendNewlinesNeeded(in: bodyWithoutDef)
            let replacement = inline + afterSel + leading + definition
            return TextEdit(
                range: NSRange(location: target.location, length: ns.length - target.location),
                replacement: replacement,
                selectedRange: NSRange(
                    location: target.location + (inline as NSString).length,
                    length: 0
                )
            )
        } else {
            let insertLoc = insertionPointForFootnote(in: context)
            let inline = "[^\(n)]"
            let definition = "[^\(n)]: "
            let after = ns.substring(with: NSRange(location: insertLoc, length: ns.length - insertLoc))
            let bodyWithoutDef = ns.substring(with: NSRange(location: 0, length: insertLoc))
                + inline
                + after
            let leading = appendNewlinesNeeded(in: bodyWithoutDef)
            let replacement = inline + after + leading + definition
            let defCursor = insertLoc
                + (inline as NSString).length
                + (after as NSString).length
                + (leading as NSString).length
                + (definition as NSString).length
            return TextEdit(
                range: NSRange(location: insertLoc, length: ns.length - insertLoc),
                replacement: replacement,
                selectedRange: NSRange(location: defCursor, length: 0)
            )
        }
    }

    private static func insertionPointForFootnote(in context: EditingContext) -> Int {
        let loc = context.selectedRange.location
        let ns = context.text as NSString
        // If inside a word, insert after the word
        var end = loc
        while end < ns.length {
            guard let scalar = ns.unicodeScalar(at: end),
                  CharacterSet.alphanumerics.contains(scalar) else {
                break
            }
            end += 1
        }
        return end
    }

    private static func jumpIfOnExisting(kind: MagicLinkKind, in context: EditingContext) -> TextEdit? {
        // With an explicit selection, always insert/wrap — don't steal into jump mode.
        if context.hasSelection { return nil }

        let loc = context.selectedRange.location
        let text = context.text
        let ns = text as NSString
        let line = LineHelpers.line(in: text, containing: loc)

        // Definition line under caret
        if let id = definitionID(on: line.content, kind: kind) {
            if let use = firstUseLocation(of: id, kind: kind, in: text) {
                return TextEdit.moveCursor(to: use)
            }
            return nil
        }

        let pattern: String
        switch kind {
        case .reference:
            // Only real reference uses: [text][id] — not tasks [ ]/[x], not bare [text].
            pattern = #"\[([^\]\n]+)\]\[([^\]\n]*)\]"#
        case .footnote:
            pattern = #"\[\^([^\]]+)\]"#
        }
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }

        let lineRange = line.contentRange
        let matches = regex.matches(in: text, range: lineRange)
        for match in matches {
            guard NSLocationInRange(loc, match.range) || loc == NSMaxRange(match.range) else {
                continue
            }
            let idRange: NSRange
            switch kind {
            case .reference:
                idRange = match.range(at: 2)
            case .footnote:
                idRange = match.range(at: 1)
            }
            guard idRange.location != NSNotFound else { continue }
            let id = ns.substring(with: idRange)
            let lookupID = id.isEmpty ? ns.substring(with: match.range(at: 1)) : id

            if let def = definitionLocation(of: lookupID, kind: kind, in: text) {
                return TextEdit.moveCursor(to: def)
            }
            // Append missing definition for an existing use.
            let leading = appendNewlinesNeeded(in: text)
            let defText: String
            switch kind {
            case .reference:
                let defID = id.isEmpty ? String(nextNumber(kind: .reference, in: text)) : id
                defText = "[\(defID)]: "
            case .footnote:
                defText = "[^\(lookupID)]: "
            }
            let newText = text + leading + defText
            return TextEdit(
                range: NSRange(location: 0, length: ns.length),
                replacement: newText,
                selectedRange: NSRange(location: (newText as NSString).length, length: 0)
            )
        }
        return nil
    }

    private static func nextNumber(kind: MagicLinkKind, in text: String) -> Int {
        let pattern: String
        switch kind {
        case .reference:
            pattern = #"\[(\d+)\]:"#
        case .footnote:
            pattern = #"\[\^(\d+)\]:"#
        }
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return 1 }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var maxN = 0
        for match in matches {
            let id = ns.substring(with: match.range(at: 1))
            maxN = max(maxN, Int(id) ?? 0)
        }
        // Also scan uses
        let usePattern: String
        switch kind {
        case .reference:
            usePattern = #"\]\[(\d+)\]"#
        case .footnote:
            usePattern = #"\[\^(\d+)\]"#
        }
        if let useRegex = try? NSRegularExpression(pattern: usePattern) {
            for match in useRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let id = ns.substring(with: match.range(at: 1))
                maxN = max(maxN, Int(id) ?? 0)
            }
        }
        return maxN + 1
    }

    private static func appendNewlinesNeeded(in text: String) -> String {
        if text.isEmpty { return "" }
        if text.hasSuffix("\n\n") { return "" }
        if text.hasSuffix("\n") { return "\n" }
        return "\n\n"
    }

    private static func isDefinitionLine(_ line: String, id: String, kind: MagicLinkKind) -> Bool {
        switch kind {
        case .reference:
            return line.range(
                of: #"^[ \t]*\["# + NSRegularExpression.escapedPattern(for: id) + #"\]:"#,
                options: .regularExpression
            ) != nil
        case .footnote:
            return line.range(
                of: #"^[ \t]*\[\^"# + NSRegularExpression.escapedPattern(for: id) + #"\]:"#,
                options: .regularExpression
            ) != nil
        }
    }

    private static func definitionID(on line: String, kind: MagicLinkKind) -> String? {
        let pattern: String
        switch kind {
        case .reference:
            // Spaces/tabs only — never newlines, or a blank line above can steal the match.
            pattern = #"^[ \t]*\[([^\]^]+)\]:[ \t]*"#
        case .footnote:
            pattern = #"^[ \t]*\[\^([^\]]+)\]:[ \t]*"#
        }
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)),
              let r = Range(match.range(at: 1), in: line) else {
            return nil
        }
        return String(line[r])
    }

    private static func definitionLocation(of id: String, kind: MagicLinkKind, in text: String) -> Int? {
        let pattern: String
        switch kind {
        case .reference:
            // `[ \t]*` not `\s*` — `\s` matches newlines and can anchor on the blank line above.
            pattern = #"^[ \t]*\["# + NSRegularExpression.escapedPattern(for: id) + #"\]:"#
        case .footnote:
            pattern = #"^[ \t]*\[\^"# + NSRegularExpression.escapedPattern(for: id) + #"\]:"#
        }
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .anchorsMatchLines) else {
            return nil
        }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        // Land on the `[` of the definition, not leading indentation.
        let full = match.range
        let line = LineHelpers.line(in: text, containing: full.location)
        let content = line.content as NSString
        let bracket = content.range(of: kind == .reference ? "[" : "[^")
        if bracket.location != NSNotFound {
            return line.range.location + bracket.location
        }
        return full.location
    }

    private static func firstUseLocation(of id: String, kind: MagicLinkKind, in text: String) -> Int? {
        let pattern: String
        switch kind {
        case .reference:
            pattern = #"\["# + NSRegularExpression.escapedPattern(for: id) + #"\](?!:)|\]\["# + NSRegularExpression.escapedPattern(for: id) + #"\]"#
        case .footnote:
            pattern = #"\[\^"# + NSRegularExpression.escapedPattern(for: id) + #"\](?!:)"#
        }
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        return match.range.location
    }
}
