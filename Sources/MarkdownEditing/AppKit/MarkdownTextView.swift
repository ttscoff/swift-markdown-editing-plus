import AppKit

/// Drop-in `NSTextView` subclass with Markdown editing behaviors.
open class MarkdownTextView: NSTextView {
    public let markdownController = MarkdownEditingController()

    /// True while invoking `complete(_:)` so AppKit's intermediate "final" insert is ignored.
    private var isAutocompleting = false

    /// Catches F6/F7 before SwiftUI/menu key-equivalent handling can swallow them.
    private var functionKeyMonitor: Any?

    public var markdownConfiguration: MarkdownEditingConfiguration {
        get { markdownController.configuration }
        set { markdownController.configuration = newValue }
    }

    public weak var markdownDelegate: MarkdownEditingDelegate? {
        get { markdownController.delegate }
        set { markdownController.delegate = newValue }
    }

    public override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        commonInit()
    }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    deinit {
        removeFunctionKeyMonitor()
    }

    private func commonInit() {
        allowsUndo = true
        isEditable = true
        isSelectable = true
        markdownController.attach(to: self)
        markdown_associatedController = markdownController
        var dragTypes = registeredDraggedTypes
        if !dragTypes.contains(.fileURL) {
            dragTypes.append(.fileURL)
            registerForDraggedTypes(dragTypes)
        }
    }

    open override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            enclosingScrollView?.contentView.documentCursor = .iBeam
            markdownController.refreshTypewriterScrolling()
            installFunctionKeyMonitor()
        } else {
            removeFunctionKeyMonitor()
        }
    }

    open override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .iBeam)
    }

    open override func layout() {
        super.layout()
        guard let clip = enclosingScrollView?.contentView else { return }
        let height = clip.bounds.height
        // Short documents must still fill the viewport, or the area under the
        // last line is the clip view and the cursor stays an arrow.
        guard height > 1, frame.height + 1 < height, abs(minSize.height - height) > 1 else { return }
        minSize = NSSize(width: minSize.width, height: height)
    }

    private func installFunctionKeyMonitor() {
        removeFunctionKeyMonitor()
        functionKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            guard Self.isMagicFunctionKey(event) else { return event }
            guard self.isFocusedEditor else { return event }
            if self.markdownController.handleKeyDown(event) {
                return nil
            }
            return event
        }
    }

    private func removeFunctionKeyMonitor() {
        if let functionKeyMonitor {
            NSEvent.removeMonitor(functionKeyMonitor)
            self.functionKeyMonitor = nil
        }
    }

    /// True when this text view should receive Markdown function-key shortcuts.
    private var isFocusedEditor: Bool {
        guard let window, window.isKeyWindow else { return false }
        guard let first = window.firstResponder else { return false }
        if first === self { return true }
        if let view = first as? NSView, view.isDescendant(of: self) { return true }
        // Walk the responder chain for hosting/SwiftUI wrappers.
        var responder: NSResponder? = first
        while let current = responder {
            if current === self { return true }
            responder = current.nextResponder
        }
        return false
    }

    private static func isMagicFunctionKey(_ event: NSEvent) -> Bool {
        if event.specialKey == .f6 || event.specialKey == .f7 {
            return true
        }
        // Carbon virtual key codes: F6 = 97, F7 = 98
        if event.keyCode == 97 || event.keyCode == 98 {
            return true
        }
        if let value = event.charactersIgnoringModifiers?.unicodeScalars.first?.value {
            if value == UInt32(NSF6FunctionKey) || value == UInt32(NSF7FunctionKey) {
                return true
            }
        }
        return false
    }

    // MARK: - Typing

    open override func insertText(_ string: Any, replacementRange: NSRange) {
        let text: String
        if let s = string as? String {
            text = s
        } else if let s = string as? NSString {
            text = s as String
        } else if let s = string as? NSAttributedString {
            text = s.string
        } else {
            super.insertText(string, replacementRange: replacementRange)
            scheduleLinkCompletionIfNeeded()
            return
        }
        if markdownController.handleMultiCursorInsert(text) {
            return
        }
        if markdownController.handleInsert(text) {
            scheduleLinkCompletionIfNeeded()
            return
        }
        super.insertText(string, replacementRange: replacementRange)
        scheduleLinkCompletionIfNeeded()
    }

    open override func deleteBackward(_ sender: Any?) {
        if markdownController.handleMultiCursorDeleteBackward() {
            return
        }
        if markdownController.handleDeleteBackward() {
            scheduleLinkCompletionIfNeeded()
            return
        }
        super.deleteBackward(sender)
        scheduleLinkCompletionIfNeeded()
    }

    open override func insertNewline(_ sender: Any?) {
        if markdownController.handleMultiCursorNewline() {
            return
        }
        if markdownController.handleNewline() {
            return
        }
        super.insertNewline(sender)
    }

    open override func insertTab(_ sender: Any?) {
        if markdownController.handleMultiCursorTab() {
            return
        }
        if markdownController.handleTab(backtab: false) {
            return
        }
        super.insertTab(sender)
    }

    open override func insertBacktab(_ sender: Any?) {
        // Shift-tab leaves the session and outdents the primary caret.
        if markdownController.multiCursorIsActive() {
            markdownController.clearMultiCursor()
        }
        if markdownController.handleTab(backtab: true) {
            return
        }
        super.insertBacktab(sender)
    }

    open override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        var types = super.readablePasteboardTypes
        if !types.contains(.fileURL) {
            types.append(.fileURL)
        }
        return types
    }

    open override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard acceptsImageDrop(sender) else { return super.draggingEntered(sender) }
        return .copy
    }

    open override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard acceptsImageDrop(sender) else { return super.draggingUpdated(sender) }
        showDropCaret(for: sender)
        return .copy
    }

    open override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        if acceptsImageDrop(sender) { return true }
        return super.prepareForDragOperation(sender)
    }

    open override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard markdownConfiguration.isEnabled(.imageDrop) else {
            return super.performDragOperation(sender)
        }
        let urls = Self.fileURLs(from: sender.draggingPasteboard)
        guard let markdown = ImageDrop.markdown(
            for: urls,
            relativeTo: markdownController.documentURL
        ) else {
            return super.performDragOperation(sender)
        }
        window?.makeFirstResponder(self)
        let index = characterIndexForDrop(at: sender.draggingLocation)
        return markdownController.insertMarkdown(markdown, at: index)
    }

    open override func paste(_ sender: Any?) {
        let pb = NSPasteboard.general
        if markdownController.multiCursorIsActive() {
            if let string = pb.string(forType: .string) {
                _ = markdownController.handleMultiCursorPaste(string)
                return
            }
            markdownController.clearMultiCursor()
            super.paste(sender)
            return
        }
        if let url = pb.string(forType: .URL)
            ?? pb.readObjects(forClasses: [NSURL.self], options: nil)?.first.flatMap({ ($0 as? URL)?.absoluteString }),
           markdownController.handlePaste(clipboard: url, isURL: true) {
            return
        }
        if let string = pb.string(forType: .string),
           markdownController.handlePaste(clipboard: string) {
            return
        }
        super.paste(sender)
    }

    open override func keyDown(with event: NSEvent) {
        if markdownController.handleKeyDown(event) {
            return
        }
        // Consume Tab / Shift-Tab here so SwiftUI focus navigation cannot steal them.
        if event.keyCode == 48, event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.shift).isEmpty {
            if event.modifierFlags.contains(.shift) {
                insertBacktab(nil)
            } else {
                insertTab(nil)
            }
            return
        }
        super.keyDown(with: event)
    }

    /// Function keys and menu key equivalents often arrive here instead of `keyDown`.
    open override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if markdownController.handleKeyDown(event) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    open override func doCommand(by selector: Selector) {
        if markdownController.handleMultiCursorMove(selector) {
            return
        }
        switch selector {
        case #selector(insertNewline(_:)):
            if markdownController.handleMultiCursorNewline() { return }
        case #selector(insertTab(_:)):
            if markdownController.handleMultiCursorTab() { return }
        case #selector(deleteBackward(_:)):
            if markdownController.handleMultiCursorDeleteBackward() { return }
        case #selector(deleteForward(_:)):
            if markdownController.handleMultiCursorDeleteForward() { return }
        case #selector(deleteWordBackward(_:)):
            if markdownController.handleMultiCursorDeleteWord(forward: false) { return }
        case #selector(deleteWordForward(_:)):
            if markdownController.handleMultiCursorDeleteWord(forward: true) { return }
        case #selector(cancelOperation(_:)):
            if markdownController.multiCursorIsActive() {
                markdownController.clearMultiCursor()
                return
            }
        default:
            break
        }
        if markdownController.multiCursorIsActive() {
            markdownController.clearMultiCursor()
        }
        if markdownController.handleCommand(selector) {
            return
        }
        switch selector {
        case #selector(insertNewline(_:)):
            if markdownController.handleNewline() { return }
        case #selector(insertTab(_:)):
            if markdownController.handleTab(backtab: false) { return }
        case #selector(insertBacktab(_:)):
            if markdownController.handleTab(backtab: true) { return }
        case #selector(deleteBackward(_:)):
            if markdownController.handleDeleteBackward() { return }
        case #selector(MarkdownTextView.toggleBoldface(_:)):
            if markdownController.handleCommand(#selector(markdownToggleBold(_:))) { return }
        case #selector(MarkdownTextView.toggleItalics(_:)):
            if markdownController.handleCommand(#selector(markdownToggleItalic(_:))) { return }
        default:
            break
        }
        super.doCommand(by: selector)
    }

    open override func mouseDown(with event: NSEvent) {
        if window?.firstResponder !== self {
            window?.makeFirstResponder(self)
        }
        if let charIndex = characterIndexForMouseEvent(event),
           markdownController.handleMouseDown(at: charIndex) {
            return
        }
        super.mouseDown(with: event)
        markdownController.selectionChanged()
    }

    open override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        markdownController.clearMultiCursor()
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    }

    open override func complete(_ sender: Any?) {
        markdownController.clearMultiCursor()
        super.complete(sender)
    }

    open override func setSelectedRange(_ charRange: NSRange, affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRange(charRange, affinity: affinity, stillSelecting: stillSelecting)
        if !stillSelecting {
            markdownController.selectionChanged()
        }
    }

    open override func setSelectedRanges(
        _ ranges: [NSValue],
        affinity: NSSelectionAffinity,
        stillSelecting stillSelectingFlag: Bool
    ) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelectingFlag)
        if !stillSelectingFlag {
            markdownController.selectionChanged()
        }
    }

    private func acceptsImageDrop(_ sender: NSDraggingInfo) -> Bool {
        guard markdownConfiguration.isEnabled(.imageDrop) else { return false }
        return Self.fileURLs(from: sender.draggingPasteboard).contains(where: ImageDrop.isImageFile)
    }

    private static func fileURLs(from pasteboard: NSPasteboard) -> [URL] {
        let objects = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) ?? []
        return objects.compactMap { $0 as? URL }
    }

    private func showDropCaret(for sender: NSDraggingInfo) {
        let index = characterIndexForDrop(at: sender.draggingLocation)
        setSelectedRange(NSRange(location: index, length: 0))
    }

    /// UTF-16 index where a drop should insert. A point past the last character lands at the end.
    private func characterIndexForDrop(at windowPoint: NSPoint) -> Int {
        let length = (string as NSString).length
        guard let layoutManager, let textContainer, length > 0 else { return length }
        var point = convert(windowPoint, from: nil)
        point.x -= textContainerOrigin.x
        point.y -= textContainerOrigin.y
        var fraction: CGFloat = 0
        let index = layoutManager.characterIndex(
            for: point,
            in: textContainer,
            fractionOfDistanceBetweenInsertionPoints: &fraction
        )
        if index == NSNotFound { return length }
        let insert = fraction >= 0.5 ? index + 1 : index
        return min(max(0, insert), length)
    }

    /// Maps a mouse event to a UTF-16 character index, accounting for text container inset.
    private func characterIndexForMouseEvent(_ event: NSEvent) -> Int? {
        guard let layoutManager, let textContainer else { return nil }
        var point = convert(event.locationInWindow, from: nil)
        point.x -= textContainerOrigin.x
        point.y -= textContainerOrigin.y
        var fraction: CGFloat = 0
        let index = layoutManager.characterIndex(
            for: point,
            in: textContainer,
            fractionOfDistanceBetweenInsertionPoints: &fraction
        )
        let length = (string as NSString).length
        guard length > 0 else { return nil }
        return min(index, length - 1)
    }

    open override var rangeForUserCompletion: NSRange {
        let range = markdownController.rangeForUserCompletion()
        if range.location != NSNotFound {
            return range
        }
        return super.rangeForUserCompletion
    }

    open override func completions(
        forPartialWordRange charRange: NSRange,
        indexOfSelectedItem index: UnsafeMutablePointer<Int>
    ) -> [String]? {
        if let custom = markdownController.completions(forPartialWordRange: charRange) {
            index.pointee = custom.isEmpty ? -1 : 0
            return custom
        }
        return super.completions(forPartialWordRange: charRange, indexOfSelectedItem: index)
    }

    open override func insertCompletion(
        _ word: String,
        forPartialWordRange charRange: NSRange,
        movement: Int,
        isFinal: Bool
    ) {
        var insertion = word
        if let finalized = markdownController.finalizeCompletionWord(
            word,
            forPartialWordRange: charRange,
            isFinal: isFinal,
            movement: movement,
            isAutocompleting: isAutocompleting
        ) {
            insertion = finalized
        }
        super.insertCompletion(
            insertion,
            forPartialWordRange: charRange,
            movement: movement,
            isFinal: isFinal
        )

        if isFinal, !isAutocompleting {
            // Move past a pre-existing closing bracket when we didn't insert one.
            let caret = selectedRange().location
            let ns = string as NSString
            if caret < ns.length, ns.character(atUTF16Offset: caret) == "]" {
                let context = ReferenceLinkCompletion.context(in: string, at: caret)
                if context.kind == .usage || context.kind == .definition {
                    setSelectedRange(NSRange(location: caret + 1, length: 0))
                }
            }
        }
    }

    private func scheduleLinkCompletionIfNeeded() {
        guard markdownController.shouldOfferLinkCompletion() else { return }
        NSObject.cancelPreviousPerformRequests(
            withTarget: self,
            selector: #selector(performScheduledLinkCompletion),
            object: nil
        )
        perform(#selector(performScheduledLinkCompletion), with: nil, afterDelay: 0)
    }

    @objc private func performScheduledLinkCompletion() {
        guard markdownController.shouldOfferLinkCompletion() else { return }
        isAutocompleting = true
        complete(nil)
        isAutocompleting = false
    }

    // MARK: - Actions

    @objc public func markdownToggleBold(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownToggleBold(_:)))
    }

    @objc public func markdownToggleItalic(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownToggleItalic(_:)))
    }

    @objc public func markdownCycleListMarker(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownCycleListMarker(_:)))
    }

    @objc public func markdownInsertLink(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownInsertLink(_:)))
    }

    @objc public func markdownInsertImage(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownInsertImage(_:)))
    }

    @objc public func markdownInsertHTMLComment(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownInsertHTMLComment(_:)))
    }

    @objc public func markdownIncreaseHeading(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownIncreaseHeading(_:)))
    }

    @objc public func markdownDecreaseHeading(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownDecreaseHeading(_:)))
    }

    @objc public func markdownIncreaseBlockquote(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownIncreaseBlockquote(_:)))
    }

    @objc public func markdownDecreaseBlockquote(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownDecreaseBlockquote(_:)))
    }

    @objc public func markdownToggleTask(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownToggleTask(_:)))
    }

    @objc public func markdownMoveBlockUp(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownMoveBlockUp(_:)))
    }

    @objc public func markdownMoveBlockDown(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownMoveBlockDown(_:)))
    }

    @objc public func markdownExpandSelection(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownExpandSelection(_:)))
    }

    @objc public func markdownShrinkSelection(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownShrinkSelection(_:)))
    }

    @objc public func markdownMagicReference(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownMagicReference(_:)))
    }

    @objc public func markdownMagicFootnote(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownMagicFootnote(_:)))
    }

    @objc public func markdownCriticAddition(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownCriticAddition(_:)))
    }

    @objc public func markdownCriticDeletion(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownCriticDeletion(_:)))
    }

    @objc public func markdownCriticHighlight(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownCriticHighlight(_:)))
    }

    @objc public func markdownCriticComment(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownCriticComment(_:)))
    }

    @objc public func markdownCriticSubstitution(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownCriticSubstitution(_:)))
    }

    @objc public func markdownAcceptCritic(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownAcceptCritic(_:)))
    }

    @objc public func markdownRejectCritic(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownRejectCritic(_:)))
    }

    @objc public func markdownCleanupLists(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownCleanupLists(_:)))
    }

    @objc public func markdownCleanupParagraphs(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownCleanupParagraphs(_:)))
    }

    @objc public func markdownCleanupTables(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownCleanupTables(_:)))
    }

    @objc public func markdownCleanupSmartTypography(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownCleanupSmartTypography(_:)))
    }

    @objc public func markdownCleanupFull(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownCleanupFull(_:)))
    }

    @objc open func toggleBoldface(_ sender: Any?) {
        markdownToggleBold(sender)
    }

    @objc open func toggleItalics(_ sender: Any?) {
        markdownToggleItalic(sender)
    }
}
