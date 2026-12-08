import AppKit
import MarkdownEditing
import SwiftUI

struct MarkdownEditorView: NSViewRepresentable {
    @ObservedObject var document: DemoDocument

    func makeCoordinator() -> Coordinator {
        Coordinator(document: document)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true

        let textView = MarkdownTextView(frame: .zero)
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
        textView.textContainerInset = NSSize(width: 14, height: 14)
        textView.font = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        textView.allowsUndo = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.usesFindBar = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.string = document.text
        textView.delegate = context.coordinator
        textView.markdownDelegate = context.coordinator

        let config = MarkdownEditingConfiguration()
        config.enableAllFeatures()
        config.style.indentMode = .detectFromDocument
        config.style.tabWidth = 4
        // Prefer -, overridable by the host (or end-user prefs) without code changes.
        config.bindUnorderedBullet(key: "MarkdownListMarker", default: .dash)
        config.bindBoldMarker(key: "MarkdownBoldMarker", default: .asterisk)
        config.bindItalicMarker(key: "MarkdownItalicMarker", default: .underscore)

        scrollView.documentView = textView
        // Configure after the text view is in a scroll view so line numbers can install.
        textView.markdownConfiguration = config

        context.coordinator.textView = textView
        DemoDocument.activeEditor = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.document = document
        guard let textView = context.coordinator.textView else { return }
        DemoDocument.activeEditor = textView
        if textView.string != document.text {
            let selected = textView.selectedRange()
            textView.string = document.text
            let maxLength = (document.text as NSString).length
            let location = min(selected.location, maxLength)
            textView.setSelectedRange(NSRange(
                location: location,
                length: min(selected.length, max(0, maxLength - location))
            ))
            textView.markdown.configuration = textView.markdownConfiguration
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate, MarkdownEditingDelegate {
        var document: DemoDocument
        weak var textView: MarkdownTextView?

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

        func markdownEditingWikiTitles(prefix: String) -> [String] {
            guard !prefix.isEmpty else { return wikiTitles }
            return wikiTitles.filter {
                $0.localizedCaseInsensitiveContains(prefix)
            }
        }
    }
}
