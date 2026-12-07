import AppKit

/// Coordinates feature flags and the pure editing engine for an `NSTextView`.
@MainActor
public final class MarkdownEditingController: NSObject {
    public var configuration: MarkdownEditingConfiguration {
        didSet { scheduleHighlight() }
    }

    public weak var delegate: MarkdownEditingDelegate?
    public weak var textView: NSTextView?

    private var selectionStack: [NSRange] = []
    private var selectionLevel: SemanticSelection.Level = .caret
    private var renumberWorkItem: DispatchWorkItem?
    private var defaultsObserver: NSObjectProtocol?
    private var highlighter: MarkdownSyntaxHighlighter?
    private var invisibles: InvisiblesHighlighter?
    private var lineNumberRuler: LineNumberRulerView?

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
    }

    public func attach(to textView: NSTextView) {
        self.textView = textView
        textView.allowsUndo = true
        scheduleHighlight()
    }

    // MARK: - Context

    private func context() -> EditingContext? {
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

    private func enabled(_ feature: MarkdownEditingFeature) -> Bool {
        configuration.isEnabled(feature)
    }

    @discardableResult
    private func apply(_ edit: TextEdit?) -> Bool {
        guard let edit, let textView else { return false }
        if edit.replacement.isEmpty, edit.range.length == 0,
           edit.selectedRange.length >= 0,
           edit.range.location == edit.selectedRange.location || edit.range.length == 0 {
            // Pure selection / cursor move
            if edit.range.length == 0 && edit.replacement.isEmpty {
                textView.setSelectedRange(edit.selectedRange)
                return true
            }
        }
        guard textView.shouldChangeText(in: edit.range, replacementString: edit.replacement) else {
            return false
        }
        textView.replaceCharacters(in: edit.range, with: edit.replacement)
        textView.setSelectedRange(edit.selectedRange)
        textView.didChangeText()
        scheduleRenumberIfNeeded()
        scheduleHighlight()
        return true
    }

    // MARK: - Handlers

    public func handleInsert(_ string: String) -> Bool {
        guard let context = context() else { return false }
        let options = CharacterPairing.Options(
            enableStandardPairs: enabled(.characterPairing),
            enableBracePairing: enabled(.bracePairing),
            enableHighlightWrap: enabled(.highlightWrap),
            enableStrikethroughWrap: enabled(.strikethroughWrap)
        )
        guard options.enableStandardPairs
            || options.enableBracePairing
            || options.enableHighlightWrap
            || options.enableStrikethroughWrap else {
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
        let options = NewlineBehavior.Options(
            codeFencePairing: enabled(.codeFencePairing),
            listContinuation: enabled(.listContinuation),
            emptyItemCleanup: enabled(.emptyItemCleanup),
            blockquoteContinuation: enabled(.blockquoteContinuation),
            headerContinuation: enabled(.headerContinuation),
            tableRowContinuation: enabled(.tableRowContinuation)
        )
        return apply(NewlineBehavior.edit(in: context, options: options))
    }

    public func handleTab(backtab: Bool) -> Bool {
        guard let context = context() else { return false }

        if enabled(.tabMagicLink),
           let edit = MagicLinks.tabMagicLink(in: context, backtab: backtab) {
            return apply(edit)
        }

        guard enabled(.indentOutdent) else { return false }
        return apply(IndentBehavior.indent(in: context, outdent: backtab))
    }

    public func handlePaste(clipboard: String, isURL: Bool = false) -> Bool {
        guard let context = context() else { return false }
        if enabled(.smartURLPaste) {
            if isURL || clipboard.contains("://") {
                if let edit = PasteBehavior.urlPaste(url: clipboard, in: context) {
                    return apply(edit)
                }
            }
        }
        if enabled(.smartListPaste) {
            if let edit = PasteBehavior.listPaste(clipboard: clipboard, in: context) {
                return apply(edit)
            }
        }
        return false
    }

    public func handleCommand(_ selector: Selector) -> Bool {
        guard let context = context() else { return false }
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
        case #selector(MarkdownTextView.markdownIncreaseHeading(_:)):
            guard enabled(.headingLevel) else { return false }
            return apply(EmphasisBehavior.adjustHeadingLevel(in: context, delta: 1))
        case #selector(MarkdownTextView.markdownDecreaseHeading(_:)):
            guard enabled(.headingLevel) else { return false }
            return apply(EmphasisBehavior.adjustHeadingLevel(in: context, delta: -1))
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
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers ?? ""

        if flags.contains(.command), !flags.contains(.option), !flags.contains(.control) {
            switch key.lowercased() {
            case "b":
                return handleCommand(#selector(MarkdownTextView.markdownToggleBold(_:)))
            case "i":
                return handleCommand(#selector(MarkdownTextView.markdownToggleItalic(_:)))
            case "k":
                return handleCommand(#selector(MarkdownTextView.markdownInsertLink(_:)))
            default:
                break
            }
        }

        if flags.contains(.command), flags.contains(.shift), key.lowercased() == "l" {
            return handleCommand(#selector(MarkdownTextView.markdownCycleListMarker(_:)))
        }

        if flags.contains(.command), flags.contains(.control) {
            switch event.keyCode {
            case 126: return handleCommand(#selector(MarkdownTextView.markdownMoveBlockUp(_:)))
            case 125: return handleCommand(#selector(MarkdownTextView.markdownMoveBlockDown(_:)))
            case 123: return handleTab(backtab: true)
            case 124: return handleTab(backtab: false)
            default: break
            }
        }

        if flags.contains(.command), flags.contains(.option) {
            switch event.keyCode {
            case 126: return handleCommand(#selector(MarkdownTextView.markdownExpandSelection(_:)))
            case 125: return handleCommand(#selector(MarkdownTextView.markdownShrinkSelection(_:)))
            case 17: return handleCommand(#selector(MarkdownTextView.markdownToggleTask(_:))) // T
            default: break
            }
            if key == "=" || key == "+" {
                return handleCommand(#selector(MarkdownTextView.markdownIncreaseHeading(_:)))
            }
            if key == "-" {
                return handleCommand(#selector(MarkdownTextView.markdownDecreaseHeading(_:)))
            }
        }

        // F6 / F7
        if event.keyCode == 97 {
            return handleCommand(#selector(MarkdownTextView.markdownMagicReference(_:)))
        }
        if event.keyCode == 98 {
            return handleCommand(#selector(MarkdownTextView.markdownMagicFootnote(_:)))
        }

        return false
    }

    public func handleMouseDown(at characterIndex: Int) -> Bool {
        guard enabled(.checkboxClick), let context = context() else { return false }
        return apply(TaskLists.toggleCheckbox(at: characterIndex, in: context))
    }

    public func completions(forPartialWordRange charRange: NSRange) -> [String]? {
        guard let textView else { return nil }
        let text = textView.string as NSString
        guard charRange.location <= text.length else { return nil }
        let prefix = text.substring(with: charRange)

        // Wiki [[
        if enabled(.wikiCompletion), charRange.location >= 2 {
            let before = text.substring(with: NSRange(location: charRange.location - 2, length: 2))
            if before == "[[" {
                return delegate?.markdownEditingWikiTitles(prefix: prefix) ?? []
            }
        }

        if enabled(.referenceCompletion) {
            // Inside [id or definition
            let line = LineHelpers.line(in: textView.string, containing: charRange.location)
            if line.content.contains("["),
               !line.content.contains("[[") {
                var ids = documentReferenceIDs(in: textView.string, prefix: prefix)
                if let extra = delegate?.markdownEditingExtraReferenceIDs(prefix: prefix) {
                    ids.append(contentsOf: extra)
                }
                return Array(Set(ids)).sorted()
            }
        }
        return nil
    }

    // MARK: - Selection

    private func expandSelection() -> Bool {
        guard let context = context(), let textView else { return false }
        selectionStack.append(context.selectedRange)
        guard let result = SemanticSelection.expand(in: context, from: selectionLevel) else {
            _ = selectionStack.popLast()
            return false
        }
        selectionLevel = result.level
        textView.setSelectedRange(result.range)
        return true
    }

    private func shrinkSelection() -> Bool {
        guard let textView else { return false }
        guard let result = SemanticSelection.shrink(in: context() ?? EditingContext(text: "", selectedRange: .init()), stack: selectionStack) else {
            return false
        }
        selectionStack = result.stack
        if let level = SemanticSelection.Level(rawValue: max(0, selectionLevel.rawValue - 1)) {
            selectionLevel = level
        }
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
        if enabled(.syntaxHighlighting)
            || enabled(.showInvisibles)
            || enabled(.highlightGremlins) {
            if highlighter == nil {
                highlighter = MarkdownSyntaxHighlighter()
            }
            if invisibles == nil {
                invisibles = InvisiblesHighlighter()
            }
            highlighter?.refresh(
                in: textView,
                enabled: enabled(.syntaxHighlighting),
                limit: configuration.resolvedStyle().syntaxHighlightCharacterLimit
            )
            invisibles?.refresh(
                in: textView,
                showInvisibles: enabled(.showInvisibles),
                highlightGremlins: enabled(.highlightGremlins)
            )
        } else {
            highlighter?.clear(in: textView)
            invisibles?.clear(in: textView)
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

    private func documentReferenceIDs(in text: String, prefix: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"^\s*\[([^\]^]+)\]:"#, options: .anchorsMatchLines) else {
            return []
        }
        let ns = text as NSString
        var ids: [String] = []
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let id = ns.substring(with: match.range(at: 1))
            if prefix.isEmpty || id.lowercased().hasPrefix(prefix.lowercased()) {
                ids.append(id)
            }
        }
        return ids
    }
}
