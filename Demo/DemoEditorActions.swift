import AppKit
import MarkdownEditing

/// Locates the demo's `MarkdownTextView` and runs magic-link actions.
@MainActor
enum DemoEditorActions {
    static func magicReference() {
        run(.reference)
    }

    static func magicFootnote() {
        run(.footnote)
    }

    static func insertHTMLComment() {
        guard let textView = focusedMarkdownTextView() else {
            NSSound.beep()
            return
        }
        textView.window?.makeKeyAndOrderFront(nil)
        textView.window?.makeFirstResponder(textView)
        if !textView.markdownController.handleCommand(#selector(MarkdownTextView.markdownInsertHTMLComment(_:))) {
            NSSound.beep()
        }
    }

    static func criticMarkup(_ selector: Selector) {
        guard let textView = focusedMarkdownTextView() else {
            NSSound.beep()
            return
        }
        textView.window?.makeKeyAndOrderFront(nil)
        textView.window?.makeFirstResponder(textView)
        if !textView.markdownController.handleCommand(selector) {
            NSSound.beep()
        }
    }

    static func splitIntoLines() {
        guard let textView = focusedMarkdownTextView() else {
            NSSound.beep()
            return
        }
        textView.window?.makeKeyAndOrderFront(nil)
        textView.window?.makeFirstResponder(textView)
        if !textView.markdownController.splitSelectionIntoLines() {
            NSSound.beep()
        }
    }

    private enum Kind { case reference, footnote }

    private static func run(_ kind: Kind) {
        guard let textView = focusedMarkdownTextView() else {
            NSSound.beep()
            return
        }
        textView.window?.makeKeyAndOrderFront(nil)
        textView.window?.makeFirstResponder(textView)

        // Ensure magic features are on even if config was reset.
        textView.markdownConfiguration.set(.magicReferenceLink, enabled: true)
        textView.markdownConfiguration.set(.magicFootnote, enabled: true)

        let selector: Selector = kind == .reference
            ? #selector(MarkdownTextView.markdownMagicReference(_:))
            : #selector(MarkdownTextView.markdownMagicFootnote(_:))
        let handled = textView.markdownController.handleCommand(selector)
        if !handled {
            NSSound.beep()
        }
    }

    static func focusedMarkdownTextView() -> MarkdownTextView? {
        if let registered = DemoDocument.activeEditor {
            return registered
        }
        if let fromResponder = findMarkdownTextView(startingAt: NSApp.keyWindow?.firstResponder) {
            return fromResponder
        }
        for window in NSApp.windows {
            if let found = findMarkdownTextView(in: window.contentView) {
                return found
            }
        }
        return nil
    }

    private static func findMarkdownTextView(startingAt responder: NSResponder?) -> MarkdownTextView? {
        var current = responder
        while let node = current {
            if let textView = node as? MarkdownTextView {
                return textView
            }
            current = node.nextResponder
        }
        return nil
    }

    private static func findMarkdownTextView(in root: NSView?) -> MarkdownTextView? {
        guard let root else { return nil }
        if let textView = root as? MarkdownTextView {
            return textView
        }
        if let scroll = root as? NSScrollView, let textView = scroll.documentView as? MarkdownTextView {
            return textView
        }
        for child in root.subviews {
            if let found = findMarkdownTextView(in: child) {
                return found
            }
        }
        return nil
    }
}
