import AppKit
import MarkdownEditing

/// Demo syntax palettes loaded from `Demo/SyntaxThemes/*.json`.
enum DemoSyntaxTheme: String, CaseIterable, Identifiable {
    case system
    case ink
    case signal
    case hearth

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System"
        case .ink: return "Ink"
        case .signal: return "Signal"
        case .hearth: return "Hearth"
        }
    }

    var detail: String {
        switch self {
        case .system: return "Adaptive system colors (system.json)"
        case .ink: return "Navy headings and burgundy code (ink.json)"
        case .signal: return "Red headings, green code, blue links (signal.json)"
        case .hearth: return "Teal headings, coral markers, teal code (hearth.json). Pair with the Hearth editor theme."
        }
    }

    /// Palette from the bundled JSON file. Falls back to the library default if the file is missing.
    func colors() -> MarkdownSyntaxHighlighter.Colors {
        guard
            let url = Bundle.module.url(
                forResource: rawValue,
                withExtension: "json",
                subdirectory: "SyntaxThemes"
            ),
            let colors = try? MarkdownSyntaxHighlighter.Colors(themeFile: url)
        else {
            return .default
        }
        return colors
    }
}
