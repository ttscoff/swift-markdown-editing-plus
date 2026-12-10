import AppKit
import MarkdownEditing

/// Demo syntax palettes loaded from `Demo/SyntaxThemes/*.json`.
enum DemoSyntaxTheme: String, CaseIterable, Identifiable {
    case system
    case paper
    case ink
    case signal

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System"
        case .paper: return "Paper"
        case .ink: return "Ink"
        case .signal: return "Signal"
        }
    }

    var detail: String {
        switch self {
        case .system: return "Adaptive system colors (system.json)"
        case .paper: return "Gray headings, ink-colored emphasis, terracotta links (paper.json). Pair with the Paper editor theme."
        case .ink: return "Navy headings and burgundy code (ink.json)"
        case .signal: return "Red headings, green code, blue links (signal.json)"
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
