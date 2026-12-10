import Foundation

/// Independent Markdown editing behaviors that can be enabled or disabled.
public enum MarkdownEditingFeature: String, CaseIterable, Sendable, Hashable {
    // Typing
    case characterPairing
    case htmlTagClosing
    case bracePairing
    case highlightWrap
    case strikethroughWrap
    case codeFencePairing
    case listContinuation
    case emptyItemCleanup
    case numberedListRenumber
    case blockquoteContinuation
    case indentOutdent
    case softTabs
    /// Tab / Shift-Tab on a list item indents or outdents the item instead of inserting a tab.
    case tabIndentsListItems
    case headerContinuation
    case tableRowContinuation
    case tableEditing
    case multipleCursors

    // Clipboard and shortcuts
    case smartURLPaste
    case smartListPaste
    /// Dropping an image file inserts `![name](path)`.
    case imageDrop
    case boldItalic
    case listMarkerCycle
    case headingLevel
    case blockquoteLevel
    case markdownLink
    case htmlComment
    case magicReferenceLink
    case magicFootnote
    case moveBlock
    case semanticSelection

    // nvALT extras
    case taskLists
    case checkboxClick
    case tabMagicLink
    case referenceCompletion
    case footnoteCompletion
    case wikiCompletion

    // Commands
    case criticMarkup
    case cleanupLists
    case cleanupParagraphs
    case cleanupTables
    case cleanupSmartTypography

    // Presentation
    case syntaxHighlighting
    case showInvisibles
    case highlightGremlins
    case lineNumbers
}

extension MarkdownEditingFeature {
    /// Built-in defaults when the host has not bound a preference.
    public var defaultEnabled: Bool {
        switch self {
        case .characterPairing,
             .htmlTagClosing,
             .codeFencePairing,
             .listContinuation,
             .emptyItemCleanup,
             .numberedListRenumber,
             .blockquoteContinuation,
             .indentOutdent,
             .tabIndentsListItems,
             .smartURLPaste,
             .smartListPaste,
             .imageDrop,
             .boldItalic,
             .listMarkerCycle,
             .headingLevel,
             .blockquoteLevel,
             .markdownLink,
             .htmlComment,
             .magicReferenceLink,
             .magicFootnote,
             .moveBlock,
             .semanticSelection,
             .taskLists,
             .checkboxClick,
             .tabMagicLink,
             .referenceCompletion,
             .footnoteCompletion,
             .criticMarkup,
             .cleanupLists,
             .cleanupParagraphs,
             .cleanupTables,
             .cleanupSmartTypography,
             .headerContinuation,
             .tableRowContinuation,
             .multipleCursors:
            return true
        case .bracePairing,
             .highlightWrap,
             .strikethroughWrap,
             .softTabs,
             .wikiCompletion,
             .syntaxHighlighting,
             .showInvisibles,
             .highlightGremlins,
             .lineNumbers,
             .tableEditing:
            return false
        }
    }
}
