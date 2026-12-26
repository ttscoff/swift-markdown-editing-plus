import AppKit

/// Coordinates feature flags and the pure editing engine for an `NSTextView`.
@MainActor
public final class MarkdownEditingController: NSObject {
    public var configuration: MarkdownEditingConfiguration {
        didSet {
            if oldValue !== configuration {
                oldValue.setCaretDisplayHandler(nil)
            }
            connectCaretDisplay()
            (textView as? MarkdownTextView)?.refreshCaretChrome()
            scheduleHighlight()
            updateCodeSpellingExclusion()
        }
    }

    public weak var delegate: MarkdownEditingDelegate?
    public weak var textView: NSTextView?
    /// Saved document this editor is editing. Image drops are relative to its directory.
    /// Nil means the document has not been saved, so dropped images use an absolute path.
    public var documentURL: URL?

    private var selectionStack: [NSRange] = []
    var multiCursor: [MultiCursor] = []
    var multiCursorPrimary: Int = 0
    var updatingMultiCursor = false
    var multiCursorBurst: MultiCursorBurst?
    private var selectionLevel: SemanticSelection.Level = .caret
    /// Last range set by semantic expand/shrink; used to detect external selection moves.
    private var lastSemanticRange: NSRange?
    private var renumberWorkItem: DispatchWorkItem?
    private var defaultsObserver: NSObjectProtocol?
    private var textDidChangeObserver: NSObjectProtocol?
    private var highlighter: MarkdownSyntaxHighlighter?
    private var invisibles: InvisiblesHighlighter?
    private var focusHighlighter: FocusModeHighlighter?
    private var lineNumberRuler: LineNumberRulerView?
    /// Text-container inset to restore when typewriter mode turns off.
    private var typewriterBaseTextInset: NSSize?
    private var typewriterFrameObserver: NSObjectProtocol?
    /// Host spelling settings captured the moment the caret enters code.
    private var spellingHostPreferences: SpellingHostPreferences?
    private var spellingSuppressedForCode = false
    /// Markdown for a drop of files. Nil or blank keeps the image-drop default.
    public var fileDropMarkdown: (([URL]) -> String?)?

    /// Syntax palette. Assign this, or load `MarkdownSyntaxHighlighter.Colors(themeFile:)`,
    /// to recolor headings, emphasis, code, links, quotes, lists, and fences.
    public var syntaxColors: MarkdownSyntaxHighlighter.Colors = .default {
        didSet {
            guard oldValue != syntaxColors else { return }
            highlighter?.colors = syntaxColors
            scheduleHighlight()
        }
    }

    /// Stable editor face for syntax presentation (heading sizes, plain runs).
    /// Set this when the host changes the text view’s theme font so caret position
    /// inside an H1 cannot become the document-wide base size.
    public var presentationBaseFont: NSFont? {
        didSet {
            highlighter?.presentationBaseFont = presentationBaseFont
            scheduleHighlight()
        }
    }

    /// Dims all text outside the current sentence or paragraph.
    public var focusMode: MarkdownFocusMode = .off {
        didSet {
            guard oldValue != focusMode else { return }
            scheduleHighlight()
        }
    }

    /// Foreground used for text outside the focused sentence or paragraph.
    public var focusDimColor: NSColor = FocusModeHighlighter.standardDimColor {
        didSet {
            focusHighlighter?.dimColor = focusDimColor
            if focusMode != .off {
                scheduleHighlight()
            }
        }
    }

    /// Keeps the caret line at the top (~20%), middle, or bottom (~20%) of the viewport.
    public var typewriterMode: MarkdownTypewriterMode = .off {
        didSet {
            guard oldValue != typewriterMode else { return }
            installTypewriterFrameObserverIfNeeded()
            applyTypewriterScrolling()
        }
    }

