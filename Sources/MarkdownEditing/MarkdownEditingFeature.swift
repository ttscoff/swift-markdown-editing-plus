import Foundation

/// Independent Markdown editing behaviors that can be enabled or disabled.
public enum MarkdownEditingFeature: String, CaseIterable, Sendable, Hashable {
    // Typing
    case characterPairing
    case htmlTagClosing
    case bracePairing
    case highlightWrap
    case strikethroughWrap
    /// Typing `$` wraps a selection as inline math, or as a `$$` block when the selection covers more than one line or a whole line.
    case mathWrap
    case codeFencePairing
    /// After a backtick wrap, the caret sits at the end of the opening fence so a language can be typed.
    case fenceWrapCaretOnOpener
    case listContinuation
    case emptyItemCleanup
    case numberedListRenumber
    case blockquoteContinuation
    /// A multi-line paste on a blockquote line keeps that line's `>` prefix.
    case blockquotePaste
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
    /// Clipboard HTML with block structure pastes as Markdown. Inline-only HTML stays plain text.
    case smartHTMLPaste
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
    /// ⌥⌘→ / ⌥⌘← move the caret by sentence.
    case sentenceNavigation
    case semanticSelection

    // nvALT extras
    case taskLists
    /// ⌘D checks the task lines in the selection, or clears them when every box is already checked.
    case markTaskDone
    case checkboxClick
    case tabMagicLink
    case referenceCompletion
    case footnoteCompletion
    case wikiCompletion
    /// Typing a language after an opening fence offers GitHub Linguist names and aliases.
    case fenceLanguageCompletion
    /// Typing `[[` inserts the closing pair and leaves the caret between them.
    case wikiLinkPairing

    // Commands
    case criticMarkup
    case cleanupLists
    case cleanupParagraphs
    case cleanupTables
    case cleanupSmartTypography

    // Presentation
    case syntaxHighlighting
    /// A detected table is drawn in the monospaced code face so padded columns line up.
    case tableMonospace
    case showInvisibles
    case highlightGremlins
    case lineNumbers
    /// Spelling, grammar, and quote substitution stay off inside inline code and fenced code.
    case codeSpellingExclusion
}

extension MarkdownEditingFeature {
    /// Built-in defaults when the host has not bound a preference.
    public var defaultEnabled: Bool {
        switch self {
        case .characterPairing,
             .htmlTagClosing,
             .codeFencePairing,
             .fenceWrapCaretOnOpener,
             .listContinuation,
             .emptyItemCleanup,
             .numberedListRenumber,
             .blockquoteContinuation,
             .blockquotePaste,
             .indentOutdent,
             .tabIndentsListItems,
             .smartURLPaste,
             .smartListPaste,
             .smartHTMLPaste,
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
             .sentenceNavigation,
             .semanticSelection,
             .taskLists,
             .markTaskDone,
             .checkboxClick,
             .tabMagicLink,
             .referenceCompletion,
             .footnoteCompletion,
             .fenceLanguageCompletion,
             .wikiLinkPairing,
             .criticMarkup,
             .cleanupLists,
             .cleanupParagraphs,
             .cleanupTables,
             .cleanupSmartTypography,
             .headerContinuation,
             .tableRowContinuation,
             .multipleCursors,
             .codeSpellingExclusion,
             .tableMonospace:
            return true
        case .bracePairing,
             .highlightWrap,
             .strikethroughWrap,
             .mathWrap,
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
