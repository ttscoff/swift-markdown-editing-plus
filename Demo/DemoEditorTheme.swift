import AppKit
import MarkdownEditing

/// Demo-only editor appearances — shows hosts how to theme an `NSTextView`
/// that uses MarkdownEditing (font, colors, line height). The library reads
/// `textView.font` for emphasis styling and does not own chrome.
enum DemoEditorTheme: String, CaseIterable, Identifiable {
    case paper
    case mono
    case modern

    var id: String { rawValue }

    var label: String {
        switch self {
        case .paper: return "Paper"
        case .mono: return "Mono"
        case .modern: return "Modern"
        }
    }

    var detail: String {
        switch self {
        case .paper: return "Light page, New York 17, gray headings. Choosing Paper also selects the Paper syntax theme and paragraph focus."
        case .mono: return "White, black SF Mono"
        case .modern: return "White, Avenir Next"
        }
    }

    /// Apply chrome + typography to the scroll view and text view.
    @MainActor
    func apply(to textView: NSTextView, scrollView: NSScrollView?) {
        let appearance = resolvedAppearance()
        scrollView?.backgroundColor = appearance.background
        scrollView?.drawsBackground = true

        textView.backgroundColor = appearance.background
        textView.drawsBackground = true
        textView.textColor = appearance.text
        textView.insertionPointColor = appearance.text
        textView.font = appearance.font
        textView.selectedTextAttributes = [
            .backgroundColor: appearance.selection
        ]

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = appearance.lineHeightMultiple
        textView.defaultParagraphStyle = paragraph

        var typing = textView.typingAttributes
        typing[.font] = appearance.font
        typing[.foregroundColor] = appearance.text
        typing[.paragraphStyle] = paragraph
        textView.typingAttributes = typing

        // Keep existing runs on the theme face (plain-text views still store a font).
        if let storage = textView.textStorage, storage.length > 0 {
            let full = NSRange(location: 0, length: storage.length)
            let undo = textView.undoManager
            undo?.disableUndoRegistration()
            storage.addAttribute(.font, value: appearance.font, range: full)
            storage.addAttribute(.foregroundColor, value: appearance.text, range: full)
            storage.addAttribute(.paragraphStyle, value: paragraph, range: full)
            undo?.enableUndoRegistration()
        }

        textView.needsDisplay = true
        scrollView?.needsDisplay = true

        // Pin the highlighter’s base face to the theme font (not the caret’s run).
        if let markdownView = textView as? MarkdownTextView {
            markdownView.markdownController.presentationBaseFont = appearance.font
            markdownView.markdownController.focusDimColor = appearance.focusDim
        }
    }

    /// Side margins for a centered measure. Other themes keep a small inset.
    func textContainerInset(contentWidth: CGFloat) -> NSSize {
        switch self {
        case .paper:
            let measure: CGFloat = 680
            let side = max(64, floor((contentWidth - measure) / 2))
            return NSSize(width: side, height: 48)
        case .mono, .modern:
            return NSSize(width: 18, height: 16)
        }
    }

    /// Applies that inset. Typewriter mode keeps the width and its own vertical padding.
    ///
    /// The width is the scroll view’s own bounds, not `contentSize`. `contentSize`
    /// narrows when the vertical scroller appears. Paper would then shrink the
    /// side inset, reflow the column, and change the document height, which shows
    /// or hides the scroller again. That loop is the jitter at the end of a page.
    @MainActor
    func applyMeasure(to textView: NSTextView, scrollView: NSScrollView) {
        let width = scrollView.bounds.width
        guard width > 1 else { return }
        let inset = textContainerInset(contentWidth: width)
        let current = textView.textContainerInset
        let typewriter = (textView as? MarkdownTextView)?.markdownController.typewriterMode != .off
        let next: NSSize
        if typewriter {
            guard abs(current.width - inset.width) > 0.5 else { return }
            next = NSSize(width: inset.width, height: current.height)
        } else {
            guard abs(current.width - inset.width) > 0.5
                    || abs(current.height - inset.height) > 0.5 else { return }
            next = inset
        }
        textView.textContainerInset = next
        (textView as? MarkdownTextView)?.markdownController.noteHostTextContainerInset()
    }

    private struct Appearance {
        var font: NSFont
        var background: NSColor
        var text: NSColor
        var selection: NSColor
        var focusDim: NSColor
        var lineHeightMultiple: CGFloat
    }

    @MainActor
    private func resolvedAppearance() -> Appearance {
        switch self {
        case .paper:
            let size: CGFloat = 17
            let font = Self.serifFont(size: size)
            return Appearance(
                font: font,
                background: NSColor(srgbRed: 247 / 255, green: 247 / 255, blue: 247 / 255, alpha: 1),
                text: NSColor(srgbRed: 31 / 255, green: 36 / 255, blue: 42 / 255, alpha: 1),
                selection: NSColor(srgbRed: 227 / 255, green: 227 / 255, blue: 224 / 255, alpha: 1),
                focusDim: NSColor(srgbRed: 181 / 255, green: 182 / 255, blue: 183 / 255, alpha: 1),
                lineHeightMultiple: 1.62
            )
        case .mono:
            return Appearance(
                font: NSFont.monospacedSystemFont(ofSize: 14, weight: .regular),
                background: .white,
                text: .black,
                selection: .selectedTextBackgroundColor,
                focusDim: FocusModeHighlighter.standardDimColor,
                lineHeightMultiple: 1.15
            )
        case .modern:
            let size: CGFloat = 15
            let font = Self.cascading(
                NSFont(name: "Avenir Next", size: size)
                    ?? NSFont(name: "Avenir", size: size)
                    ?? NSFont.systemFont(ofSize: size)
            )
            return Appearance(
                font: font,
                background: .white,
                text: NSColor(calibratedRed: 0.12, green: 0.12, blue: 0.14, alpha: 1),
                selection: .selectedTextBackgroundColor,
                focusDim: FocusModeHighlighter.standardDimColor,
                lineHeightMultiple: 1.25
            )
        }
    }

    private static func serifFont(size: CGFloat) -> NSFont {
        let base: NSFont
        if let serif = NSFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif),
           let resolved = NSFont(descriptor: serif, size: size) {
            base = resolved
        } else {
            base = NSFont(name: "Georgia", size: size) ?? NSFont.systemFont(ofSize: size)
        }
        return cascading(base)
    }

    /// New York and Avenir do not contain the Mac keyboard symbols or color
    /// emoji, and they have no cascade of their own. Without one, the layout
    /// manager substitutes a mincho face whose outlines for those characters
    /// are blank or the wrong shape. Apple Symbols then Apple Color Emoji
    /// draw them while the attribute stays the theme face.
    private static func cascading(_ font: NSFont) -> NSFont {
        let fallbacks = ["Apple Symbols", "Apple Color Emoji"].map {
            NSFontDescriptor(fontAttributes: [.name: $0])
        }
        let descriptor = font.fontDescriptor.addingAttributes([.cascadeList: fallbacks])
        return NSFont(descriptor: descriptor, size: font.pointSize) ?? font
    }
}
