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
    /// Top/bottom content insets so the caret line can sit at `fraction` even at doc edges.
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
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return }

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
        // Clamp to document bounds (including contentInsets).
        if let documentView = scrollView.documentView {
            let docHeight = documentView.bounds.height
            let inset = scrollView.contentInsets
            let minY = -inset.top
            let maxY = max(minY, docHeight + inset.bottom - clip.height)
            originY = min(max(originY, minY), maxY)
        }

        scrollView.contentView.setBoundsOrigin(NSPoint(x: clip.origin.x, y: originY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Apply insets for the mode and scroll the caret into the band.
    public static func apply(
        mode: MarkdownTypewriterMode,
        to textView: NSTextView,
        baseInsets: NSEdgeInsets
    ) {
        guard let scrollView = textView.enclosingScrollView else { return }
        scrollView.automaticallyAdjustsContentInsets = false
        let visibleHeight = scrollView.contentView.bounds.height
        scrollView.contentInsets = contentInsets(
            for: mode,
            visibleHeight: visibleHeight,
            base: baseInsets
        )
        guard let fraction = mode.viewportFraction else { return }
        scrollCaretLine(in: textView, fraction: fraction)
    }
}
