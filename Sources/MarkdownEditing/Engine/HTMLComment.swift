import Foundation

/// Inserts HTML comment markers around a selection, or an empty pair at the caret.
public enum HTMLComment {
    public static func insert(in context: EditingContext) -> TextEdit {
        let prefix = "<!--"
        let suffix = "-->"
        if context.hasSelection {
            let replacement = prefix + context.selectedString + suffix
            return TextEdit(
                range: context.selectedRange,
                replacement: replacement,
                selectedRange: NSRange(
                    location: context.selectedRange.location + (prefix as NSString).length,
                    length: context.selectedRange.length
                )
            )
        }
        // One space on each side of the caret, so typing yields `<!-- note -->`.
        return TextEdit.insert(
            prefix + "  " + suffix,
            at: context.selectedRange.location,
            cursorOffset: (prefix as NSString).length + 1
        )
    }
}