    public init(configuration: MarkdownEditingConfiguration = .init()) {
        self.configuration = configuration
        super.init()
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.scheduleHighlight()
            }
        }
    }

    deinit {
        if let defaultsObserver {
            NotificationCenter.default.removeObserver(defaultsObserver)
        }
        if let textDidChangeObserver {
            NotificationCenter.default.removeObserver(textDidChangeObserver)
        }
        if let typewriterFrameObserver {
            NotificationCenter.default.removeObserver(typewriterFrameObserver)
        }
    }

    public func attach(to textView: NSTextView) {
        if let textDidChangeObserver {
            NotificationCenter.default.removeObserver(textDidChangeObserver)
            self.textDidChangeObserver = nil
        }
        self.textView = textView
        textView.allowsUndo = true
        // Plain typing (super.insertText) never goes through apply() — refresh
        // presentation on every document change so new headings/emphasis keep up.
        textDidChangeObserver = NotificationCenter.default.addObserver(
            forName: NSText.didChangeNotification,
            object: textView,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.scheduleHighlight()
                self?.scrollTypewriterCaretIfNeeded()
            }
        }
        scheduleHighlight()
        installTypewriterFrameObserverIfNeeded()
        applyTypewriterScrolling()
        connectCaretDisplay()
    }

    private func connectCaretDisplay() {
        configuration.setCaretDisplayHandler { [weak self] in
            Task { @MainActor in
                (self?.textView as? MarkdownTextView)?.refreshCaretChrome()
            }
        }
    }

    // MARK: - Context

    func context() -> EditingContext? {
        guard let textView else { return nil }
        var style = configuration.resolvedStyle()
        if enabled(.softTabs) {
            switch style.indentMode {
            case .tabs, .detectFromDocument:
                style.indentMode = .spaces(style.tabWidth)
            case .spaces:
                break
            }
        }
        return EditingContext(
            text: textView.string,
            selectedRange: textView.selectedRange(),
            style: style
        )
    }

    func enabled(_ feature: MarkdownEditingFeature) -> Bool {
        configuration.isEnabled(feature)
    }

    private func newlineOptions() -> NewlineBehavior.Options {
        NewlineBehavior.Options(
            codeFencePairing: enabled(.codeFencePairing),
            listContinuation: enabled(.listContinuation),
            emptyItemCleanup: enabled(.emptyItemCleanup),
            blockquoteContinuation: enabled(.blockquoteContinuation),
            headerContinuation: enabled(.headerContinuation),
            tableRowContinuation: enabled(.tableRowContinuation)
        )
    }

    /// Inserts `markdown` at a UTF-16 index as one undoable edit. The caret ends after it.
    @discardableResult
    public func insertMarkdown(_ markdown: String, at location: Int) -> Bool {
        guard let textView else { return false }
        let length = (textView.string as NSString).length
        let index = min(max(0, location), length)
        return apply(TextEdit.insert(markdown, at: index))
    }

    @discardableResult
    private func apply(_ edit: TextEdit?) -> Bool {
        guard let edit, let textView else { return false }
        if edit.replacement.isEmpty, edit.range.length == 0,
           edit.selectedRange.length >= 0,
           edit.range.location == edit.selectedRange.location || edit.range.length == 0 {
            // Pure selection / cursor move
            if edit.range.length == 0 && edit.replacement.isEmpty {
                revealSelection(edit.selectedRange, in: textView)
                return true
            }
        }
        let storageLength = (textView.string as NSString).length
        guard edit.range.location >= 0,
              NSMaxRange(edit.range) <= storageLength else {
            return false
        }
        let allowed = textView.shouldChangeText(in: edit.range, replacementString: edit.replacement)
        if allowed {
            textView.replaceCharacters(in: edit.range, with: edit.replacement)
        } else if let storage = textView.textStorage {
            // Some hosting setups reject large shouldChangeText ranges; force the edit.
            storage.replaceCharacters(in: edit.range, with: edit.replacement)
        } else {
            return false
        }
        let newLength = (textView.string as NSString).length
        let cursor = min(max(0, edit.selectedRange.location), newLength)
        let selLen = min(edit.selectedRange.length, max(0, newLength - cursor))
        revealSelection(NSRange(location: cursor, length: selLen), in: textView)
        if allowed {
            textView.didChangeText()
        } else {
            // Force path skipped shouldChangeText/didChangeText pairing — notify manually.
            NotificationCenter.default.post(name: NSText.didChangeNotification, object: textView)
            textView.delegate?.textDidChange?(Notification(name: NSText.didChangeNotification, object: textView))
        }
        scheduleRenumberIfNeeded()
        scheduleHighlight()
        return true
    }

    /// Updates the selection and scrolls so the caret/selection is on screen.
    /// Host apps shouldn't need to wire this for library-driven jumps.
    private func revealSelection(_ range: NSRange, in textView: NSTextView) {
        textView.setSelectedRange(range)
        if typewriterMode != .off {
            applyTypewriterScrolling()
        } else {
            textView.scrollRangeToVisible(range)
        }
    }

    // MARK: - Handlers

    public func handleInsert(_ string: String) -> Bool {
        guard let context = context() else { return false }
        if enabled(.htmlTagClosing),
           let edit = HTMLTagClosing.edit(inserting: string, in: context) {
            return apply(edit)
        }
        let options = CharacterPairing.Options(
            enableStandardPairs: enabled(.characterPairing),
            enableBracePairing: enabled(.bracePairing),
            enableHighlightWrap: enabled(.highlightWrap),
            enableStrikethroughWrap: enabled(.strikethroughWrap),
            enableWikiLinkPairing: enabled(.wikiLinkPairing),
            enableCodeFenceWrap: enabled(.codeFencePairing),
            enableMathWrap: enabled(.mathWrap),
            enableFenceWrapCaretOnOpener: enabled(.fenceWrapCaretOnOpener)
        )
        guard options.enableStandardPairs
            || options.enableBracePairing
            || options.enableHighlightWrap
            || options.enableStrikethroughWrap
            || options.enableWikiLinkPairing
            || options.enableCodeFenceWrap
            || options.enableMathWrap else {
            return false
        }
        return apply(CharacterPairing.edit(inserting: string, in: context, options: options))
    }

    public func handleDeleteBackward() -> Bool {
        guard enabled(.characterPairing), let context = context() else { return false }
        let options = CharacterPairing.Options(
            enableStandardPairs: enabled(.characterPairing),
            enableBracePairing: enabled(.bracePairing),
            enableHighlightWrap: false,
            enableStrikethroughWrap: false
        )
        return apply(CharacterPairing.deleteBackward(in: context, options: options))
    }

    public func handleNewline() -> Bool {
        guard let context = context() else { return false }
        if enabled(.tableEditing), let edit = TableEditing.newline(in: context) {
            return apply(edit)
        }
        return apply(NewlineBehavior.edit(in: context, options: newlineOptions()))
    }

    public func handleTab(backtab: Bool) -> Bool {
        guard let context = context() else { return false }

        if enabled(.tableEditing),
           let edit = TableEditing.tab(in: context, backtab: backtab) {
            return apply(edit)
        }

        if enabled(.tabMagicLink),
           let edit = MagicLinks.tabMagicLink(in: context, backtab: backtab) {
            if multiCursorIsActive() {
                clearMultiCursor()
            }
            return apply(edit)
        }

        return indentOrOutdent(backtab: backtab)
    }

    /// Moves the caret's column when table editing is on and the caret is in a table.
    /// False outside a table, so the chord can still indent.
    private func moveTableColumn(right: Bool) -> Bool {
        guard enabled(.tableEditing), let context = context() else { return false }
        guard let edit = TableEditing.moveColumn(in: context, right: right) else { return false }
        if multiCursorIsActive() {
            clearMultiCursor()
        }
        return apply(edit)
    }

    /// Indent / outdent without Tab’s magic-link completion.
    private func indentOrOutdent(backtab: Bool) -> Bool {
        guard enabled(.indentOutdent), let context = context() else { return false }
        if multiCursorIsActive() {
            clearMultiCursor()
        }
        return apply(
            IndentBehavior.tabEdit(
                in: context,
                outdent: backtab,
                listItemTabIndent: enabled(.tabIndentsListItems)
            )
        )
    }

    public func handlePaste(clipboard: String, isURL: Bool = false) -> Bool {
        guard let context = context() else { return false }
        if enabled(.smartURLPaste) {
            if isURL || clipboard.contains("://") {
                if let edit = PasteBehavior.urlPaste(url: clipboard, in: context) {
                    return apply(quoting(edit, in: context))
                }
            }
        }
        if enabled(.smartListPaste) {
            if let edit = PasteBehavior.listPaste(clipboard: clipboard, in: context) {
                return apply(quoting(edit, in: context))
            }
        }
        if enabled(.blockquotePaste),
           let edit = PasteBehavior.blockquotePaste(clipboard: clipboard, in: context) {
            return apply(edit)
        }
        return false
    }

    /// Inserts Markdown converted from clipboard HTML. Inline-only HTML returns false.
    public func handleHTMLPaste(_ html: String) -> Bool {
        guard enabled(.smartHTMLPaste), let context = context() else { return false }
        guard let markdown = HTMLPaste.markdown(
            from: html,
            bullet: context.style.unorderedBullet.rawValue
        ) else { return false }
        let end = context.selectedRange.location + (markdown as NSString).length
        let edit = TextEdit(
            range: context.selectedRange,
            replacement: markdown,
            selectedRange: NSRange(location: end, length: 0)
        )
        return apply(quoting(edit, in: context))
    }

    /// Prefixes later lines when a multi-line replacement lands on a blockquote.
    private func quoting(_ edit: TextEdit, in context: EditingContext) -> TextEdit {
        guard enabled(.blockquotePaste),
              let quoted = PasteBehavior.blockquotePaste(clipboard: edit.replacement, in: context) else {
            return edit
        }
        var result = edit
        result.replacement = quoted.replacement
        result.selectedRange = NSRange(
            location: edit.range.location + (quoted.replacement as NSString).length,
            length: 0
        )
        return result
    }

    /// False when `selector` is not a command here, or its feature is off.
    /// Full cleanup has no feature and stays allowed.
    private func commandFeatureAllows(_ selector: Selector) -> Bool {
        switch selector {
        case #selector(MarkdownTextView.toggleBoldface(_:)),
             #selector(MarkdownTextView.markdownToggleBold(_:)),
             #selector(MarkdownTextView.toggleItalics(_:)),
             #selector(MarkdownTextView.markdownToggleItalic(_:)):
            return enabled(.boldItalic)
        case #selector(MarkdownTextView.markdownCycleListMarker(_:)):
            return enabled(.listMarkerCycle)
        case #selector(MarkdownTextView.markdownInsertLink(_:)),
             #selector(MarkdownTextView.markdownInsertImage(_:)):
            return enabled(.markdownLink)
        case #selector(MarkdownTextView.markdownInsertHTMLComment(_:)):
            return enabled(.htmlComment)
        case #selector(MarkdownTextView.markdownIncreaseHeading(_:)),
             #selector(MarkdownTextView.markdownDecreaseHeading(_:)):
            return enabled(.headingLevel)
        case #selector(MarkdownTextView.markdownIncreaseBlockquote(_:)),
             #selector(MarkdownTextView.markdownDecreaseBlockquote(_:)):
            return enabled(.blockquoteLevel)
        case #selector(MarkdownTextView.markdownToggleTask(_:)):
            return enabled(.taskLists)
        case #selector(MarkdownTextView.markdownMoveBlockDown(_:)),
             #selector(MarkdownTextView.markdownMoveBlockUp(_:)):
            return enabled(.moveBlock)
        case #selector(MarkdownTextView.markdownExpandSelection(_:)),
             #selector(MarkdownTextView.markdownShrinkSelection(_:)):
            return enabled(.semanticSelection)
        case #selector(MarkdownTextView.markdownMagicReference(_:)):
            return enabled(.magicReferenceLink)
        case #selector(MarkdownTextView.markdownMagicFootnote(_:)):
            return enabled(.magicFootnote)
        case #selector(MarkdownTextView.markdownCriticAddition(_:)),
             #selector(MarkdownTextView.markdownCriticDeletion(_:)),
             #selector(MarkdownTextView.markdownCriticHighlight(_:)),
             #selector(MarkdownTextView.markdownCriticComment(_:)),
             #selector(MarkdownTextView.markdownCriticSubstitution(_:)),
             #selector(MarkdownTextView.markdownAcceptCritic(_:)),
             #selector(MarkdownTextView.markdownRejectCritic(_:)),
             #selector(MarkdownTextView.markdownAcceptAllCritic(_:)),
             #selector(MarkdownTextView.markdownRejectAllCritic(_:)):
            return enabled(.criticMarkup)
        case #selector(MarkdownTextView.markdownCleanupLists(_:)):
            return enabled(.cleanupLists)
        case #selector(MarkdownTextView.markdownCleanupParagraphs(_:)):
            return enabled(.cleanupParagraphs)
        case #selector(MarkdownTextView.markdownCleanupTables(_:)):
            return enabled(.cleanupTables)
        case #selector(MarkdownTextView.markdownCleanupSmartTypography(_:)):
            return enabled(.cleanupSmartTypography)
        case #selector(MarkdownTextView.markdownCleanupFull(_:)):
            return true
        default:
            return false
        }
    }

    public func handleCommand(_ selector: Selector) -> Bool {
        guard commandFeatureAllows(selector), let context = context() else { return false }
        if multiCursorIsActive() {
            clearMultiCursor()
        }
        switch selector {
        case #selector(MarkdownTextView.toggleBoldface(_:)), #selector(MarkdownTextView.markdownToggleBold(_:)):
            guard enabled(.boldItalic) else { return false }
            return apply(EmphasisBehavior.toggleBold(in: context))
        case #selector(MarkdownTextView.toggleItalics(_:)), #selector(MarkdownTextView.markdownToggleItalic(_:)):
            guard enabled(.boldItalic) else { return false }
            return apply(EmphasisBehavior.toggleItalic(in: context))
        case #selector(MarkdownTextView.markdownCycleListMarker(_:)):
            guard enabled(.listMarkerCycle) else { return false }
            return apply(ListMarkerCycle.cycle(in: context))
        case #selector(MarkdownTextView.markdownInsertLink(_:)):
            guard enabled(.markdownLink) else { return false }
            return apply(EmphasisBehavior.insertMarkdownLink(in: context))
        case #selector(MarkdownTextView.markdownInsertImage(_:)):
            guard enabled(.markdownLink) else { return false }
            return apply(EmphasisBehavior.insertMarkdownLink(in: context, image: true))
        case #selector(MarkdownTextView.markdownInsertHTMLComment(_:)):
            guard enabled(.htmlComment) else { return false }
            return apply(HTMLComment.insert(in: context))
        case #selector(MarkdownTextView.markdownIncreaseHeading(_:)):
            guard enabled(.headingLevel) else { return false }
            return apply(EmphasisBehavior.adjustHeadingLevel(in: context, delta: 1))
        case #selector(MarkdownTextView.markdownDecreaseHeading(_:)):
            guard enabled(.headingLevel) else { return false }
            return apply(EmphasisBehavior.adjustHeadingLevel(in: context, delta: -1))
        case #selector(MarkdownTextView.markdownIncreaseBlockquote(_:)):
            guard enabled(.blockquoteLevel) else { return false }
            _ = apply(BlockquoteBehavior.adjustLevel(in: context, delta: 1))
            return true
        case #selector(MarkdownTextView.markdownDecreaseBlockquote(_:)):
            guard enabled(.blockquoteLevel) else { return false }
            _ = apply(BlockquoteBehavior.adjustLevel(in: context, delta: -1))
            return true
        case #selector(MarkdownTextView.markdownToggleTask(_:)):
            guard enabled(.taskLists) else { return false }
            return apply(TaskLists.toggleMarker(in: context))
        case #selector(MarkdownTextView.markdownMoveBlockDown(_:)):
            guard enabled(.moveBlock) else { return false }
            return apply(MoveBlock.move(in: context, down: true))
        case #selector(MarkdownTextView.markdownMoveBlockUp(_:)):
            guard enabled(.moveBlock) else { return false }
            return apply(MoveBlock.move(in: context, down: false))
        case #selector(MarkdownTextView.markdownExpandSelection(_:)):
            guard enabled(.semanticSelection) else { return false }
            return expandSelection()
        case #selector(MarkdownTextView.markdownShrinkSelection(_:)):
            guard enabled(.semanticSelection) else { return false }
            return shrinkSelection()
        case #selector(MarkdownTextView.markdownMagicReference(_:)):
            guard enabled(.magicReferenceLink) else { return false }
            return apply(MagicLinks.handle(kind: .reference, in: context))
        case #selector(MarkdownTextView.markdownMagicFootnote(_:)):
            guard enabled(.magicFootnote) else { return false }
            return apply(MagicLinks.handle(kind: .footnote, in: context))
        case #selector(MarkdownTextView.markdownCriticAddition(_:)):
            guard enabled(.criticMarkup) else { return false }
            return apply(CriticMarkup.wrap(.addition, in: context))
        case #selector(MarkdownTextView.markdownCriticDeletion(_:)):
            guard enabled(.criticMarkup) else { return false }
            return apply(CriticMarkup.wrap(.deletion, in: context))
        case #selector(MarkdownTextView.markdownCriticHighlight(_:)):
            guard enabled(.criticMarkup) else { return false }
            return apply(CriticMarkup.wrap(.highlight, in: context))
        case #selector(MarkdownTextView.markdownCriticComment(_:)):
            guard enabled(.criticMarkup) else { return false }
            return apply(CriticMarkup.wrap(.comment, in: context))
        case #selector(MarkdownTextView.markdownCriticSubstitution(_:)):
            guard enabled(.criticMarkup) else { return false }
            return apply(CriticMarkup.wrap(.substitution, in: context))
        case #selector(MarkdownTextView.markdownAcceptCritic(_:)):
            guard enabled(.criticMarkup) else { return false }
            return apply(CriticMarkup.accept(in: context))
        case #selector(MarkdownTextView.markdownRejectCritic(_:)):
            guard enabled(.criticMarkup) else { return false }
            return apply(CriticMarkup.reject(in: context))
        case #selector(MarkdownTextView.markdownAcceptAllCritic(_:)):
            guard enabled(.criticMarkup) else { return false }
            return apply(CriticMarkup.acceptAll(in: context))
        case #selector(MarkdownTextView.markdownRejectAllCritic(_:)):
            guard enabled(.criticMarkup) else { return false }
            return apply(CriticMarkup.rejectAll(in: context))
        case #selector(MarkdownTextView.markdownCleanupLists(_:)):
            guard enabled(.cleanupLists) else { return false }
            return apply(CleanupCommands.cleanupLists(in: context))
        case #selector(MarkdownTextView.markdownCleanupParagraphs(_:)):
            guard enabled(.cleanupParagraphs) else { return false }
            return apply(CleanupCommands.cleanupParagraphs(in: context))
        case #selector(MarkdownTextView.markdownCleanupTables(_:)):
            guard enabled(.cleanupTables) else { return false }
            return apply(CleanupCommands.cleanupTables(in: context))
        case #selector(MarkdownTextView.markdownCleanupSmartTypography(_:)):
            guard enabled(.cleanupSmartTypography) else { return false }
            return apply(CleanupCommands.cleanupSmartTypography(in: context))
        case #selector(MarkdownTextView.markdownCleanupFull(_:)):
            return apply(CleanupCommands.cleanupFull(in: context))
        default:
            return false
        }
    }

    public func handleKeyDown(_ event: NSEvent) -> Bool {
        for command in MarkdownEditingCommand.allCases {
            guard configuration.shortcuts(for: command).contains(where: { $0.matches(event) }) else {
                continue
            }
            if perform(command) {
                return true
            }
        }
        return false
    }

    private func perform(_ command: MarkdownEditingCommand) -> Bool {
        switch command {
        case .bold:
            return handleCommand(#selector(MarkdownTextView.markdownToggleBold(_:)))
        case .italic:
            return handleCommand(#selector(MarkdownTextView.markdownToggleItalic(_:)))
        case .link:
            return handleCommand(#selector(MarkdownTextView.markdownInsertLink(_:)))
        case .image:
            return handleCommand(#selector(MarkdownTextView.markdownInsertImage(_:)))
        case .htmlComment:
            return handleCommand(#selector(MarkdownTextView.markdownInsertHTMLComment(_:)))
        case .indent:
            return indentOrOutdent(backtab: false)
        case .outdent:
            return indentOrOutdent(backtab: true)
        case .indentByArrow:
            if moveTableColumn(right: true) { return true }
            return handleTab(backtab: false)
        case .outdentByArrow:
            if moveTableColumn(right: false) { return true }
            return handleTab(backtab: true)
        case .commandReturn:
            clearMultiCursor()
            guard let context = context() else { return false }
            if enabled(.tableEditing), let edit = TableEditing.commandReturn(in: context) {
                return apply(edit)
            }
            return apply(NewlineBehavior.commandReturn(in: context, options: newlineOptions()))
        case .blankLineAbove:
            clearMultiCursor()
            guard let context = context() else { return false }
            if enabled(.tableEditing), let edit = TableEditing.insertRow(in: context, above: true) {
                return apply(edit)
            }
            return apply(NewlineBehavior.commandShiftReturn(in: context))
        case .cycleListMarker:
            return handleCommand(#selector(MarkdownTextView.markdownCycleListMarker(_:)))
        case .splitIntoLines:
            return splitSelectionIntoLines()
        case .increaseHeading:
            return handleCommand(#selector(MarkdownTextView.markdownIncreaseHeading(_:)))
        case .decreaseHeading:
            return handleCommand(#selector(MarkdownTextView.markdownDecreaseHeading(_:)))
        case .increaseBlockquote:
            return handleCommand(#selector(MarkdownTextView.markdownIncreaseBlockquote(_:)))
        case .decreaseBlockquote:
            return handleCommand(#selector(MarkdownTextView.markdownDecreaseBlockquote(_:)))
        case .toggleTask:
            return handleCommand(#selector(MarkdownTextView.markdownToggleTask(_:)))
        case .markTaskDone:
            return markTasksDone()
        case .moveBlockUp:
            return handleCommand(#selector(MarkdownTextView.markdownMoveBlockUp(_:)))
        case .moveBlockDown:
            return handleCommand(#selector(MarkdownTextView.markdownMoveBlockDown(_:)))
        case .nextSentence:
            return moveSentence(forward: true)
        case .previousSentence:
            return moveSentence(forward: false)
        case .expandSelection:
            return handleCommand(#selector(MarkdownTextView.markdownExpandSelection(_:)))
        case .shrinkSelection:
            return handleCommand(#selector(MarkdownTextView.markdownShrinkSelection(_:)))
        case .magicReference:
            return handleCommand(#selector(MarkdownTextView.markdownMagicReference(_:)))
        case .magicFootnote:
            return handleCommand(#selector(MarkdownTextView.markdownMagicFootnote(_:)))
        }
    }

    /// Checks the task lines covered by the selection. Declines when the feature
    /// is off or the selection covers no task, so another binding can take ⌘D.
    private func markTasksDone() -> Bool {
        guard enabled(.markTaskDone), let context = context() else { return false }
        guard let edit = TaskLists.markDone(in: context) else { return false }
        clearMultiCursor()
        return apply(edit)
    }

    /// Consumes the key while the feature is on, including when the caret is
    /// already on the first or last sentence and has nowhere to go.
    private func moveSentence(forward: Bool) -> Bool {
        guard enabled(.sentenceNavigation), let context = context() else { return false }
        clearMultiCursor()
        if let edit = forward
            ? SentenceNavigation.moveForward(in: context)
            : SentenceNavigation.moveBackward(in: context) {
            _ = apply(edit)
        }
        return true
    }

    public func handleMouseDown(at characterIndex: Int) -> Bool {
        guard enabled(.checkboxClick), let context = context() else { return false }
        return apply(TaskLists.toggleCheckbox(at: characterIndex, in: context))
    }

    /// Partial-word range for AppKit completion, or `NSNotFound` when inactive.
    public func rangeForUserCompletion() -> NSRange {
        guard let textView else {
            return NSRange(location: NSNotFound, length: 0)
        }
        let selection = textView.selectedRange()
        guard selection.length == 0 else {
            return NSRange(location: NSNotFound, length: 0)
        }
        if enabled(.fenceLanguageCompletion) {
            let fence = FenceLanguageCompletion.context(
                in: textView.string,
                at: selection.location
            )
            if fence.isActive {
                return fence.range
            }
        }
        let context = ReferenceLinkCompletion.context(
            in: textView.string,
            at: selection.location
        )
        guard completionIsEnabled(context.kind) else {
            return NSRange(location: NSNotFound, length: 0)
        }
        return context.range
    }

    public func completions(forPartialWordRange charRange: NSRange) -> [String]? {
        guard let textView else { return nil }
        let text = textView.string
        let ns = text as NSString
        guard charRange.location != NSNotFound,
              NSMaxRange(charRange) <= ns.length else {
            return nil
        }
        let query = ns.substring(with: charRange)
        if enabled(.fenceLanguageCompletion) {
            let fence = FenceLanguageCompletion.context(in: text, at: NSMaxRange(charRange))
            if fence.isActive, fence.range == charRange {
                return FenceLanguageCompletion.candidates(query: query)
            }
            let atSelection = FenceLanguageCompletion.context(
                in: text,
                at: textView.selectedRange().location
            )
            if atSelection.isActive {
                return FenceLanguageCompletion.candidates(query: query)
            }
        }
        let caret = NSMaxRange(charRange)
        let context = ReferenceLinkCompletion.context(in: text, at: caret)
        guard context.kind != .none, context.range == charRange else {
            // Fall back: trust AppKit's range if our context matches the query end.
            let atSelection = ReferenceLinkCompletion.context(
                in: text,
                at: textView.selectedRange().location
            )
            guard completionIsEnabled(atSelection.kind) else { return nil }
            return candidates(for: atSelection, query: query, in: text)
        }
        guard completionIsEnabled(context.kind) else { return nil }
        return candidates(for: context, query: query, in: text)
    }

    /// Whether the caret is in a completion context that should show a popup.
    public func shouldOfferLinkCompletion() -> Bool {
        guard let textView else { return false }
        let location = textView.selectedRange().location
        if enabled(.fenceLanguageCompletion),
           FenceLanguageCompletion.context(in: textView.string, at: location).isActive {
            return true
        }
        let context = ReferenceLinkCompletion.context(
            in: textView.string,
            at: location
        )
        return completionIsEnabled(context.kind)
    }

    /// Inserts the `: ` that finishes a footnote definition after the id is in place.
    public func applyFootnoteDefinitionTrailer(at caret: Int) {
        guard enabled(.footnoteCompletion), let textView else { return }
        _ = apply(ReferenceLinkCompletion.definitionTrailer(in: textView.string, at: caret))
    }

    /// Adjusts the accepted completion word (adds closing `]` / `]]` when needed).
    public func finalizeCompletionWord(
        _ word: String,
        forPartialWordRange charRange: NSRange,
        isFinal: Bool,
        movement: Int,
        isAutocompleting _: Bool
    ) -> String? {
        // AppKit accepts the highlighted item inside `complete(_:)`, so that
        // session still has to append the closer.
        guard isFinal, !word.isEmpty, let textView else { return nil }
        let choose =
            movement == NSReturnTextMovement
            || movement == NSTabTextMovement
            || movement == NSOtherTextMovement
        guard choose else { return nil }

        let text = textView.string
        let ns = text as NSString
        guard charRange.location != NSNotFound, NSMaxRange(charRange) <= ns.length else {
            return nil
        }
        if enabled(.fenceLanguageCompletion) {
            let fence = FenceLanguageCompletion.context(in: text, at: NSMaxRange(charRange))
            if fence.isActive, NSEqualRanges(fence.range, charRange) {
                return word
            }
        }
        let context = ReferenceLinkCompletion.context(in: text, at: NSMaxRange(charRange))
        guard context.kind != .none, NSEqualRanges(context.range, charRange) else {
            return nil
        }

        var end = NSMaxRange(charRange)
        let selected = textView.selectedRange()
        if selected.length > 0,
           selected.location >= charRange.location,
           selected.location <= end,
           NSMaxRange(selected) <= ns.length {
            end = max(end, NSMaxRange(selected))
        }

        switch context.kind {
        case .usage, .definition:
            let hasCloser = end < ns.length && ns.character(atUTF16Offset: end) == "]"
            return ReferenceLinkCompletion.insertion(for: word, hasClosingBracket: hasCloser)
        case .footnoteUsage, .footnoteDefinition:
            let hasCloser = end < ns.length && ns.character(atUTF16Offset: end) == "]"
            return ReferenceLinkCompletion.footnoteInsertion(
                for: word,
                hasClosingBracket: hasCloser,
                isDefinition: context.kind == .footnoteDefinition
            )
        case .wiki:
            return ReferenceLinkCompletion.wikiInsertion(for: word, in: text, after: charRange)
        case .none:
            return nil
        }
    }

    private func completionIsEnabled(_ kind: LinkCompletionKind) -> Bool {
        switch kind {
        case .usage, .definition:
            return enabled(.referenceCompletion)
        case .wiki:
            return enabled(.wikiCompletion)
        case .footnoteUsage, .footnoteDefinition:
            return enabled(.footnoteCompletion)
        case .none:
            return false
        }
    }

    private func candidates(
        for context: LinkCompletionContext,
        query: String,
        in text: String
    ) -> [String] {
        switch context.kind {
        case .wiki:
            let titles = delegate?.markdownEditingWikiTitles(prefix: query) ?? []
            return ReferenceLinkCompletion.candidates(
                in: text,
                kind: .wiki,
                query: query,
                wikiTitles: titles
            )
        case .usage, .definition:
            let extra = delegate?.markdownEditingExtraReferenceIDs(prefix: query) ?? []
            return ReferenceLinkCompletion.candidates(
                in: text,
                kind: context.kind,
                query: query,
                extraIDs: extra,
                caret: NSMaxRange(context.range)
            )
        case .footnoteUsage, .footnoteDefinition:
            return ReferenceLinkCompletion.candidates(
                in: text,
                kind: context.kind,
                query: query,
                caret: NSMaxRange(context.range)
            )
        case .none:
            return []
        }
    }

    // MARK: - Selection

    /// Call when the text view's selection changes (click, arrows, etc.).
    /// Clears the expand/shrink ladder if the change didn't come from us.
    private struct SpellingHostPreferences {
        var correction: Bool
        var continuous: Bool
        var grammar: Bool
        var quotes: Bool
        var dashes: Bool
        var replacement: Bool
    }

    /// Turns spelling and substitution off while the caret is in code, and puts them back outside it.
    private func updateCodeSpellingExclusion() {
        guard let textView else { return }
        let suppress = enabled(.codeSpellingExclusion)
            && CodeSpelling.contains(textView.selectedRange(), in: textView.string)
        if suppress {
            guard !spellingSuppressedForCode else { return }
            spellingHostPreferences = SpellingHostPreferences(
                correction: textView.isAutomaticSpellingCorrectionEnabled,
                continuous: textView.isContinuousSpellCheckingEnabled,
                grammar: textView.isGrammarCheckingEnabled,
                quotes: textView.isAutomaticQuoteSubstitutionEnabled,
                dashes: textView.isAutomaticDashSubstitutionEnabled,
                replacement: textView.isAutomaticTextReplacementEnabled
            )
            textView.isAutomaticSpellingCorrectionEnabled = false
            textView.isContinuousSpellCheckingEnabled = false
            textView.isGrammarCheckingEnabled = false
            textView.isAutomaticQuoteSubstitutionEnabled = false
            textView.isAutomaticDashSubstitutionEnabled = false
            textView.isAutomaticTextReplacementEnabled = false
            spellingSuppressedForCode = true
        } else if spellingSuppressedForCode, let saved = spellingHostPreferences {
            textView.isAutomaticSpellingCorrectionEnabled = saved.correction
            textView.isContinuousSpellCheckingEnabled = saved.continuous
            textView.isGrammarCheckingEnabled = saved.grammar
            textView.isAutomaticQuoteSubstitutionEnabled = saved.quotes
            textView.isAutomaticDashSubstitutionEnabled = saved.dashes
            textView.isAutomaticTextReplacementEnabled = saved.replacement
            spellingSuppressedForCode = false
        }
    }

    public func selectionChanged() {
        updateCodeSpellingExclusion()
        noteExternalMultiCursorChange()
        guard let textView else { return }
        // Highlighting runs on text changes. Moving the caret does not, and the
        // next key would otherwise keep the body face until the following paint.
        if enabled(.syntaxHighlighting),
           (textView.string as NSString).length
            <= configuration.resolvedStyle().syntaxHighlightCharacterLimit {
            highlighter?.monospaceTables = enabled(.tableMonospace)
            highlighter?.applyTypingFont(in: textView)
        }
        let current = textView.selectedRange()
        if let last = lastSemanticRange, NSEqualRanges(current, last) {
            return
        }
        resetSemanticSelection()
        if focusMode != .off {
            scheduleHighlight()
        }
        if typewriterMode != .off {
            applyTypewriterScrolling()
        }
    }

    private func installTypewriterFrameObserverIfNeeded() {
        if typewriterMode == .off {
            if let typewriterFrameObserver {
                NotificationCenter.default.removeObserver(typewriterFrameObserver)
                self.typewriterFrameObserver = nil
            }
            return
        }
        guard let clip = textView?.enclosingScrollView?.contentView else { return }
        if typewriterFrameObserver != nil { return }
        // Frame, not bounds: scrolling changes bounds and must not reapply padding.
        clip.postsFrameChangedNotifications = true
        typewriterFrameObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification,
            object: clip,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.applyTypewriterScrolling()
            }
        }
    }

    /// The host changed `textContainerInset`. Typewriter scrolling keeps that
    /// inset as the horizontal base and adds its own vertical padding.
    public func noteHostTextContainerInset() {
        typewriterBaseTextInset = textView?.textContainerInset
        applyTypewriterScrolling()
    }

    /// Recompute typewriter padding after the text view joins a window.
    func refreshTypewriterScrolling() {
        installTypewriterFrameObserverIfNeeded()
        applyTypewriterScrolling()
    }

    private func applyTypewriterScrolling() {
        guard let textView else { return }
        if typewriterBaseTextInset == nil {
            typewriterBaseTextInset = textView.textContainerInset
        }
        let base = typewriterBaseTextInset ?? textView.textContainerInset
        TypewriterScrolling.apply(mode: typewriterMode, to: textView, baseTextInset: base)
        if typewriterMode == .off {
            typewriterBaseTextInset = nil
        }
    }

    private func scrollTypewriterCaretIfNeeded() {
        guard let textView, let fraction = typewriterMode.viewportFraction else { return }
        TypewriterScrolling.scrollCaretLine(in: textView, fraction: fraction)
    }

    private func resetSemanticSelection() {
        selectionStack = []
        selectionLevel = .caret
        lastSemanticRange = nil
    }

    private func expandSelection() -> Bool {
        guard let context = context(), let textView else { return false }
        // If the user moved the caret/selection, restart the ladder from here.
        if let last = lastSemanticRange, !NSEqualRanges(context.selectedRange, last) {
            resetSemanticSelection()
        }
        if context.selectedRange.length == 0 {
            selectionLevel = .caret
        }
        selectionStack.append(context.selectedRange)
        guard let result = SemanticSelection.expand(in: context, from: selectionLevel) else {
            _ = selectionStack.popLast()
            return false
        }
        selectionLevel = result.level
        lastSemanticRange = result.range
        textView.setSelectedRange(result.range)
        return true
    }

    private func shrinkSelection() -> Bool {
        guard let textView else { return false }
        if let last = lastSemanticRange,
           !NSEqualRanges(textView.selectedRange(), last) {
            resetSemanticSelection()
            return false
        }
        guard let result = SemanticSelection.shrink(
            in: context() ?? EditingContext(text: "", selectedRange: .init()),
            stack: selectionStack
        ) else {
            return false
        }
        selectionStack = result.stack
        if let level = SemanticSelection.Level(rawValue: max(0, selectionLevel.rawValue - 1)) {
            selectionLevel = level
        }
        lastSemanticRange = result.range
        textView.setSelectedRange(result.range)
        return true
    }

    // MARK: - Renumber / highlight

    private func scheduleRenumberIfNeeded() {
        guard enabled(.numberedListRenumber) else { return }
        renumberWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.performRenumber()
            }
        }
        renumberWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func performRenumber() {
        guard let context = context(), let textView else { return }
        guard let edit = ListRenumber.renumber(in: context) else { return }
        let selected = textView.selectedRange()
        guard textView.shouldChangeText(in: edit.range, replacementString: edit.replacement) else { return }
        textView.replaceCharacters(in: edit.range, with: edit.replacement)
        let newLen = (textView.string as NSString).length
        textView.setSelectedRange(NSRange(
            location: min(selected.location, newLen),
            length: min(selected.length, max(0, newLen - min(selected.location, newLen)))
        ))
        textView.didChangeText()
        scheduleHighlight()
    }

    private func scheduleHighlight() {
        guard let textView else { return }
        let wantsSyntax = enabled(.syntaxHighlighting)
        let wantsInvisibles = enabled(.showInvisibles) || enabled(.highlightGremlins)
        let wantsFocus = focusMode != .off

        if wantsSyntax || wantsInvisibles || wantsFocus {
            if highlighter == nil {
                highlighter = MarkdownSyntaxHighlighter()
            }
            highlighter?.colors = syntaxColors
            highlighter?.presentationBaseFont = presentationBaseFont ?? textView.font
            highlighter?.monospaceTables = enabled(.tableMonospace)
            if invisibles == nil {
                invisibles = InvisiblesHighlighter()
            }
            if focusHighlighter == nil {
                let highlighter = FocusModeHighlighter()
                highlighter.dimColor = focusDimColor
                focusHighlighter = highlighter
            }
            // Syntax first (owns temporary foreground colors), then focus dims the rest.
            highlighter?.refresh(
                in: textView,
                enabled: wantsSyntax,
                limit: configuration.resolvedStyle().syntaxHighlightCharacterLimit
            )
            invisibles?.refresh(
                in: textView,
                showInvisibles: enabled(.showInvisibles),
                highlightGremlins: enabled(.highlightGremlins)
            )
            focusHighlighter?.refresh(in: textView, mode: focusMode)
        } else {
            highlighter?.clear(in: textView)
            invisibles?.clear(in: textView)
            focusHighlighter?.clear(in: textView)
            // Focus may have left dimmed .foregroundColor when syntax was off.
            if let layoutManager = textView.layoutManager {
                let full = NSRange(location: 0, length: (textView.string as NSString).length)
                layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: full)
            }
        }

        if enabled(.lineNumbers) {
            if lineNumberRuler == nil {
                lineNumberRuler = LineNumberRulerView.install(on: textView)
            }
            lineNumberRuler?.needsDisplay = true
        } else if lineNumberRuler != nil {
            LineNumberRulerView.uninstall(from: textView)
            lineNumberRuler = nil
        }
    }

}
