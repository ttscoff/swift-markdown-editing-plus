import AppKit

/// Applies temporary Markdown syntax attributes via the layout manager.
@MainActor
public final class MarkdownSyntaxHighlighter {
    public struct Colors: Sendable {
        public var heading: NSColor
        public var emphasis: NSColor
        public var code: NSColor
        public var link: NSColor
        public var quote: NSColor
        public var list: NSColor
        public var fence: NSColor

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
            fence: NSColor
        ) {
            self.heading = heading
            self.emphasis = emphasis
            self.code = code
            self.link = link
            self.quote = quote
            self.list = list
            self.fence = fence
        }
    }

    public var colors: Colors = .default

    public func clear(in textView: NSTextView) {
        guard let layoutManager = textView.layoutManager else { return }
        let full = NSRange(location: 0, length: (textView.string as NSString).length)
        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: full)
    }

    public func refresh(in textView: NSTextView, enabled: Bool, limit: Int) {
        guard enabled, let layoutManager = textView.layoutManager else {
            clear(in: textView)
            return
        }
        let text = textView.string
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: full)
        guard ns.length > 0, ns.length <= limit else { return }

        apply(pattern: #"^#{1,6}\s.*$"#, color: colors.heading, options: .anchorsMatchLines, in: text, layoutManager: layoutManager)
        apply(pattern: #"^>\s?.*$"#, color: colors.quote, options: .anchorsMatchLines, in: text, layoutManager: layoutManager)
        apply(pattern: #"^\s*([-*+]|\d+[.)])\s+"#, color: colors.list, options: .anchorsMatchLines, in: text, layoutManager: layoutManager)
        apply(pattern: #"`[^`]+`"#, color: colors.code, options: [], in: text, layoutManager: layoutManager)
        apply(pattern: #"\*\*[^*\n]+\*\*|__[^_\n]+__"#, color: colors.emphasis, options: [], in: text, layoutManager: layoutManager)
        apply(pattern: #"\*[^*\n]+\*|_[^_\n]+_"#, color: colors.emphasis, options: [], in: text, layoutManager: layoutManager)
        apply(pattern: #"\[([^\]]+)\]\(([^)]+)\)|\[([^\]]+)\]\[([^\]]*)\]"#, color: colors.link, options: [], in: text, layoutManager: layoutManager)
        apply(pattern: #"^(`{3,}|~{3,}).*$"#, color: colors.fence, options: .anchorsMatchLines, in: text, layoutManager: layoutManager)

        // Fenced blocks body
        var inFence = false
        var pos = 0
        while pos < ns.length {
            let line = LineHelpers.line(in: text, containing: pos)
            if LineHelpers.isFenceLine(line.content) != nil {
                inFence.toggle()
                layoutManager.addTemporaryAttribute(
                    .foregroundColor,
                    value: colors.fence,
                    forCharacterRange: line.contentRange
                )
            } else if inFence {
                layoutManager.addTemporaryAttribute(
                    .foregroundColor,
                    value: colors.code,
                    forCharacterRange: line.contentRange
                )
            }
            let next = NSMaxRange(line.range)
            if next <= pos { break }
            pos = next
        }
    }

    private func apply(
        pattern: String,
        color: NSColor,
        options: NSRegularExpression.Options,
        in text: String,
        layoutManager: NSLayoutManager
    ) {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return }
        let ns = text as NSString
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            layoutManager.addTemporaryAttribute(
                .foregroundColor,
                value: color,
                forCharacterRange: match.range
            )
        }
    }
}
