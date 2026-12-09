import AppKit
import MarkdownEditing

/// Demo-only editor appearances — shows hosts how to theme an `NSTextView`
/// that uses MarkdownEditing (font, colors, line height). The library reads
/// `textView.font` for emphasis styling and does not own chrome.
enum DemoEditorTheme: String, CaseIterable, Identifiable {
    case paper
    case mono
    case modern
    case hearth

    var id: String { rawValue }

    var label: String {
        switch self {
        case .paper: return "Paper"
        case .mono: return "Mono"
        case .modern: return "Modern"
        case .hearth: return "Hearth"
        }
    }

    var detail: String {
        switch self {
        case .paper: return "Warm paper, New York / Georgia, 1.5 line height"
        case .mono: return "White, black SF Mono"
        case .modern: return "White, Avenir Next"
        case .hearth: return "Cream #f5dfbb page, brown #562c2c text. Pair with the Hearth syntax theme."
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
        }
    }

    private struct Appearance {
        var font: NSFont
        var background: NSColor
        var text: NSColor
        var lineHeightMultiple: CGFloat
    }

    private func resolvedAppearance() -> Appearance {
        switch self {
        case .paper:
            let size: CGFloat = 16
            let font: NSFont
            if let serif = NSFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif),
               let resolved = NSFont(descriptor: serif, size: size) {
                font = resolved
            } else {
                font = NSFont(name: "Georgia", size: size) ?? NSFont.systemFont(ofSize: size)
            }
            return Appearance(
                font: font,
                background: NSColor(calibratedRed: 0.97, green: 0.95, blue: 0.90, alpha: 1),
                text: NSColor(calibratedRed: 0.18, green: 0.16, blue: 0.14, alpha: 1),
                lineHeightMultiple: 1.5
            )
        case .mono:
            return Appearance(
                font: NSFont.monospacedSystemFont(ofSize: 14, weight: .regular),
                background: .white,
                text: .black,
                lineHeightMultiple: 1.15
            )
        case .modern:
            let size: CGFloat = 15
            let font =
                NSFont(name: "Avenir Next", size: size)
                ?? NSFont(name: "Avenir", size: size)
                ?? NSFont.systemFont(ofSize: size)
            return Appearance(
                font: font,
                background: .white,
                text: NSColor(calibratedRed: 0.12, green: 0.12, blue: 0.14, alpha: 1),
                lineHeightMultiple: 1.25
            )
        case .hearth:
            let size: CGFloat = 16
            let font: NSFont
            if let serif = NSFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif),
               let resolved = NSFont(descriptor: serif, size: size) {
                font = resolved
            } else {
                font = NSFont(name: "Georgia", size: size) ?? NSFont.systemFont(ofSize: size)
            }
            return Appearance(
                font: font,
                background: NSColor(srgbRed: 0xF5 / 255, green: 0xDF / 255, blue: 0xBB / 255, alpha: 1),
                text: NSColor(srgbRed: 0x56 / 255, green: 0x2C / 255, blue: 0x2C / 255, alpha: 1),
                lineHeightMultiple: 1.45
            )
        }
    }
}
