import Foundation

/// Non-boolean editing preferences (markers, indent, detection).
public struct MarkdownEditingStyle: Sendable, Equatable {
    public enum UnorderedBullet: String, Sendable, CaseIterable {
        case asterisk = "*"
        case dash = "-"
        case plus = "+"
    }

    public enum EmphasisMarker: String, Sendable, CaseIterable {
        case asterisk = "*"
        case underscore = "_"
    }

    public enum IndentMode: Sendable, Equatable {
        case tabs
        case spaces(Int)
        case detectFromDocument
    }

    public var unorderedBullet: UnorderedBullet
    public var boldMarker: EmphasisMarker
    public var italicMarker: EmphasisMarker
    public var indentMode: IndentMode
    public var tabWidth: Int
    public var syntaxHighlightCharacterLimit: Int

    public init(
        unorderedBullet: UnorderedBullet = .asterisk,
        boldMarker: EmphasisMarker = .asterisk,
        italicMarker: EmphasisMarker = .underscore,
        indentMode: IndentMode = .detectFromDocument,
        tabWidth: Int = 4,
        syntaxHighlightCharacterLimit: Int = 300_000
    ) {
        self.unorderedBullet = unorderedBullet
        self.boldMarker = boldMarker
        self.italicMarker = italicMarker
        self.indentMode = indentMode
        self.tabWidth = max(1, tabWidth)
        self.syntaxHighlightCharacterLimit = max(0, syntaxHighlightCharacterLimit)
    }

    public var boldDelimiter: String {
        String(repeating: boldMarker.rawValue, count: 2)
    }

    public var italicDelimiter: String {
        italicMarker.rawValue
    }

    public func indentUnit(preferredDetected: String? = nil) -> String {
        switch indentMode {
        case .tabs:
            return "\t"
        case .spaces(let count):
            return String(repeating: " ", count: max(1, count))
        case .detectFromDocument:
            if let preferredDetected, !preferredDetected.isEmpty {
                return preferredDetected
            }
            return "\t"
        }
    }
}
