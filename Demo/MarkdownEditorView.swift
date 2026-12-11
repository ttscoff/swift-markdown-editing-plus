import AppKit
import MarkdownEditing
import SwiftUI

struct MarkdownEditorView: NSViewRepresentable {
    @ObservedObject var document: DemoDocument
    @ObservedObject private var preferences = DemoPreferences.shared

    func makeCoordinator() -> Coordinator {
        Coordinator(document: document)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = EditorScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true

        let textView = MarkdownTextView(frame: .zero)
        textView.setAccessibilityElement(true)
        textView.setAccessibilityRole(.textArea)
        textView.setAccessibilityIdentifier("MarkdownEditor")
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = NSView.AutoresizingMask.width
        textView.textContainer?.containerSize = NSSize(
            width: scrollView.contentSize.width,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 18, height: 16)
        textView.allowsUndo = true
        // Heading size scaling needs multiple fonts in the layout. Keep it
        // “plain-feeling”: no graphics, no font panel, string still saves as text.
        textView.isRichText = true
        textView.importsGraphics = false
        textView.usesFontPanel = false
        textView.usesFindBar = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.string = document.text
        textView.delegate = context.coordinator
        textView.markdownDelegate = context.coordinator

        let config = MarkdownEditingConfiguration()
        DemoPreferences.shared.configure(config)

        scrollView.documentView = textView
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.clipViewBoundsChanged(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        // Theme after the syntax palette so Paper can lay its own colors on top.
        let theme = DemoPreferences.shared.editorTheme
        let syntaxTheme = DemoPreferences.shared.syntaxTheme
        textView.markdownController.syntaxColors = syntaxTheme.colors()
        context.coordinator.appliedSyntaxTheme = syntaxTheme
        theme.apply(to: textView, scrollView: scrollView)
        theme.applyMeasure(to: textView, scrollView: scrollView)
        context.coordinator.appliedTheme = theme
        // Configure after the text view is in a scroll view so line numbers can install.
        textView.markdownConfiguration = config
        textView.markdownController.focusMode = DemoPreferences.shared.focusMode
        textView.markdownController.typewriterMode = DemoPreferences.shared.typewriterMode
        textView.markdownController.documentURL = document.fileURL

        context.coordinator.textView = textView
        DemoDocument.activeEditor = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.document = document
        guard let textView = context.coordinator.textView else { return }
        DemoDocument.activeEditor = textView
        textView.markdownController.documentURL = document.fileURL

        // Style (indent / width) lives on the config struct — re-apply when prefs change.
        let config = textView.markdownConfiguration
        let styleBefore = config.style
        preferences.applyStyle(to: config)

        if textView.markdownController.focusMode != preferences.focusMode {
            textView.markdownController.focusMode = preferences.focusMode
        }
        if textView.markdownController.typewriterMode != preferences.typewriterMode {
            textView.markdownController.typewriterMode = preferences.typewriterMode
        }

        let syntaxTheme = preferences.syntaxTheme
        if context.coordinator.appliedSyntaxTheme != syntaxTheme {
            textView.markdownController.syntaxColors = syntaxTheme.colors()
            context.coordinator.appliedSyntaxTheme = syntaxTheme
        }

        let theme = preferences.editorTheme
        if context.coordinator.appliedTheme != theme {
            theme.apply(to: textView, scrollView: scrollView)
            context.coordinator.appliedTheme = theme
            // Re-assign so syntax highlighting re-bases on the new font.
            textView.markdownConfiguration = config
        } else if config.style != styleBefore {
            textView.markdownConfiguration = config
        }
        theme.applyMeasure(to: textView, scrollView: scrollView)

        let caret = preferences.caretStyle
        if context.coordinator.appliedCaretStyle != caret {
            context.coordinator.appliedCaretStyle = caret
            textView.needsDisplay = true
        }

        if textView.string != document.text {
            let selected = textView.selectedRange()
            textView.string = document.text
            let maxLength = (document.text as NSString).length
            let location = min(selected.location, maxLength)
            textView.setSelectedRange(NSRange(
                location: location,
                length: min(selected.length, max(0, maxLength - location))
            ))
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate, MarkdownEditingDelegate {
        var document: DemoDocument
        weak var textView: MarkdownTextView?
        var appliedTheme: DemoEditorTheme?
        var appliedSyntaxTheme: DemoSyntaxTheme?
        var appliedCaretStyle: CaretStyle?
        /// Last scroll-view width the centered measure was applied for.
        /// Vertical scrolling changes the clip view’s origin, not this width.
        private var appliedMeasureWidth: CGFloat = 0

        private let wikiTitles = [
            "Getting Started",
            "MarkdownEditing",
            "Character Pairing",
            "Magic Links",
            "Task Lists",
            "CriticMarkup",
            "Release Notes"
        ]

        init(document: DemoDocument) {
            self.document = document
            super.init()
        }

        func textDidChange(_ notification: Notification) {
            guard let textView else { return }
            document.updateText(textView.string)
        }

        @objc func clipViewBoundsChanged(_ notification: Notification) {
            guard let textView,
                  let clip = notification.object as? NSClipView,
                  let scrollView = clip.enclosingScrollView else { return }
            let width = scrollView.bounds.width
            guard abs(width - appliedMeasureWidth) > 0.5 else { return }
            appliedMeasureWidth = width
            DemoPreferences.shared.editorTheme.applyMeasure(to: textView, scrollView: scrollView)
        }

        func markdownEditingWikiTitles(prefix: String) -> [String] {
            guard !prefix.isEmpty else { return wikiTitles }
            return wikiTitles.filter {
                $0.localizedCaseInsensitiveContains(prefix)
            }
        }
    }
}

/// SwiftUI reports this scroll view as the focused accessibility element.
/// A completion tool asks that element for the caret rectangle. A scroll view
/// has none, so the query fails and no suggestion appears. The text view does.
/// SwiftUI also gives the first toolbar popup keyboard focus when the window
/// opens. The text view takes that focus back so typing starts in the document.
private final class EditorScrollView: NSScrollView {
    private var didClaimInitialFocus = false
    private var keyObserver: NSObjectProtocol?

    override var accessibilityFocusedUIElement: Any? {
        documentView ?? super.accessibilityFocusedUIElement
    }

    deinit {
        if let keyObserver {
            NotificationCenter.default.removeObserver(keyObserver)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let keyObserver {
            NotificationCenter.default.removeObserver(keyObserver)
            self.keyObserver = nil
        }
        guard let window, let editor = documentView as? NSTextView else { return }
        window.initialFirstResponder = editor
        keyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            self?.claimInitialFocusSoon()
        }
        claimInitialFocusSoon()
    }

    /// SwiftUI assigns the popup on a later turn than the window becoming key.
    private func claimInitialFocusSoon() {
        DispatchQueue.main.async { [weak self] in
            self?.claimInitialFocus()
            DispatchQueue.main.async { [weak self] in
                self?.claimInitialFocus(final: true)
            }
        }
    }

    private func claimInitialFocus(final: Bool = false) {
        guard !didClaimInitialFocus, let window, window.isKeyWindow,
              let editor = documentView as? NSTextView else { return }
        if window.firstResponder === editor {
            if final { didClaimInitialFocus = true }
            return
        }
        if let responder = window.firstResponder, !Self.isBarControl(responder, in: window) {
            didClaimInitialFocus = true
            return
        }
        if window.makeFirstResponder(editor), final {
            didClaimInitialFocus = true
        }
    }

    /// The window itself, or a bar control that is not the editor.
    private static func isBarControl(_ responder: NSResponder, in window: NSWindow) -> Bool {
        if responder === window { return true }
        guard let view = responder as? NSView else { return false }
        if view is NSTextView { return false }
        return view.enclosingScrollView == nil
    }
}
