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
        if loc > 0, Character(UnicodeScalar(ns.character(at: loc - 1))!) == "]" {
            insertAt = loc
        } else if loc < ns.length, Character(UnicodeScalar(ns.character(at: loc))!) == "]" {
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
        guard context.hasSelection else {
            return nil
        }
        let n = nextNumber(kind: .reference, in: context.text)
        let selected = context.selectedString
        let inline = "[\(selected)][\(n)]"
        let definition = "[\(n)]: "
        let ns = context.text as NSString
        let leading = appendNewlinesNeeded(in: context.text)
        let prefix = ns.substring(with: NSRange(location: 0, length: context.selectedRange.location))
        let suffixStart = NSMaxRange(context.selectedRange)
        let suffix = ns.substring(with: NSRange(location: suffixStart, length: ns.length - suffixStart))
        let newText = prefix + inline + suffix + leading + definition
        let defCursor = (prefix as NSString).length + (inline as NSString).length
            + (suffix as NSString).length + (leading as NSString).length + (definition as NSString).length
        return TextEdit(
            range: NSRange(location: 0, length: ns.length),
            replacement: newText,
            selectedRange: NSRange(location: defCursor, length: 0)
        )
    }

    private static func insertFootnote(in context: EditingContext) -> TextEdit {
        let n = nextNumber(kind: .footnote, in: context.text)
        let ns = context.text as NSString
        let selected = context.selectedString
        let inline: String
        if context.hasSelection {
            inline = "[^\(n)]"
            let definition = "[^\(n)]: \(selected)"
            let prefix = ns.substring(with: NSRange(location: 0, length: context.selectedRange.location))
            let afterSel = NSMaxRange(context.selectedRange)
            let middle = ns.substring(with: NSRange(location: afterSel, length: ns.length - afterSel))
            // Remove selection from body (moved to footnote), insert marker at selection start
            let leading = appendNewlinesNeeded(in: prefix + inline + middle)
            let newText = prefix + inline + middle + leading + definition
            let cursor = (prefix as NSString).length + (inline as NSString).length
            return TextEdit(
                range: NSRange(location: 0, length: ns.length),
                replacement: newText,
                selectedRange: NSRange(location: cursor, length: 0)
            )
        } else {
            let insertLoc = insertionPointForFootnote(in: context)
            inline = "[^\(n)]"
            let definition = "[^\(n)]: "
            let prefix = ns.substring(with: NSRange(location: 0, length: insertLoc))
            let suffix = ns.substring(with: NSRange(location: insertLoc, length: ns.length - insertLoc))
            let leading = appendNewlinesNeeded(in: prefix + inline + suffix)
            let newText = prefix + inline + suffix + leading + definition
            let defCursor = (newText as NSString).length
            return TextEdit(
                range: NSRange(location: 0, length: ns.length),
                replacement: newText,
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
            let ch = ns.character(at: end)
            if CharacterSet.alphanumerics.contains(UnicodeScalar(ch)!) {
                end += 1
            } else {
                break
            }
        }
        return end
    }

    private static func jumpIfOnExisting(kind: MagicLinkKind, in context: EditingContext) -> TextEdit? {
        let loc = context.selectedRange.location
        let text = context.text
        let ns = text as NSString

        let pattern: String
        switch kind {
        case .reference:
            pattern = #"\[([^\]^]+)\](?:\[([^\]]*)\])?"#
        case .footnote:
            pattern = #"\[\^([^\]]+)\]"#
        }
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }

        let line = LineHelpers.line(in: text, containing: loc)
        let lineRange = line.contentRange
        let matches = regex.matches(in: text, range: lineRange)
        for match in matches {
            if NSLocationInRange(loc, match.range) || loc == NSMaxRange(match.range) {
                let idRange = match.range(at: 1)
                guard idRange.location != NSNotFound else { continue }
                let id = ns.substring(with: idRange)
                if isDefinitionLine(line.content, id: id, kind: kind) {
                    if let use = firstUseLocation(of: id, kind: kind, in: text) {
                        return TextEdit.moveCursor(to: use)
                    }
                } else if let def = definitionLocation(of: id, kind: kind, in: text) {
                    return TextEdit.moveCursor(to: def)
                } else {
                    // Append missing definition
                    let leading = appendNewlinesNeeded(in: text)
                    let defText: String
                    switch kind {
                    case .reference: defText = "[\(id)]: "
                    case .footnote: defText = "[^\(id)]: "
                    }
                    let newText = text + leading + defText
                    return TextEdit(
                        range: NSRange(location: 0, length: ns.length),
                        replacement: newText,
                        selectedRange: NSRange(location: (newText as NSString).length, length: 0)
                    )
                }
            }
        }

        // Definition line under caret
        if let id = definitionID(on: line.content, kind: kind) {
            if let use = firstUseLocation(of: id, kind: kind, in: text) {
                return TextEdit.moveCursor(to: use)
            }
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
            return line.range(of: #"^\s*\["# + NSRegularExpression.escapedPattern(for: id) + #"\]:"#, options: .regularExpression) != nil
        case .footnote:
            return line.range(of: #"^\s*\[\^"# + NSRegularExpression.escapedPattern(for: id) + #"\]:"#, options: .regularExpression) != nil
        }
    }

    private static func definitionID(on line: String, kind: MagicLinkKind) -> String? {
        let pattern: String
        switch kind {
        case .reference:
            pattern = #"^\s*\[([^\]^]+)\]:\s*"#
        case .footnote:
            pattern = #"^\s*\[\^([^\]]+)\]:\s*"#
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
            pattern = #"^\s*\["# + NSRegularExpression.escapedPattern(for: id) + #"\]:"#
        case .footnote:
            pattern = #"^\s*\[\^"# + NSRegularExpression.escapedPattern(for: id) + #"\]:"#
        }
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .anchorsMatchLines) else {
            return nil
        }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        return match.range.location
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
