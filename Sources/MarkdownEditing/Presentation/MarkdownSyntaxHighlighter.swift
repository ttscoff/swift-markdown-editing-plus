import AppKit

/// Pure Markdown highlight ranges — safe to call from tests without the main actor.
public enum MarkdownSyntaxSpans {
    public enum Kind: Sendable, Equatable {
        case heading(level: Int)
        case quote
        case list
        case code
        /// Color for the full emphasis marker span (`**…**`, `_…_`, etc.).
        case emphasis
        /// Inner bold content.
        case bold
        /// Inner italic content.
        case italic
        case link
        case fence
        /// HTML comment, markers and text together.
        case comment
        /// `~~struck~~`, markers and text.
        case strikethrough
        /// `==highlight==`, markers and text.
        case highlight
        /// `[[wiki link]]`, brackets and title.
        case wikiLink
        /// A thematic break on its own line (`---`, `***`, `___`).
        case thematicBreak
        /// A pipe in a table row.
        case table
        /// `{++addition++}`, markers and text.
        case criticAddition
        /// `{--deletion--}`, and the old side of `{~~old~>new~~}`. Drawn with a strike.
        case criticDeletion
        /// A whole row of a detected table. Drawn in the code face so column padding lines up.
        case tableRow
    }

    public struct Span: Equatable, Sendable {
        public var range: NSRange
        public var kind: Kind
    }

