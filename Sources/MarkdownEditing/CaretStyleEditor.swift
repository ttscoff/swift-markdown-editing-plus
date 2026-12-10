import AppKit
import SwiftUI

extension CaretColor {
    init(_ color: Color) {
        self.init(NSColor(color))
    }

    var swiftUIColor: Color {
        Color(nsColor: nsColor)
    }
}

public struct CaretStyleEditor: View {
    @Binding private var style: CaretStyle
    private let fallbackColor: Color

    public init(style: Binding<CaretStyle>, fallbackColor: Color = Color(nsColor: .textColor)) {
        _style = style
        self.fallbackColor = fallbackColor
    }

    public var body: some View {
        Picker("Shape", selection: $style.shape) {
            Text("System").tag(CaretStyle.Shape.system)
            Text("Bar").tag(CaretStyle.Shape.bar)
            Text("Underline").tag(CaretStyle.Shape.underline)
            Text("Half block").tag(CaretStyle.Shape.halfBlock)
            Text("Block").tag(CaretStyle.Shape.block)
        }

        Toggle("Custom color", isOn: customColor)
        if style.color != nil {
            ColorPicker("Color", selection: color, supportsOpacity: true)
        }

        Picker("Motion", selection: $style.motion) {
            Text("Blink").tag(CaretStyle.Motion.blink)
            Text("Steady").tag(CaretStyle.Motion.steady)
            Text("Pulse").tag(CaretStyle.Motion.pulse)
        }
        .pickerStyle(.segmented)
    }

    private var customColor: Binding<Bool> {
        Binding(
            get: { style.color != nil },
            set: { enabled in
                style = style.settingCustomColor(enabled, fallback: CaretColor(fallbackColor))
            }
        )
    }

    private var color: Binding<Color> {
        Binding(
            get: { style.color?.swiftUIColor ?? fallbackColor },
            set: { style.color = CaretColor($0) }
        )
    }
}
