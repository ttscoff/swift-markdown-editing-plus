import AppKit

/// Simple paragraph line-number gutter for an `NSTextView` scroll view.
@MainActor
public final class LineNumberRulerView: NSRulerView {
    public weak var targetTextView: NSTextView?
    public var textColor: NSColor = .secondaryLabelColor
    public var font: NSFont = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)

    public init(textView: NSTextView) {
        self.targetTextView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 36
    }

    @available(*, unavailable)
    public required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView = targetTextView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else {
            return
        }

        let ns = textView.string as NSString
        var lineNumber = 1
        var index = 0
        let visible = textView.visibleRect
        let inset = textView.textContainerOrigin

        while index < ns.length {
            let lineRange = ns.lineRange(for: NSRange(location: index, length: 0))
            let glyphRange = layoutManager.glyphRange(forCharacterRange: lineRange, actualCharacterRange: nil)
            var lineRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            lineRect.origin.x += inset.x
            lineRect.origin.y += inset.y

            if lineRect.maxY >= visible.minY && lineRect.minY <= visible.maxY {
                let label = "\(lineNumber)" as NSString
                let size = label.size(withAttributes: [.font: font])
                let point = NSPoint(
                    x: bounds.width - size.width - 6,
                    y: lineRect.minY
                )
                label.draw(at: point, withAttributes: [
                    .font: font,
                    .foregroundColor: textColor
                ])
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
}
