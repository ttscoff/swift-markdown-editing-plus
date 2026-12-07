import Foundation

/// A single text replacement produced by the editing engine.
public struct TextEdit: Sendable, Equatable {
    public var range: NSRange
    public var replacement: String
    public var selectedRange: NSRange

    public init(range: NSRange, replacement: String, selectedRange: NSRange) {
        self.range = range
        self.replacement = replacement
        self.selectedRange = selectedRange
    }

    public static func insert(
        _ string: String,
        at location: Int,
        cursorOffset: Int? = nil
    ) -> TextEdit {
        let offset = cursorOffset ?? string.utf16.count
        return TextEdit(
            range: NSRange(location: location, length: 0),
            replacement: string,
            selectedRange: NSRange(location: location + offset, length: 0)
        )
    }

    public static func replace(
        _ range: NSRange,
        with string: String,
        selectedRange: NSRange
    ) -> TextEdit {
        TextEdit(range: range, replacement: string, selectedRange: selectedRange)
    }

    public static func moveCursor(to location: Int) -> TextEdit {
        TextEdit(
            range: NSRange(location: location, length: 0),
            replacement: "",
            selectedRange: NSRange(location: location, length: 0)
        )
    }
}

/// Snapshot of document text and selection passed into pure engine functions.
public struct EditingContext: Sendable, Equatable {
    public var text: String
    public var selectedRange: NSRange
    public var style: MarkdownEditingStyle

    public init(text: String, selectedRange: NSRange, style: MarkdownEditingStyle = .init()) {
        self.text = text
        self.selectedRange = selectedRange
        self.style = style
    }

    public var utf16Length: Int {
        (text as NSString).length
    }

    public var hasSelection: Bool {
        selectedRange.length > 0
    }

    public var selectedString: String {
        guard selectedRange.length > 0,
              NSMaxRange(selectedRange) <= utf16Length else {
            return ""
        }
        return (text as NSString).substring(with: selectedRange)
    }
}