    /// Returns highlight spans for `text`. Inline code never crosses newlines;
    /// fenced blocks use matched open/close markers.
    public static func spans(in text: String) -> [Span] {
        let ns = text as NSString
        guard ns.length > 0 else { return [] }

        var result: [Span] = []
        let fenceRanges = matchedFenceRanges(in: text)
        let comments = htmlCommentRanges(in: text, fenceBodies: fenceRanges.body)
        let inlineCode = inlineCodeRanges(in: text)

        func inFenceBody(_ range: NSRange) -> Bool {
            fenceRanges.body.contains { NSIntersectionRange($0, range).length > 0 }
        }

        func emit(_ range: NSRange, kind: Kind) {
            guard !inFenceBody(range) else { return }
            if inlineCode.contains(where: { NSIntersectionRange($0, range).length > 0 }),
               kind != .code, kind != .fence {
                return
            }
            for piece in subtracting(comments, from: range) where piece.length > 0 {
                result.append(Span(range: piece, kind: kind))
            }
        }

        func append(pattern: String, kind: Kind, options: NSRegularExpression.Options = []) {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return }
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                emit(match.range, kind: kind)
            }
        }

        func appendEmphasis(pattern: String, trait: Kind) {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                emit(match.range, kind: .emphasis)
                for i in 1..<match.numberOfRanges {
                    let inner = match.range(at: i)
                    if inner.location != NSNotFound, inner.length > 0 {
                        emit(inner, kind: trait)
                        break
                    }
                }
            }
        }

        // Headings: capture level from the leading hashes.
        if let headingRegex = try? NSRegularExpression(
            pattern: #"^(#{1,6})[ \t]+.*$"#,
            options: .anchorsMatchLines
        ) {
            for match in headingRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let levelRange = match.range(at: 1)
                let level = levelRange.location != NSNotFound ? levelRange.length : 1
                emit(match.range, kind: .heading(level: min(6, max(1, level))))
            }
        }

        append(pattern: #"^>[ \t]?.*$"#, kind: .quote, options: .anchorsMatchLines)
        append(pattern: #"^[ \t]*([-*+]|\d+[.)])[ \t]+"#, kind: .list, options: .anchorsMatchLines)

        // Inline code: single line only — never let a stray ` paint the rest of the doc.
        append(pattern: #"`[^`\n]+`"#, kind: .code)

        // Bold before italic so ** is not eaten as two italic runs.
        appendEmphasis(pattern: #"\*\*([^*\n]+?)\*\*|__([^_\n]+?)__"#, trait: .bold)
        appendEmphasis(
            pattern: #"(?<!\*)\*([^*\s\n][^*\n]*)\*(?!\*)|(?<!_)_([^_\s\n][^_\n]*)_(?!_)"#,
            trait: .italic
        )

        // Links must be closed on the same line.
        append(pattern: #"\[[^\]\n]+\]\([^\)\n]+\)"#, kind: .link)
        append(pattern: #"\[[^\]\n]+\]\[[^\]\n]*\]"#, kind: .link)
        for range in shortcutLinkRanges(in: text) {
            emit(range, kind: .link)
        }

        append(pattern: #"~~[^~\n]+~~"#, kind: .strikethrough)
        append(pattern: #"==[^=\n]+=="#, kind: .highlight)
        appendCriticMarkup(in: text, emit: emit)
        append(pattern: #"\[\[[^\]\n]+\]\]"#, kind: .wikiLink)
        append(
            pattern: #"^[ \t]{0,3}(?:(?:-[ \t]*){3,}|(?:\*[ \t]*){3,}|(?:_[ \t]*){3,})$"#,
            kind: .thematicBreak,
            options: .anchorsMatchLines
        )
        for range in tablePipeRanges(in: text) {
            emit(range, kind: .table)
        }
        for line in tableLines(in: text) {
            result.append(Span(range: line.contentRange, kind: .tableRow))
        }

        for range in fenceRanges.lines {
            result.append(Span(range: range, kind: .fence))
        }
        for range in fenceRanges.body {
            result.append(Span(range: range, kind: .code))
        }
        for range in comments {
            result.append(Span(range: range, kind: .comment))
        }

        return result
    }

    /// CriticMarkup marks. A substitution strikes through `{~~old~>` and colors `new~~}` as an addition.
    private static func appendCriticMarkup(
        in text: String,
        emit: (NSRange, Kind) -> Void
    ) {
        let ns = text as NSString
        func matches(_ pattern: String) -> [NSTextCheckingResult] {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
            return regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        }
        for match in matches(#"\{\+\+[\s\S]*?\+\+\}"#) {
            emit(match.range, .criticAddition)
        }
        for match in matches(#"\{--[\s\S]*?--\}"#) {
            emit(match.range, .criticDeletion)
        }
        for match in matches(#"\{==[\s\S]*?==\}"#) {
            emit(match.range, .highlight)
        }
        for match in matches(#"\{>>[\s\S]*?<<\}"#) {
            emit(match.range, .comment)
        }
        for match in matches(#"\{~~[\s\S]*?~>[\s\S]*?~~\}"#) {
            let whole = match.range
            let source = ns.substring(with: whole) as NSString
            let arrow = source.range(of: "~>")
            guard arrow.location != NSNotFound else { continue }
            let split = whole.location + NSMaxRange(arrow)
            emit(NSRange(location: whole.location, length: split - whole.location), .criticDeletion)
            emit(NSRange(location: split, length: NSMaxRange(whole) - split), .criticAddition)
        }
    }

    /// `[label]` whose label matches a link definition. Full references and inline links stay on their own patterns.
    private static func shortcutLinkRanges(in text: String) -> [NSRange] {
        var defined = Set<String>()
        var inFence = false
        var fenceChar: Character?

        func insideFence(_ line: LineInfo) -> Bool {
            if let fence = LineHelpers.isFenceLine(line.content) {
                let marker = fence.marker.first
                if !inFence {
                    inFence = true
                    fenceChar = marker
                } else if marker == fenceChar {
                    inFence = false
                    fenceChar = nil
                }
                return true
            }
            return inFence
        }

        LineHelpers.enumerateLines(in: text) { line in
            if insideFence(line) { return }
            if let key = ReferenceLabels.definitionKey(in: line.content) {
                defined.insert(key)
            }
        }
        guard !defined.isEmpty else { return [] }

        let code = inlineCodeRanges(in: text)
        var ranges: [NSRange] = []
        inFence = false
        fenceChar = nil
        LineHelpers.enumerateLines(in: text) { line in
            if insideFence(line) { return }
            for shortcut in ReferenceLabels.shortcuts(in: line.content) where defined.contains(shortcut.key) {
                let range = NSRange(
                    location: line.contentRange.location + shortcut.range.location,
                    length: shortcut.range.length
                )
                if code.contains(where: { NSIntersectionRange($0, range).length > 0 }) { continue }
                ranges.append(range)
            }
        }
        return ranges
    }

    /// Lines of a table: a run of `| ... |` rows that includes a `| --- |` separator.
    /// A pipe line with no separator is left in the body face. Rows inside a fence stay code.
    static func tableLines(in text: String) -> [LineInfo] {
        var result: [LineInfo] = []
        var block: [LineInfo] = []
        var inFence = false
        var fenceCharacter: Character?

        func flush() {
            if block.contains(where: isSeparatorLine) {
                result.append(contentsOf: block)
            }
            block.removeAll()
        }

        LineHelpers.enumerateLines(in: text) { line in
            if let fence = LineHelpers.isFenceLine(line.content) {
                flush()
                let marker = fence.marker.first
                if !inFence {
                    inFence = true
                    fenceCharacter = marker
                } else if marker == fenceCharacter {
                    inFence = false
                    fenceCharacter = nil
                }
                return
            }
            if inFence { return }
            if TableLayout.outerRow(line.content) != nil {
                block.append(line)
            } else {
                flush()
            }
        }
        flush()
        return result
    }

    private static func isSeparatorLine(_ line: LineInfo) -> Bool {
        guard let row = TableLayout.outerRow(line.content) else { return false }
        return !row.cells.isEmpty && row.cells.allSatisfy { $0.separator != nil }
    }

    /// Pipes on a line that opens and closes with `|`.
    private static func tablePipeRanges(in text: String) -> [NSRange] {
        let ns = text as NSString
        var ranges: [NSRange] = []
        LineHelpers.enumerateLines(in: text) { line in
            let trimmed = line.content.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("|"), trimmed.hasSuffix("|"), trimmed.count >= 2 else { return }
            var index = line.contentRange.location
            let end = NSMaxRange(line.contentRange)
            while index < end {
                if ns.character(atUTF16Offset: index) == "|",
                   index == line.contentRange.location || ns.character(atUTF16Offset: index - 1) != "\\" {
                    ranges.append(NSRange(location: index, length: 1))
                }
                index += 1
            }
        }
        return ranges
    }

    private static func inlineCodeRanges(in text: String) -> [NSRange] {
        let ns = text as NSString
        guard let regex = try? NSRegularExpression(pattern: #"`[^`\n]+`"#) else { return [] }
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map(\.range)
    }

    /// Closed `<!-- -->` ranges. Comments inside a fenced code body stay code.
    private static func htmlCommentRanges(in text: String, fenceBodies: [NSRange]) -> [NSRange] {
        let ns = text as NSString
        guard let regex = try? NSRegularExpression(pattern: #"<!--[\s\S]*?-->"#) else { return [] }
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            let range = match.range
            let inFence = fenceBodies.contains { NSIntersectionRange($0, range).length > 0 }
            return inFence ? nil : range
        }
    }

    /// Pieces of `range` that do not overlap `cuts`.
    private static func subtracting(_ cuts: [NSRange], from range: NSRange) -> [NSRange] {
        var pieces = [range]
        for cut in cuts {
            pieces = pieces.flatMap { piece -> [NSRange] in
                let overlap = NSIntersectionRange(piece, cut)
                guard overlap.length > 0 else { return [piece] }
                var kept: [NSRange] = []
                if overlap.location > piece.location {
                    kept.append(NSRange(location: piece.location, length: overlap.location - piece.location))
                }
                let end = NSMaxRange(overlap)
                let pieceEnd = NSMaxRange(piece)
                if end < pieceEnd {
                    kept.append(NSRange(location: end, length: pieceEnd - end))
                }
                return kept
            }
        }
        return pieces
    }

    private struct FenceRanges {
        var lines: [NSRange]
        var body: [NSRange]
    }

    private static func matchedFenceRanges(in text: String) -> FenceRanges {
        let ns = text as NSString
        var lines: [NSRange] = []
        var body: [NSRange] = []
        var pos = 0
        var openMarker: String?

        while pos < ns.length {
            let info = LineHelpers.line(in: text, containing: pos)
            if let fence = LineHelpers.isFenceLine(info.content) {
                let marker = String(fence.marker.prefix(1))
                if openMarker == nil {
                    openMarker = marker
                    lines.append(info.contentRange)
                } else if fence.marker.hasPrefix(openMarker!) {
                    lines.append(info.contentRange)
                    openMarker = nil
                } else {
                    body.append(info.contentRange)
                }
            } else if openMarker != nil {
                body.append(info.contentRange)
            }
            let next = NSMaxRange(info.range)
            if next <= pos { break }
            pos = next
        }
        return FenceRanges(lines: lines, body: body)
    }
}

/// Applies Markdown syntax colors and light emphasis styling.
///
/// Colors / faux-bold / italic use layout-manager temporary attributes. Heading
/// sizes and monospaced code need real fonts (temporary `.font` does not affect
/// layout). Those runs are written into text storage with undo disabled, always
/// re-based from `presentationBaseFont` so a plain-text NSTextView does not adopt
/// an H1 or a code face as the document font when the caret sits there.
@MainActor
public final class MarkdownSyntaxHighlighter {
    public struct Colors: Sendable, Equatable {
        public var heading: NSColor
        public var emphasis: NSColor
        /// Marker color for `**` / `_` spans. Inner bold text uses `bold`.
        public var bold: NSColor
        /// Inner italic text. Emphasis markers on that span still use `emphasis`.
        public var italic: NSColor
        public var code: NSColor
        public var link: NSColor
        public var quote: NSColor
        public var list: NSColor
        public var fence: NSColor
        /// HTML comments, markers and text. Defaults to a light gray.
        public var comment: NSColor
        /// `~~struck~~` markers and text.
        public var strikethrough: NSColor
        /// `==highlight==` markers and text.
        public var highlight: NSColor
        /// `[[wiki link]]` brackets and title.
        public var wiki: NSColor
        /// A thematic break.
        public var rule: NSColor
        /// Table-row pipes.
        public var table: NSColor
        /// `{++addition++}` and the new side of a CriticMarkup substitution.
        public var addition: NSColor

        public static let `default` = Colors(
            heading: .systemBlue,
            emphasis: .systemPurple,
            code: .systemPink,
            link: .systemTeal,
            quote: .systemGray,
            list: .systemOrange,
            fence: .systemBrown
        )

        public init(
            heading: NSColor,
            emphasis: NSColor,
            code: NSColor,
            link: NSColor,
            quote: NSColor,
            list: NSColor,
            fence: NSColor,
            bold: NSColor? = nil,
            italic: NSColor? = nil,
            comment: NSColor? = nil,
            strikethrough: NSColor? = nil,
            highlight: NSColor? = nil,
            wiki: NSColor? = nil,
            rule: NSColor? = nil,
            table: NSColor? = nil,
            addition: NSColor? = nil
        ) {
            self.heading = heading
            self.emphasis = emphasis
            self.bold = bold ?? emphasis
            self.italic = italic ?? emphasis
            self.code = code
            self.link = link
            self.quote = quote
            self.list = list
            self.fence = fence
            self.comment = comment ?? .tertiaryLabelColor
            self.strikethrough = strikethrough ?? .secondaryLabelColor
            self.highlight = highlight ?? .systemYellow
            self.wiki = wiki ?? .systemIndigo
            self.rule = rule ?? .tertiaryLabelColor
            self.table = table ?? .secondaryLabelColor
            self.addition = addition ?? .systemGreen
        }
    }

    public var colors: Colors = .default

    /// Host theme face. When set, heading scales and plain runs use this instead
    /// of `textView.font` (which tracks the caret and may already be an H1 size).
    public var presentationBaseFont: NSFont?

    /// When true (default), ATX headings use a larger face than the base font.
    public var scaleHeadingFonts: Bool = true

    /// When true (default), a detected table is drawn in the monospaced code face.
    public var monospaceTables: Bool = true

    public func clear(in textView: NSTextView) {
        guard let layoutManager = textView.layoutManager else { return }
        let full = NSRange(location: 0, length: (textView.string as NSString).length)
        removeTemporaryStyle(from: layoutManager, range: full)
        restorePlainFont(in: textView, fullRange: full)
    }

    public func refresh(in textView: NSTextView, enabled: Bool, limit: Int) {
        guard enabled, let layoutManager = textView.layoutManager else {
            clear(in: textView)
            return
        }
        let text = textView.string
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        removeTemporaryStyle(from: layoutManager, range: full)
        guard ns.length > 0, ns.length <= limit else {
            // Too long to paint: drop presentation fonts so a stale heading size
            // cannot keep a shorter layout than the plain text.
            restorePlainFont(in: textView, fullRange: full)
            return
        }

        var spans = MarkdownSyntaxSpans.spans(in: text)
        if !monospaceTables {
            spans.removeAll { span in
                if case .tableRow = span.kind { return true }
                return false
            }
        }
        let base = resolvedBaseFont(for: textView)

        for span in spans {
            if let color = color(for: span.kind) {
                layoutManager.addTemporaryAttribute(
                    .foregroundColor,
                    value: color,
                    forCharacterRange: span.range
                )
            }
            switch span.kind {
            case .bold, .heading:
                layoutManager.addTemporaryAttribute(
                    .strokeWidth,
                    value: -3.5,
                    forCharacterRange: span.range
                )
            case .italic:
                layoutManager.addTemporaryAttribute(
                    .obliqueness,
                    value: 0.18,
                    forCharacterRange: span.range
                )
            case .criticDeletion:
                layoutManager.addTemporaryAttribute(
                    .strikethroughStyle,
                    value: NSUnderlineStyle.single.rawValue,
                    forCharacterRange: span.range
                )
            default:
                break
            }
        }

        if scaleHeadingFonts || spans.contains(where: Self.usesCodeFont) {
            // Plain-text NSTextViews use one document font and ignore size runs.
            if !textView.isRichText {
                textView.isRichText = true
                textView.importsGraphics = false
                textView.usesFontPanel = false
            }
        }
        // Rewrite a font run only when it differs. Assigning the base font to the
        // whole storage, then putting heading sizes back, lays the document out
        // twice per keystroke. Headings shrink and grow, the text view changes
        // height, and a caret at the bottom of the page jumps with it.
        syncPresentationFonts(in: textView, fullRange: full, base: base, spans: spans)
    }

    private func color(for kind: MarkdownSyntaxSpans.Kind) -> NSColor? {
        switch kind {
        case .heading: return colors.heading
        case .quote: return colors.quote
        case .list: return colors.list
        case .code: return colors.code
        case .emphasis: return colors.emphasis
        case .bold: return colors.bold
        case .italic: return colors.italic
        case .link: return colors.link
        case .fence: return colors.fence
        case .comment: return colors.comment
        case .strikethrough: return colors.strikethrough
        case .highlight: return colors.highlight
        case .wikiLink: return colors.wiki
        case .thematicBreak: return colors.rule
        case .table: return colors.table
        case .tableRow: return nil
        case .criticAddition: return colors.addition
        case .criticDeletion: return colors.strikethrough
        }
    }

    private func removeTemporaryStyle(from layoutManager: NSLayoutManager, range: NSRange) {
        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
        layoutManager.removeTemporaryAttribute(.obliqueness, forCharacterRange: range)
        layoutManager.removeTemporaryAttribute(.strokeWidth, forCharacterRange: range)
        layoutManager.removeTemporaryAttribute(.strikethroughStyle, forCharacterRange: range)
    }

    private func restorePlainFont(in textView: NSTextView, fullRange: NSRange) {
        guard fullRange.length > 0, let storage = textView.textStorage else { return }
        let plain = resolvedBaseFont(for: textView)
        let undo = textView.undoManager
        undo?.disableUndoRegistration()
        storage.beginEditing()
        storage.addAttribute(.font, value: plain, range: fullRange)
        storage.removeAttribute(.obliqueness, range: fullRange)
        storage.removeAttribute(.strokeWidth, range: fullRange)
        storage.endEditing()
        undo?.enableUndoRegistration()
        var typing = textView.typingAttributes
        typing[.font] = plain
        textView.typingAttributes = typing
        textView.font = plain
    }

    private struct FontRun {
        var range: NSRange
        var font: NSFont
    }

    /// Final font for every character: base, then heading sizes, then code faces.
    private func presentationFontRuns(
        fullRange: NSRange,
        base: NSFont,
        spans: [MarkdownSyntaxSpans.Span]
    ) -> [FontRun] {
        var runs = [FontRun(range: fullRange, font: base)]
        if scaleHeadingFonts {
            for span in spans {
                guard case .heading(let level) = span.kind else { continue }
                let size = base.pointSize * Self.headingScale(level)
                let font = NSFontManager.shared.convert(base, toSize: size)
                overlay(font: font, range: span.range, on: &runs)
            }
        }
        for span in spans where Self.usesCodeFont(span) {
            let size = runs.first(where: { NSLocationInRange(span.range.location, $0.range) })?.font.pointSize
                ?? base.pointSize
            overlay(font: Self.codeFont(matching: base, size: size), range: span.range, on: &runs)
        }
        return runs
    }

    private func overlay(font: NSFont, range: NSRange, on runs: inout [FontRun]) {
        guard range.length > 0 else { return }
        var next: [FontRun] = []
        next.reserveCapacity(runs.count + 2)
        for run in runs {
            let overlap = NSIntersectionRange(run.range, range)
            if overlap.length == 0 {
                next.append(run)
                continue
            }
            let runEnd = NSMaxRange(run.range)
            if overlap.location > run.range.location {
                next.append(FontRun(
                    range: NSRange(location: run.range.location, length: overlap.location - run.range.location),
                    font: run.font
                ))
            }
            next.append(FontRun(range: overlap, font: font))
            let overlapEnd = NSMaxRange(overlap)
            if overlapEnd < runEnd {
                next.append(FontRun(
                    range: NSRange(location: overlapEnd, length: runEnd - overlapEnd),
                    font: run.font
                ))
            }
        }
        runs = next
    }

    private static func fontsMatch(_ current: NSFont?, _ desired: NSFont) -> Bool {
        guard let current else { return false }
        return current.fontName == desired.fontName
            && abs(current.pointSize - desired.pointSize) < 0.01
    }

    /// Faces for one attribute run. Characters the body face cannot draw stay
    /// on Apple Symbols, then Apple Color Emoji. Writing the body face back
    /// over those characters drops the glyph: the layout manager had already
    /// substituted a fallback, and the body face has no outline to draw.
    private static func fontPieces(
        in text: String,
        range: NSRange,
        desired: NSFont,
        current: NSFont?,
        symbols: NSFont?,
        emoji: NSFont?
    ) -> [(NSRange, NSFont)] {
        guard range.length > 0 else { return [] }
        let substring = (text as NSString).substring(with: range)
        let desiredSet = desired.coveredCharacterSet
        var pieces: [(NSRange, NSFont)] = []
        var utf16 = 0
        var runStart = 0
        var runFont: NSFont?
        var previous: NSFont?

        func flush(through end: Int) {
            guard let runFont, end > runStart else { return }
            pieces.append((
                NSRange(location: range.location + runStart, length: end - runStart),
                runFont
            ))
        }

        for scalar in substring.unicodeScalars {
            let chosen = font(
                for: scalar,
                desired: desired,
                desiredSet: desiredSet,
                current: current,
                symbols: symbols,
                emoji: emoji,
                previous: previous
            )
            if let runFont, !fontsMatch(runFont, chosen) {
                flush(through: utf16)
                runStart = utf16
            }
            runFont = chosen
            previous = chosen
            utf16 += scalar.utf16.count
        }
        flush(through: utf16)
        return pieces
    }

    /// A variation selector or join control has to stay on the same face as
    /// the character it modifies, or the pair splits and the glyph disappears.
    private static func font(
        for scalar: Unicode.Scalar,
        desired: NSFont,
        desiredSet: CharacterSet,
        current: NSFont?,
        symbols: NSFont?,
        emoji: NSFont?,
        previous: NSFont?
    ) -> NSFont {
        if let previous, sticksWithPrevious(scalar) {
            return previous
        }
        if desiredSet.contains(scalar) {
            return desired
        }
        if let symbols, symbols.coveredCharacterSet.contains(scalar) {
            return symbols
        }
        if let emoji, emoji.coveredCharacterSet.contains(scalar) {
            return emoji
        }
        if let current, current.coveredCharacterSet.contains(scalar) {
            return current
        }
        return desired
    }

    private static func sticksWithPrevious(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value == 0xFE0E
            || scalar.value == 0xFE0F
            || scalar.value == 0x200D
            || scalar.properties.canonicalCombiningClass != .notReordered
    }

    private struct SizedFontCache {
        let name: String
        var fonts: [CGFloat: NSFont] = [:]

        mutating func font(ofSize size: CGFloat) -> NSFont? {
            if let font = fonts[size] { return font }
            guard let font = NSFont(name: name, size: size) else { return nil }
            fonts[size] = font
            return font
        }
    }

    /// Applies heading and code faces, and puts every other run back on `base`.
    /// Does nothing to the storage when those faces are already in place, and
    /// never assigns `textView.font` (that wipes every run back to one size).
    private func syncPresentationFonts(
        in textView: NSTextView,
        fullRange: NSRange,
        base: NSFont,
        spans: [MarkdownSyntaxSpans.Span]
    ) {
        applyTypingFont(in: textView, base: base)
        guard fullRange.length > 0, let storage = textView.textStorage else { return }

        let runs = presentationFontRuns(fullRange: fullRange, base: base, spans: spans)
        var symbols = SizedFontCache(name: "Apple Symbols")
        var emoji = SizedFontCache(name: "Apple Color Emoji")
        var fontEdits: [(NSRange, NSFont)] = []
        for run in runs where run.range.length > 0 && NSMaxRange(run.range) <= storage.length {
            let symbolFont = symbols.font(ofSize: run.font.pointSize)
            let emojiFont = emoji.font(ofSize: run.font.pointSize)
            storage.enumerateAttribute(.font, in: run.range, options: []) { value, subrange, _ in
                let current = value as? NSFont
                let pieces = Self.fontPieces(
                    in: storage.string,
                    range: subrange,
                    desired: run.font,
                    current: current,
                    symbols: symbolFont,
                    emoji: emojiFont
                )
                for (pieceRange, pieceFont) in pieces where !Self.fontsMatch(current, pieceFont) {
                    fontEdits.append((pieceRange, pieceFont))
                }
            }
        }
        var clears: [(NSAttributedString.Key, NSRange)] = []
        for key in [NSAttributedString.Key.obliqueness, NSAttributedString.Key.strokeWidth] {
            storage.enumerateAttribute(key, in: fullRange, options: []) { value, subrange, _ in
                if value != nil {
                    clears.append((key, subrange))
                }
            }
        }
        guard !fontEdits.isEmpty || !clears.isEmpty else { return }

        let undo = textView.undoManager
        undo?.disableUndoRegistration()
        storage.beginEditing()
        for (range, font) in fontEdits {
            storage.addAttribute(.font, value: font, range: range)
        }
        for (key, range) in clears {
            storage.removeAttribute(key, range: range)
        }
        storage.endEditing()
        undo?.enableUndoRegistration()

        guard !fontEdits.isEmpty, let layoutManager = textView.layoutManager else { return }
        for (range, _) in fontEdits {
            // The attribute edit does not drop the glyph cache, and
            // invalidateLayout treats those glyphs as still valid. A New York
            // glyph id drawn with the monospaced face is a different letter,
            // so a table row turns into the wrong shapes until a later edit
            // happens to rebuild the cache.
            layoutManager.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
            layoutManager.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
            layoutManager.invalidateDisplay(forCharacterRange: range)
        }
    }

    /// Inline code, fenced bodies, and the fence lines themselves.
    private static func usesCodeFont(_ span: MarkdownSyntaxSpans.Span) -> Bool {
        switch span.kind {
        case .code, .fence:
            return true
        case .heading, .quote, .list, .emphasis, .bold, .italic, .link, .comment,
             .strikethrough, .highlight, .wikiLink, .thematicBreak, .table,
             .criticAddition, .criticDeletion:
            return false
        case .tableRow:
            return true
        }
    }

    /// Sets the font of the next inserted character. Inside inline code or a
    /// fence this is the code face, so the glyph is chosen from that face
    /// instead of the body face. Elsewhere it stays on `base`. Does not assign
    /// `textView.font`.
    func applyTypingFont(in textView: NSTextView, base: NSFont? = nil) {
        let face = base ?? resolvedBaseFont(for: textView)
        let length = (textView.string as NSString).length
        let location = min(max(0, textView.selectedRange().location), length)
        var typing = textView.typingAttributes
        typing[.font] = typingFont(at: location, in: textView.string, base: face)
        textView.typingAttributes = typing
    }

    /// Code face while the caret is in inline code, a fence, or a detected table.
    /// A caret on the line's newline counts, so the next character is not drawn
    /// in the body face and then corrected. A caret on the boundary before or
    /// after inline code stays on the body face.
    private func typingFont(at location: Int, in text: String, base: NSFont) -> NSFont {
        let code = Self.insertionIsCode(at: location, in: text)
        let table = monospaceTables && Self.insertionIsTable(at: location, in: text)
        guard code || table else { return base }
        return Self.codeFont(matching: base, size: base.pointSize)
    }

    /// True when `location` sits on a detected table row, including its newline,
    /// and at the end of a table that has no trailing newline.
    private static func insertionIsTable(at location: Int, in text: String) -> Bool {
        let length = (text as NSString).length
        guard location >= 0, location <= length else { return false }
        for line in MarkdownSyntaxSpans.tableLines(in: text) {
            if NSLocationInRange(location, line.range) { return true }
            if location == length, location == NSMaxRange(line.range) { return true }
        }
        return false
    }

    private static func insertionIsCode(at location: Int, in text: String) -> Bool {
        let ns = text as NSString
        let length = ns.length
        guard location >= 0, location <= length else { return false }

        if let regex = try? NSRegularExpression(pattern: #"`[^`\n]+`"#) {
            for match in regex.matches(in: text, range: NSRange(location: 0, length: length)) {
                if location > match.range.location, location < NSMaxRange(match.range) {
                    return true
                }
            }
        }

        var inFence = false
        var fenceCharacter: Character?
        var matched = false
        LineHelpers.enumerateLines(in: text) { line in
            let onFenceLine: Bool
            if let fence = LineHelpers.isFenceLine(line.content) {
                let marker = fence.marker.first
                if !inFence {
                    inFence = true
                    fenceCharacter = marker
                    onFenceLine = true
                } else if marker == fenceCharacter {
                    onFenceLine = true
                    inFence = false
                    fenceCharacter = nil
                } else {
                    onFenceLine = true
                }
            } else {
                onFenceLine = inFence
            }
            if onFenceLine, NSLocationInRange(location, line.range) {
                matched = true
            }
            // After Return, the caret sits past the trailing newline while the
            // fence is still open. That position is not inside the line range.
            if onFenceLine, inFence, location == length, location == NSMaxRange(line.range) {
                matched = true
            }
        }
        return matched
    }

    /// Monospaced face at `size`. A base that is already monospaced keeps its family.
    private static func codeFont(matching base: NSFont, size: CGFloat) -> NSFont {
        if base.fontDescriptor.symbolicTraits.contains(.monoSpace) {
            return NSFontManager.shared.convert(base, toSize: size)
        }
        return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    /// Relative sizes for ATX levels 1…6.
    private static func headingScale(_ level: Int) -> CGFloat {
        switch level {
        case 1: return 1.75
        case 2: return 1.45
        case 3: return 1.28
        case 4: return 1.15
        case 5: return 1.08
        default: return 1.04
        }
    }

    private func resolvedBaseFont(for textView: NSTextView) -> NSFont {
        let fallback = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let source = presentationBaseFont ?? textView.font ?? fallback
        let manager = NSFontManager.shared
        var plain = manager.convert(source, toNotHaveTrait: [.boldFontMask, .italicFontMask])
        if plain.fontDescriptor.symbolicTraits.contains(.bold) {
            plain = NSFont(descriptor: source.fontDescriptor, size: source.pointSize) ?? fallback
        }
        return plain
    }
}
