import AppKit

/// Literal-line gutter for an `NSTextView` scroll view.
///
/// One number per newline-delimited line, positioned on that line's first
/// layout fragment so heading sizes and wrapping stay in step. The ruler's
/// bounds sometimes track the document and sometimes stay viewport-sized;
/// `yInRuler` handles both.
@MainActor
public final class LineNumberRulerView: NSRulerView {
    public weak var targetTextView: NSTextView?
    public var textColor: NSColor = .secondaryLabelColor
    public var font: NSFont = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)

    private var scrollObserver: NSObjectProtocol?

    public init(textView: NSTextView) {
        self.targetTextView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 40
        observeScrolling()
    }

    @available(*, unavailable)
    public required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let scrollObserver {
            NotificationCenter.default.removeObserver(scrollObserver)
        }
    }

    public override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView = targetTextView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else {
            return
        }

        let content = textView.string as NSString
        guard content.length > 0 else { return }

        layoutManager.ensureLayout(for: textContainer)

        let origin = textView.textContainerOrigin
        let visible = textView.visibleRect
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor
        ]

        var lineNumber = 1
        var index = 0
        while index < content.length {
            let lineRange = content.lineRange(for: NSRange(location: index, length: 0))
            guard let fragment = fragmentRect(
                for: lineRange,
                in: content,
                layoutManager: layoutManager
            ) else {
                lineNumber += 1
                let next = NSMaxRange(lineRange)
                if next <= index { break }
                index = next
                continue
            }

            let documentY = fragment.minY + origin.y
            if documentY > visible.maxY + fragment.height {
                break
            }
            if documentY + fragment.height >= visible.minY {
                let label = "\(lineNumber)" as NSString
                let size = label.size(withAttributes: attributes)
                let y = yInRuler(documentY: documentY, visibleMinY: visible.minY)
                    + (fragment.height - size.height) / 2
                let point = NSPoint(
                    x: max(2, bounds.width - size.width - 6),
                    y: floor(y)
                )
                label.draw(at: point, withAttributes: attributes)
            }

            lineNumber += 1
            let next = NSMaxRange(lineRange)
            if next <= index { break }
            index = next
        }
    }

    public static func install(on textView: NSTextView) -> LineNumberRulerView? {
        guard let scrollView = textView.enclosingScrollView else { return nil }
        let ruler = LineNumberRulerView(textView: textView)
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true
        return ruler
    }

    public static func uninstall(from textView: NSTextView) {
        guard let scrollView = textView.enclosingScrollView else { return }
        scrollView.rulersVisible = false
        scrollView.hasVerticalRuler = false
        scrollView.verticalRulerView = nil
    }

    /// First fragment of a literal line, in text-container coordinates.
    private func fragmentRect(
        for lineRange: NSRange,
        in content: NSString,
        layoutManager: NSLayoutManager
    ) -> NSRect? {
        let glyphRange = layoutManager.glyphRange(forCharacterRange: lineRange, actualCharacterRange: nil)
        if glyphRange.location != NSNotFound, glyphRange.length > 0 {
            let rect = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
            if rect.height > 0 { return rect }
        }
        let extra = layoutManager.extraLineFragmentRect
        if extra.height > 0, lineRange.location >= content.length {
            return extra
        }
        // A trailing empty line sits at `content.length`.
        if extra.height > 0, lineRange.location == content.length, lineRange.length == 0 {
            return extra
        }
        return nil
    }

    /// `documentY` is in the text view. The ruler either shares that space
    /// (its bounds origin follows the scroll) or is a fixed strip at the top
    /// of the viewport.
    private func yInRuler(documentY: CGFloat, visibleMinY: CGFloat) -> CGFloat {
        if abs(bounds.minY - visibleMinY) < 2 {
            return documentY
        }
        return documentY - visibleMinY + bounds.minY
    }

    private func observeScrolling() {
        guard let clip = scrollView?.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        scrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: clip,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.needsDisplay = true
            }
        }
    }
}
