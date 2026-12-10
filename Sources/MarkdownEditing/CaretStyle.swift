import Foundation

public struct CaretColor: Sendable, Equatable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }
}

public struct CaretStyle: Sendable, Equatable {
    public enum Shape: String, Sendable, Equatable, CaseIterable {
        case system
        case bar
        case underline
        case halfBlock
        case block
    }

    public enum Motion: String, Sendable, Equatable, CaseIterable {
        case blink
        case steady
        case pulse
    }

    public var shape: Shape
    public var color: CaretColor?
    public var motion: Motion

    public init(shape: Shape = .system, color: CaretColor? = nil, motion: Motion = .blink) {
        self.shape = shape
        self.color = color
        self.motion = motion
    }

    /// System bar, no color override, blink. The text view leaves AppKit's caret in place.
    public var isSystemDefault: Bool {
        shape == .system && color == nil && motion == .blink
    }

    public func settingCustomColor(_ enabled: Bool, fallback: CaretColor) -> CaretStyle {
        var copy = self
        if enabled {
            if copy.color == nil { copy.color = fallback }
        } else {
            copy.color = nil
        }
        return copy
    }
}

public struct CaretLayout: Sendable, Equatable {
    public var insertionX: CGFloat
    public var fragment: CGRect
    public var baseline: CGFloat
    public var nextInsertionX: CGFloat?
    public var spaceWidth: CGFloat

    public init(
        insertionX: CGFloat,
        fragment: CGRect,
        baseline: CGFloat,
        nextInsertionX: CGFloat?,
        spaceWidth: CGFloat
    ) {
        self.insertionX = insertionX
        self.fragment = fragment
        self.baseline = baseline
        self.nextInsertionX = nextInsertionX
        self.spaceWidth = spaceWidth
    }
}

public enum CaretPaint: Sendable, Equatable {
    case appKit
    case none
    case fill(rect: CGRect, color: CaretColor, opacity: Double)
}

public enum CaretPainter {
    /// The rect `caretPaint` fills for this shape, before focus and motion. Used to invalidate a thick bar.
    static func paintedRect(shape: CaretStyle.Shape, layout: CaretLayout) -> CGRect {
        rect(for: shape, layout: layout)
    }

    public static func caretPaint(
        style: CaretStyle,
        layout: CaretLayout,
        insertionPointColor: CaretColor,
        focused: Bool,
        blinkOn: Bool,
        reduceMotion: Bool,
        time: TimeInterval
    ) -> CaretPaint {
        if style.isSystemDefault { return .appKit }
        guard focused, layout.fragment.height > 0 else { return .none }

        let motion: CaretStyle.Motion = (style.motion == .pulse && reduceMotion) ? .steady : style.motion
        let resting = restingOpacity(style.shape)
        let opacity: Double
        switch motion {
        case .blink:
            guard blinkOn else { return .none }
            opacity = resting
        case .steady:
            opacity = resting
        case .pulse:
            let factor = 0.725 + 0.275 * cos(2 * Double.pi * time)
            opacity = resting * factor
        }

        let rect = rect(for: style.shape, layout: layout)
        guard rect.width > 0, rect.height > 0 else { return .none }
        return .fill(rect: rect, color: style.color ?? insertionPointColor, opacity: opacity)
    }

    private static func restingOpacity(_ shape: CaretStyle.Shape) -> Double {
        switch shape {
        case .system, .bar, .underline:
            return 1
        case .halfBlock, .block:
            return 0.5
        }
    }

    private static func rect(for shape: CaretStyle.Shape, layout: CaretLayout) -> CGRect {
        switch shape {
        case .system, .bar:
            return CGRect(
                x: layout.insertionX,
                y: layout.fragment.minY,
                width: 1,
                height: layout.fragment.height
            )
        case .underline:
            // A 1-point stroke disappears into the baseline. An eighth of the line, at least 2 points, stays visible.
            let thickness = max(2, (layout.fragment.height / 8).rounded())
            return spanRect(layout: layout, fraction: 1, y: layout.baseline - thickness, height: thickness)
        case .halfBlock:
            return blockBar(layout: layout, fraction: 0.5)
        case .block:
            return blockBar(layout: layout, fraction: 1)
        }
    }

    /// A block is a thick vertical bar, not the next character. Proportional faces would otherwise
    /// jump from a hairline on "i" to a slab on "W". The width is a quarter of the line, at least 4 points.
    /// A half block is half of that. The bar grows toward the next insertion point.
    private static func blockBar(layout: CaretLayout, fraction: CGFloat) -> CGRect {
        let full = max(4, (layout.fragment.height * 0.25).rounded())
        let width = fraction < 1 ? max(2, (full * fraction).rounded()) : full
        let towardLeft = (layout.nextInsertionX ?? (layout.insertionX + 1)) < layout.insertionX
        let x = towardLeft ? layout.insertionX - width : layout.insertionX
        return CGRect(x: x, y: layout.fragment.minY, width: width, height: layout.fragment.height)
    }

    /// Positive width. A next insertion to the left of the caret still yields a positive rect.
    /// A missing or tiny span grows to at least 1 point, using the space width when `nextInsertionX` is nil.
    private static func spanRect(
        layout: CaretLayout,
        fraction: CGFloat,
        y: CGFloat,
        height: CGFloat
    ) -> CGRect {
        let delta: CGFloat
        if let next = layout.nextInsertionX {
            delta = next - layout.insertionX
        } else {
            delta = max(layout.spaceWidth, 1)
        }
        let sign: CGFloat = delta < 0 ? -1 : 1
        let full = max(abs(delta), 1)
        let width = full * fraction
        let x = sign < 0 ? layout.insertionX - width : layout.insertionX
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
