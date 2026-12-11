import AppKit

/// Failure while reading a syntax-color theme.
public enum MarkdownSyntaxThemeError: Error, Equatable, CustomStringConvertible {
    /// The data was not a JSON object.
    case invalidJSON
    /// The file could not be read.
    case unreadableFile(String)
    /// A known color key was not a hex string or a recognized color name.
    case invalidColor(key: String, value: String)

    public var description: String {
        switch self {
        case .invalidJSON:
            return "Syntax theme JSON must be an object of color strings."
        case .unreadableFile(let path):
            return "Could not read syntax theme at \(path)."
        case .invalidColor(let key, let value):
            return "Syntax theme color \"\(key)\" is not a hex color or system color name: \(value)"
        }
    }
}

extension MarkdownSyntaxHighlighter.Colors {
    /// Loads a theme object. Missing keys keep `Colors.default`.
    ///
    /// When `emphasis` is present and `bold` or `italic` is omitted, that role
    /// follows `emphasis`. Unknown keys are ignored.
    ///
    /// Values are `#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA` (the `#` is optional),
    /// or a name such as `systemBlue` or `labelColor`. Hex is sRGB. Names are
    /// the dynamic system colors.
    public init(themeJSON data: Data) throws {
        let object = try Self.themeObject(from: data)
        var colors = Self.default

        func paint(_ key: String, into slot: inout NSColor) throws {
            guard let raw = object[key] else { return }
            guard let value = raw as? String else {
                throw MarkdownSyntaxThemeError.invalidColor(key: key, value: String(describing: raw))
            }
            slot = try Self.themeColor(from: value, key: key)
        }

        try paint("heading", into: &colors.heading)
        try paint("emphasis", into: &colors.emphasis)
        if object["emphasis"] != nil {
            if object["bold"] == nil { colors.bold = colors.emphasis }
            if object["italic"] == nil { colors.italic = colors.emphasis }
        }
        try paint("bold", into: &colors.bold)
        try paint("italic", into: &colors.italic)
        try paint("code", into: &colors.code)
        try paint("link", into: &colors.link)
        try paint("quote", into: &colors.quote)
        try paint("list", into: &colors.list)
        try paint("fence", into: &colors.fence)
        try paint("comment", into: &colors.comment)
        try paint("strikethrough", into: &colors.strikethrough)
        try paint("highlight", into: &colors.highlight)
        try paint("wiki", into: &colors.wiki)
        try paint("rule", into: &colors.rule)
        try paint("table", into: &colors.table)
        try paint("addition", into: &colors.addition)
        self = colors
    }

    /// Loads a theme file from disk. See `init(themeJSON:)`.
    public init(themeFile url: URL) throws {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw MarkdownSyntaxThemeError.unreadableFile(url.path)
        }
        try self.init(themeJSON: data)
    }

    private static func themeObject(from data: Data) throws -> [String: Any] {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw MarkdownSyntaxThemeError.invalidJSON
        }
        guard let dictionary = object as? [String: Any] else {
            throw MarkdownSyntaxThemeError.invalidJSON
        }
        return dictionary
    }

    private static func themeColor(from raw: String, key: String) throws -> NSColor {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let named = namedThemeColors[trimmed.lowercased()] {
            return named
        }
        if let hex = hexThemeColor(trimmed) {
            return hex
        }
        throw MarkdownSyntaxThemeError.invalidColor(key: key, value: raw)
    }

    private static func hexThemeColor(_ raw: String) -> NSColor? {
        var hex = raw
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard !hex.isEmpty, hex.allSatisfy(\.isHexDigit) else { return nil }
        let expanded: String
        switch hex.count {
        case 3, 4:
            expanded = hex.map { String(repeating: $0, count: 2) }.joined()
        case 6, 8:
            expanded = hex
        default:
            return nil
        }
        guard let value = UInt64(expanded, radix: 16) else { return nil }
        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat
        let alpha: CGFloat
        if expanded.count == 6 {
            red = CGFloat((value >> 16) & 0xFF) / 255
            green = CGFloat((value >> 8) & 0xFF) / 255
            blue = CGFloat(value & 0xFF) / 255
            alpha = 1
        } else {
            red = CGFloat((value >> 24) & 0xFF) / 255
            green = CGFloat((value >> 16) & 0xFF) / 255
            blue = CGFloat((value >> 8) & 0xFF) / 255
            alpha = CGFloat(value & 0xFF) / 255
        }
        return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    private static let namedThemeColors: [String: NSColor] = [
        "systemblue": .systemBlue,
        "systembrown": .systemBrown,
        "systemcyan": .systemCyan,
        "systemgray": .systemGray,
        "systemgreen": .systemGreen,
        "systemindigo": .systemIndigo,
        "systemmint": .systemMint,
        "systemorange": .systemOrange,
        "systempink": .systemPink,
        "systempurple": .systemPurple,
        "systemred": .systemRed,
        "systemteal": .systemTeal,
        "systemyellow": .systemYellow,
        "labelcolor": .labelColor,
        "secondarylabelcolor": .secondaryLabelColor,
        "tertiarylabelcolor": .tertiaryLabelColor,
        "quaternarylabelcolor": .quaternaryLabelColor,
        "textcolor": .textColor,
        "textbackgroundcolor": .textBackgroundColor,
        "controltextcolor": .controlTextColor,
        "black": .black,
        "white": .white
    ]
}
