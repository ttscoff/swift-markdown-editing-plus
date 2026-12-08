import AppKit
import Foundation

/// Keeps the caret line locked to a vertical band in the viewport.
public enum MarkdownTypewriterMode: String, Sendable, CaseIterable, Identifiable {
    case off
    case top
    case middle
    case bottom

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .off: return "Off"
        case .top: return "Top"
        case .middle: return "Middle"
        case .bottom: return "Bottom"
        }
    }

    /// Target position of the caret line within the visible height (0 = top, 1 = bottom).
    public var viewportFraction: CGFloat? {
        switch self {
        case .off: return nil
        case .top: return 0.20
        case .middle: return 0.50
        case .bottom: return 0.80
        }
    }
}

/// Scroll-padding + caret anchoring for typewriter scrolling.
@MainActor
public enum TypewriterScrolling {
    /// Top/bottom overscroll that would let the caret line sit at `viewportFraction`.
    ///
    /// Do not assign the result to `NSScrollView.contentInsets`. Top plus bottom
    /// equals the viewport, and AppKit then exposes a zero-height content area:
    /// the pointer stays an arrow and clicks never reach the text.
    nonisolated public static func contentInsets(
        for mode: MarkdownTypewriterMode,
        visibleHeight: CGFloat,
        base: NSEdgeInsets = .init()
    ) -> NSEdgeInsets {
        guard let fraction = mode.viewportFraction, visibleHeight > 0 else {
            return base
        }
        return NSEdgeInsets(
            top: base.top + visibleHeight * fraction,
            left: base.left,
            bottom: base.bottom + visibleHeight * (1 - fraction),
            right: base.right
        )
    }

    /// Scroll so the caret line’s vertical center sits at `fraction` of the clip view.
    public static func scrollCaretLine(
        in textView: NSTextView,
        fraction: CGFloat
    ) {
        guard let scrollView = textView.enclosingScrollView,
              let layoutManager = textView.layoutManager else { return }

        let text = textView.string as NSString
        guard text.length > 0 else { return }

        var sel = textView.selectedRange()
        sel.location = min(sel.location, text.length - 1)
        sel.length = 0

        let glyphIndex = layoutManager.glyphIndexForCharacter(at: sel.location)
        var lineRect = layoutManager.lineFragmentRect(
            forGlyphAt: glyphIndex,
            effectiveRange: nil,
            withoutAdditionalLayout: false
        )
        let origin = textView.textContainerOrigin
        lineRect = lineRect.offsetBy(dx: origin.x, dy: origin.y)

        let lineInClip = textView.convert(lineRect, to: scrollView.contentView)
        let clip = scrollView.contentView.bounds
        guard clip.height > 0 else { return }

        let targetY = clip.minY + clip.height * fraction
        let delta = lineInClip.midY - targetY
        guard abs(delta) > 0.5 else { return }

        var originY = clip.origin.y + delta
        if let documentView = scrollView.documentView {
            let docHeight = documentView.bounds.height
            let minY: CGFloat = 0
            let maxY = max(minY, docHeight - clip.height)
            originY = min(max(originY, minY), maxY)
        }

        scrollView.contentView.setBoundsOrigin(NSPoint(x: clip.origin.x, y: originY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Extra space above and below the text so the caret can sit on its band
    /// at the start and end of the document. Kept on the text container so the
    /// text view itself remains the click target.
    nonisolated public static func verticalPadding(
        for mode: MarkdownTypewriterMode,
        visibleHeight: CGFloat
    ) -> CGFloat {
        guard let fraction = mode.viewportFraction, visibleHeight > 0 else { return 0 }
        return visibleHeight * max(fraction, 1 - fraction)
    }

    /// Pad the text container for `mode` and scroll the caret into its band.
    /// Pass the host's normal text-container inset; `.off` restores it.
    public static func apply(
        mode: MarkdownTypewriterMode,
        to textView: NSTextView,
        baseTextInset: NSSize
    ) {
        guard textView.enclosingScrollView != nil else { return }
        guard mode != .off else {
            textView.textContainerInset = baseTextInset
            return
        }
        guard let scrollView = textView.enclosingScrollView,
              let fraction = mode.viewportFraction else { return }
        let visibleHeight = scrollView.contentView.bounds.height
        guard visibleHeight > 1 else { return }
        let pad = verticalPadding(for: mode, visibleHeight: visibleHeight)
        let next = NSSize(width: baseTextInset.width, height: max(baseTextInset.height, pad))
        if abs(textView.textContainerInset.width - next.width) > 0.5
            || abs(textView.textContainerInset.height - next.height) > 0.5 {
            textView.textContainerInset = next
        }
        scrollCaretLine(in: textView, fraction: fraction)
    }
}
