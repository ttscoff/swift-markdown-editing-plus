import AppKit

/// Drop-in `NSTextView` subclass with Markdown editing behaviors.
open class MarkdownTextView: NSTextView {
    public let markdownController = MarkdownEditingController()

    /// True while `complete(_:)` is on the stack. Choosing an item still inserts its closer.
    var isAutocompleting = false

    /// Catches F6/F7 before SwiftUI/menu key-equivalent handling can swallow them.
    private var functionKeyMonitor: Any?

    /// True only for a drag whose mouse-down had Option down and Command up.
    /// `mouseDragged` must not read Option. Releasing Option keeps this gesture rectangular.
    private var trackingRectangle = false
    /// Command-click owns the gesture through mouse-up so a small movement cannot start a linear selection.
    private var trackingCommandClick = false
    /// Text-container coordinates of the option-drag anchor.
    private var rectangularAnchor = NSPoint.zero
    /// Window location of that mouse-down. The same point on mouse-up is a click, not a rectangle.
    private var rectangularDownWindowPoint = NSPoint.zero
    private var rectangularDragMoved = false
    /// Tracks AppKit's insertion-point blink so extra carets hide on the off phase.
    private var insertionPointVisible = true
    /// Phase for the fallback blink timer used when the primary range is a selection.
    private var extraCaretBlinkOn = true
    private var extraCaretBlinkTimer: Timer?
    private var caretPulseTimer: Timer?
    /// Custom blink. AppKit only tells us when the caret turns on, so the off phase never arrives.
    private var caretBlinkTimer: Timer?
    private var caretPulseStart: TimeInterval?
    private var caretMotionObserver: NSObjectProtocol?
    /// Last custom-caret spans in view coordinates. AppKit dirties only a 1-point bar; these widen that rect.
    private var customCaretDirtyRects: [NSRect] = []
    /// Test hook. Production drawing also sets `needsDisplay`.
    var caretRedrawHandler: (() -> Void)?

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
        extraCaretBlinkTimer?.invalidate()
        caretPulseTimer?.invalidate()
        caretBlinkTimer?.invalidate()
        if let caretMotionObserver {
            NotificationCenter.default.removeObserver(caretMotionObserver)
        }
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
            installCaretMotionObserver()
            refreshMultiCursorChrome()
        } else {
            stopExtraCaretBlinkTimer()
            caretPulseTimer?.invalidate()
            caretPulseTimer = nil
            caretPulseStart = nil
            caretBlinkTimer?.invalidate()
            caretBlinkTimer = nil
            if let caretMotionObserver {
                NotificationCenter.default.removeObserver(caretMotionObserver)
                self.caretMotionObserver = nil
            }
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

    /// Scroll only when the caret line is actually off screen.
    ///
    /// AppKit's implementation asks for a rect padded by `textContainerInset`.
    /// Paper's inset is tall, and the caret at the end of the page is already
    /// inside the clip view, so each character scrolls down and then clamps
    /// back. A line that is already fully visible stays where it is.
    open override func scrollRangeToVisible(_ range: NSRange) {
        if selectionIsAlreadyVisible(range) {
            return
        }
        super.scrollRangeToVisible(range)
    }

    private func selectionIsAlreadyVisible(_ range: NSRange) -> Bool {
        guard let clip = enclosingScrollView?.contentView else { return false }
        guard clip.bounds.height > 1, clip.bounds.width > 1 else { return false }
        guard let layoutManager, let textContainer else { return false }
        layoutManager.ensureLayout(for: textContainer)
        let origin = textContainerOrigin
        var docRect = caretLineFragment(at: range.location, layoutManager: layoutManager)
            .offsetBy(dx: origin.x, dy: origin.y)
        guard docRect.height > 0 else { return false }
        if range.length > 0 {
            let length = (string as NSString).length
            let safe = NSIntersectionRange(range, NSRange(location: 0, length: length))
            if safe.length > 0 {
                let glyphs = layoutManager.glyphRange(forCharacterRange: safe, actualCharacterRange: nil)
                docRect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
                    .offsetBy(dx: origin.x, dy: origin.y)
            }
        }
        guard docRect.height > 0 else { return false }
        let visible = convert(clip.bounds, from: clip)
        let slop: CGFloat = 1
        guard docRect.minY >= visible.minY - slop, docRect.maxY <= visible.maxY + slop else {
            return false
        }
        if range.length == 0, let caret = caretRect(at: range.location) {
            return caret.minX >= visible.minX - slop && caret.maxX <= visible.maxX + slop
        }
        return docRect.minX >= visible.minX - slop && docRect.maxX <= visible.maxX + slop
    }

    open override func deleteBackward(_ sender: Any?) {
        // A deletion must win over a completion that has not run yet. AppKit
        // inserts the sole remaining match inside `complete(_:)`, so running it
        // again after Backspace puts the deleted characters back.
        cancelPendingLinkCompletion()
        if markdownController.handleMultiCursorDeleteBackward() {
            return
        }
        if markdownController.handleDeleteBackward() {
            return
        }
        super.deleteBackward(sender)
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
        guard acceptsFileDrop(sender) else { return super.draggingEntered(sender) }
        return .copy
    }

    open override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard acceptsFileDrop(sender) else { return super.draggingUpdated(sender) }
        showDropCaret(for: sender)
        return .copy
    }

    open override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        if acceptsFileDrop(sender) { return true }
        return super.prepareForDragOperation(sender)
    }

    open override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let urls = Self.fileURLs(from: sender.draggingPasteboard)
        let imagesEnabled = markdownConfiguration.isEnabled(.imageDrop)
        guard imagesEnabled || markdownController.fileDropMarkdown != nil else {
            return super.performDragOperation(sender)
        }
        guard let markdown = FileDrop.markdown(
            for: urls,
            relativeTo: markdownController.documentURL,
            imagesEnabled: imagesEnabled,
            provider: markdownController.fileDropMarkdown
        ) else {
            return super.performDragOperation(sender)
        }
        window?.makeFirstResponder(self)
        let index = characterIndexForDrop(at: sender.draggingLocation)
        return markdownController.insertMarkdown(markdown, at: index)
    }

    open override func setSpellingState(_ value: Int, range charRange: NSRange) {
        if value != 0,
           markdownConfiguration.isEnabled(.codeSpellingExclusion),
           CodeSpelling.contains(charRange, in: string) {
            return
        }
        super.setSpellingState(value, range: charRange)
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
        if let html = pb.string(forType: .html),
           markdownController.handleHTMLPaste(html) {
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
        // Option and Command are read only here. A later drag keeps this gesture.
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let command = flags.contains(.command)
        let option = flags.contains(.option)
        if markdownConfiguration.isEnabled(.multipleCursors), command {
            trackingRectangle = false
            trackingCommandClick = true
            rectangularDragMoved = false
            _ = markdownController.toggleMultiCursor(at: insertionIndex(for: event))
            return
        }
        if markdownConfiguration.isEnabled(.multipleCursors), option {
            trackingCommandClick = false
            rectangularAnchor = containerPoint(for: event)
            rectangularDownWindowPoint = event.locationInWindow
            rectangularDragMoved = false
            trackingRectangle = true
            return
        }
        trackingRectangle = false
        trackingCommandClick = false
        rectangularDragMoved = false
        markdownController.clearMultiCursor()
        if let charIndex = characterIndexForMouseEvent(event),
           markdownController.handleMouseDown(at: charIndex) {
            return
        }
        super.mouseDown(with: event)
        markdownController.selectionChanged()
    }

    open override func mouseDragged(with event: NSEvent) {
        if trackingRectangle {
            rectangularDragMoved = true
            autoscroll(with: event)
            updateRectangularSelection(with: event)
            return
        }
        if trackingCommandClick {
            return
        }
        super.mouseDragged(with: event)
    }

    open override func mouseUp(with event: NSEvent) {
        if trackingRectangle {
            let samePoint = event.locationInWindow == rectangularDownWindowPoint
            let placeOneCaret = !rectangularDragMoved || samePoint
            // Clear first so the release rebuild installs with stillSelecting false.
            // Drag steps install while this flag is still true.
            trackingRectangle = false
            rectangularDragMoved = false
            if placeOneCaret {
                markdownController.clearMultiCursor()
                let index = insertionIndex(for: event)
                setSelectedRange(NSRange(location: index, length: 0))
            } else {
                updateRectangularSelection(with: event)
            }
            return
        }
        trackingRectangle = false
        if trackingCommandClick {
            trackingCommandClick = false
            return
        }
        super.mouseUp(with: event)
    }

    open override func draw(_ dirtyRect: NSRect) {
        let style = markdownConfiguration.resolvedCaretStyle()
        updateCaretPulseTimer()
        updateCaretBlinkTimer()
        super.draw(dirtyRect)
        let extras = rangesExceptPrimary()
        drawExtraSelections(extras.filter { $0.length > 0 })
        if style.isSystemDefault {
            if shouldDrawExtraCaretsInDraw {
                drawExtraCarets(extras.filter { $0.length == 0 }, color: insertionPointColor)
            }
        } else {
            drawCustomCarets(style, dirtyRect: dirtyRect)
        }
    }

    /// AppKit invalidates a 1-point insertion bar. A block or underline clipped to that bar looks like a bold rule.
    private var expandingCaretDirtyRect = false

    open override func setNeedsDisplay(_ invalidRect: NSRect) {
        guard !expandingCaretDirtyRect else {
            super.setNeedsDisplay(invalidRect)
            return
        }
        expandingCaretDirtyRect = true
        super.setNeedsDisplay(expandedCaretDirtyRect(invalidRect))
        expandingCaretDirtyRect = false
    }

    open override func setNeedsDisplay(_ rect: NSRect, avoidAdditionalLayout flag: Bool) {
        guard !expandingCaretDirtyRect else {
            super.setNeedsDisplay(rect, avoidAdditionalLayout: flag)
            return
        }
        expandingCaretDirtyRect = true
        super.setNeedsDisplay(expandedCaretDirtyRect(rect), avoidAdditionalLayout: flag)
        expandingCaretDirtyRect = false
    }

    /// Widens a 1-point caret invalidation to the last drawn custom-caret span. Other dirty rects pass through.
    func expandedCaretDirtyRect(_ rect: NSRect) -> NSRect {
        guard !markdownConfiguration.resolvedCaretStyle().isSystemDefault else { return rect }
        guard rect.width > 0, rect.width <= 2 else { return rect }
        var expanded = rect
        var grew = false
        for caret in customCaretDirtyRects where rect.intersects(caret) {
            expanded = expanded.union(caret)
            grew = true
        }
        return grew ? expanded : rect
    }

    open override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn: Bool) {
        let style = markdownConfiguration.resolvedCaretStyle()
        guard style.isSystemDefault else { return }
        super.drawInsertionPoint(in: rect, color: color, turnedOn: turnedOn)
        guard extraCaretBlinkTimer == nil else { return }
        let phaseChanged = insertionPointVisible != turnedOn
        insertionPointVisible = turnedOn
        guard phaseChanged else { return }
        for caret in caretRects(for: rangesExceptPrimary().filter({ $0.length == 0 })) {
            setNeedsDisplay(caret.insetBy(dx: -1, dy: -1))
        }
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
        let customCaret = !markdownConfiguration.resolvedCaretStyle().isSystemDefault
        if customCaret {
            invalidateCaretRects()
        }
        super.setSelectedRange(charRange, affinity: affinity, stillSelecting: stillSelecting)
        if customCaret {
            invalidateCaretRects()
        }
        if !stillSelecting {
            markdownController.selectionChanged()
        }
    }

    open override func setSelectedRanges(
        _ ranges: [NSValue],
        affinity: NSSelectionAffinity,
        stillSelecting stillSelectingFlag: Bool
    ) {
        let customCaret = !markdownConfiguration.resolvedCaretStyle().isSystemDefault
        if customCaret {
            invalidateCaretRects()
        }
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelectingFlag)
        if customCaret {
            invalidateCaretRects()
        }
        if !stillSelectingFlag {
            markdownController.selectionChanged()
        }
    }

    private func acceptsFileDrop(_ sender: NSDraggingInfo) -> Bool {
        let urls = Self.fileURLs(from: sender.draggingPasteboard)
        guard !urls.isEmpty else { return false }
        if markdownController.fileDropMarkdown != nil { return true }
        guard markdownConfiguration.isEnabled(.imageDrop) else { return false }
        return urls.contains(where: ImageDrop.isImageFile)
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
        // Flag off: a fence language token is not a completion range. Falling
        // through to super would offer AppKit's word list for the typed prefix.
        if !markdownConfiguration.isEnabled(.fenceLanguageCompletion),
           FenceLanguageCompletion.context(in: string, at: selectedRange().location).isActive {
            return NSRange(location: NSNotFound, length: 0)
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

        if isFinal {
            // Move past a pre-existing closing bracket when we didn't insert one.
            let caret = selectedRange().location
            let ns = string as NSString
            let context = ReferenceLinkCompletion.context(in: string, at: min(caret, ns.length))
            if caret < ns.length, ns.character(atUTF16Offset: caret) == "]" {
                switch context.kind {
                case .usage, .definition, .footnoteUsage, .footnoteDefinition:
                    setSelectedRange(NSRange(location: caret + 1, length: 0))
                case .wiki, .none:
                    break
                }
            }
            if context.kind == .footnoteDefinition {
                markdownController.applyFootnoteDefinitionTrailer(at: NSMaxRange(selectedRange()))
            }
        }
    }

    private func cancelPendingLinkCompletion() {
        NSObject.cancelPreviousPerformRequests(
            withTarget: self,
            selector: #selector(performScheduledLinkCompletion),
            object: nil
        )
    }

    private func scheduleLinkCompletionIfNeeded() {
        guard markdownController.shouldOfferLinkCompletion() else { return }
        cancelPendingLinkCompletion()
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

    @objc public func markdownAcceptAllCritic(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownAcceptAllCritic(_:)))
    }

    @objc public func markdownRejectAllCritic(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownRejectAllCritic(_:)))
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

    @objc public func markdownSplitSelectionIntoLines(_ sender: Any?) {
        _ = markdownController.splitSelectionIntoLines()
    }

    @objc open func toggleBoldface(_ sender: Any?) {
        markdownToggleBold(sender)
    }

    @objc open func toggleItalics(_ sender: Any?) {
        markdownToggleItalic(sender)
    }
}

extension MarkdownTextView {
    /// Extra carets blink with AppKit when the primary is a caret. A primary selection
    /// never calls `drawInsertionPoint`, so a 0.5s timer blinks those carets instead.
    func refreshMultiCursorChrome() {
        let ranges = markdownController.multiCursorRanges
        let primary = markdownController.multiCursorPrimaryIndex
        let primaryLength = ranges.indices.contains(primary) ? ranges[primary].length : 0
        let hasExtraCaret = ranges.enumerated().contains { index, range in
            index != primary && range.length == 0
        }
        if hasExtraCaret && primaryLength > 0 {
            updateInsertionPointStateAndRestartTimer(true)
            if shouldDrawInsertionPoint {
                stopExtraCaretBlinkTimer()
            } else {
                startExtraCaretBlinkTimer()
            }
        } else {
            stopExtraCaretBlinkTimer()
        }
        needsDisplay = true
        refreshCaretChrome()
    }

    var isCaretPulseRunning: Bool { caretPulseTimer != nil }

    var isCaretBlinkRunning: Bool { caretBlinkTimer != nil }

    var isCustomCaretBlinkOn: Bool { insertionPointVisible }

    func refreshCaretChrome() {
        updateCaretPulseTimer()
        updateCaretBlinkTimer()
        let style = markdownConfiguration.resolvedCaretStyle()
        if !style.isSystemDefault && style.motion != .blink {
            stopExtraCaretBlinkTimer()
        }
        caretRedrawHandler?()
        needsDisplay = true
    }

    func caretLayout(at utf16: Int) -> CaretLayout? {
        guard let layoutManager, let textContainer else { return nil }
        return caretLayout(at: utf16, layoutManager: layoutManager, textContainer: textContainer)
    }

    private func installCaretMotionObserver() {
        guard caretMotionObserver == nil else { return }
        caretMotionObserver = NotificationCenter.default.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: NSWorkspace.shared,
            queue: .main
        ) { [weak self] _ in
            self?.refreshCaretChrome()
        }
    }

    private func updateCaretPulseTimer() {
        let style = markdownConfiguration.resolvedCaretStyle()
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let pulses = !style.isSystemDefault && style.motion == .pulse && !reduce
        if pulses {
            guard caretPulseTimer == nil else { return }
            caretPulseStart = CACurrentMediaTime()
            let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
                self?.invalidateCaretRects()
            }
            RunLoop.main.add(timer, forMode: .common)
            caretPulseTimer = timer
        } else {
            caretPulseTimer?.invalidate()
            caretPulseTimer = nil
            caretPulseStart = nil
        }
    }

    /// Half a second on, half a second off. AppKit's own blink never delivers the off phase to a custom caret.
    private func updateCaretBlinkTimer() {
        let style = markdownConfiguration.resolvedCaretStyle()
        let blinks = !style.isSystemDefault && style.motion == .blink && extraCaretBlinkTimer == nil
        if blinks {
            guard caretBlinkTimer == nil else { return }
            insertionPointVisible = true
            let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                self?.toggleCustomCaretBlink()
            }
            RunLoop.main.add(timer, forMode: .common)
            caretBlinkTimer = timer
        } else {
            let wasRunning = caretBlinkTimer != nil
            caretBlinkTimer?.invalidate()
            caretBlinkTimer = nil
            if wasRunning {
                insertionPointVisible = true
            }
        }
    }

    func toggleCustomCaretBlink() {
        insertionPointVisible.toggle()
        invalidateCaretRects()
    }

    private func drawCustomCarets(_ style: CaretStyle, dirtyRect: NSRect) {
        guard let layoutManager, let textContainer else { return }
        let focused = window?.isKeyWindow == true && window?.firstResponder === self
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let blinkOn = extraCaretBlinkTimer == nil ? insertionPointVisible : extraCaretBlinkOn
        let time = CACurrentMediaTime() - (caretPulseStart ?? CACurrentMediaTime())
        let insertion = CaretColor(insertionPointColor)
        let origin = textContainerOrigin
        var dirtyRects: [NSRect] = []
        var needsWideRefresh = false
        for index in caretIndexes() {
            guard let layout = caretLayout(at: index, layoutManager: layoutManager, textContainer: textContainer) else {
                continue
            }
            let spanRect = caretSpanDirtyRect(layout)
            dirtyRects.append(spanRect)
            if dirtyRect.width <= 2, dirtyRect.intersects(spanRect) {
                needsWideRefresh = true
            }
            let paint = CaretPainter.caretPaint(
                style: style,
                layout: layout,
                insertionPointColor: insertion,
                focused: focused,
                blinkOn: blinkOn,
                reduceMotion: reduce,
                time: time
            )
            guard case let .fill(rect, color, opacity) = paint else { continue }
            color.nsColor.withAlphaComponent(max(0, min(1, color.alpha * opacity))).setFill()
            rect.offsetBy(dx: origin.x, dy: origin.y).fill()
        }
        customCaretDirtyRects = dirtyRects
        guard needsWideRefresh else { return }
        var covered = dirtyRect
        for rect in dirtyRects where dirtyRect.intersects(rect) {
            covered = covered.union(rect)
        }
        if covered.width > dirtyRect.width + 0.5 {
            setNeedsDisplay(covered)
        }
    }

    private func caretIndexes() -> [Int] {
        var indexes: [Int] = []
        let selected = selectedRange()
        if selected.length == 0 {
            indexes.append(selected.location)
        }
        indexes.append(contentsOf: rangesExceptPrimary().compactMap { range in
            range.length == 0 ? range.location : nil
        })
        return indexes
    }

    private func invalidateCaretRects() {
        guard let layoutManager, let textContainer else { return }
        for index in caretIndexes() {
            guard let layout = caretLayout(at: index, layoutManager: layoutManager, textContainer: textContainer) else {
                continue
            }
            setNeedsDisplay(caretSpanDirtyRect(layout))
        }
    }

    /// The drawn caret in view coordinates, outset so a blink clears the antialiased edge.
    /// A thick bar is covered even when the next glyph is narrower than the bar.
    private func caretSpanDirtyRect(_ layout: CaretLayout) -> NSRect {
        let next = layout.nextInsertionX ?? (layout.insertionX + max(layout.spaceWidth, 1))
        let span = max(abs(next - layout.insertionX), 1)
        let origin = textContainerOrigin
        let character = NSRect(
            x: min(layout.insertionX, next) + origin.x,
            y: layout.fragment.minY + origin.y,
            width: span,
            height: layout.fragment.height
        )
        let shape = markdownConfiguration.resolvedCaretStyle().shape
        let painted = CaretPainter.paintedRect(shape: shape, layout: layout)
            .offsetBy(dx: origin.x, dy: origin.y)
        return character.union(painted).insetBy(dx: -2, dy: -2)
    }

    private func caretLayout(
        at utf16: Int,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer
    ) -> CaretLayout? {
        layoutManager.ensureLayout(for: textContainer)
        let fragment = caretLineFragment(at: utf16, layoutManager: layoutManager)
        guard fragment.height > 0 else { return nil }
        let insertionX = markdownController.insertionMinX(
            at: utf16,
            layoutManager: layoutManager,
            textContainer: textContainer,
            text: string
        )
        return CaretLayout(
            insertionX: insertionX,
            fragment: fragment,
            baseline: caretBaseline(at: utf16, fragment: fragment, layoutManager: layoutManager),
            nextInsertionX: nextInsertionX(
                after: utf16,
                fragment: fragment,
                layoutManager: layoutManager,
                textContainer: textContainer
            ),
            spaceWidth: caretSpaceWidth()
        )
    }

    private func caretBaseline(
        at utf16: Int,
        fragment: NSRect,
        layoutManager: NSLayoutManager
    ) -> CGFloat {
        let font = caretFont()
        let length = (string as NSString).length
        guard length > 0, layoutManager.numberOfGlyphs > 0, !isLineBreak(at: utf16) else {
            return fragment.maxY + font.descender
        }
        let probe = min(max(0, utf16), length - 1)
        let glyph = layoutManager.glyphIndexForCharacter(at: probe)
        guard layoutManager.isValidGlyphIndex(glyph) else { return fragment.maxY + font.descender }
        return fragment.minY + layoutManager.location(forGlyphAt: glyph).y
    }

    private func nextInsertionX(
        after utf16: Int,
        fragment: NSRect,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer
    ) -> CGFloat? {
        let ns = string as NSString
        let length = ns.length
        guard utf16 < length, !isLineBreak(at: utf16) else { return nil }
        let next = NSMaxRange(ns.rangeOfComposedCharacterSequence(at: utf16))
        let nextFragment = caretLineFragment(at: min(next, length), layoutManager: layoutManager)
        guard abs(nextFragment.minY - fragment.minY) < 0.5 else { return nil }
        return markdownController.insertionMinX(
            at: next,
            layoutManager: layoutManager,
            textContainer: textContainer,
            text: string
        )
    }

    private func isLineBreak(at utf16: Int) -> Bool {
        let ns = string as NSString
        guard utf16 >= 0, utf16 < ns.length else { return false }
        let value = ns.character(at: utf16)
        return value == 10 || value == 13
    }

    private func caretSpaceWidth() -> CGFloat {
        (NSString(string: " ")).size(withAttributes: [.font: caretFont()]).width
    }

    private func caretFont() -> NSFont {
        (typingAttributes[.font] as? NSFont) ?? font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
    }

    private func startExtraCaretBlinkTimer() {
        guard extraCaretBlinkTimer == nil else { return }
        extraCaretBlinkOn = true
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.toggleExtraCaretBlink()
        }
        RunLoop.main.add(timer, forMode: .common)
        extraCaretBlinkTimer = timer
    }

    private func stopExtraCaretBlinkTimer() {
        extraCaretBlinkTimer?.invalidate()
        extraCaretBlinkTimer = nil
        extraCaretBlinkOn = true
        insertionPointVisible = true
    }

    private func toggleExtraCaretBlink() {
        extraCaretBlinkOn.toggle()
        if !markdownConfiguration.resolvedCaretStyle().isSystemDefault {
            invalidateCaretRects()
            return
        }
        for caret in caretRects(for: rangesExceptPrimary().filter({ $0.length == 0 })) {
            setNeedsDisplay(caret.insetBy(dx: -1, dy: -1))
        }
    }

    private var shouldDrawExtraCaretsInDraw: Bool {
        if extraCaretBlinkTimer != nil {
            return extraCaretBlinkOn
        }
        return insertionPointVisible && shouldDrawInsertionPoint
    }

    private var multiCursorSelectionColor: NSColor {
        if window?.isKeyWindow == true, window?.firstResponder === self {
            return .selectedTextBackgroundColor
        }
        return .unemphasizedSelectedTextBackgroundColor
    }

    private func rangesExceptPrimary() -> [NSRange] {
        let ranges = markdownController.multiCursorRanges
        guard !ranges.isEmpty else { return [] }
        let primary = markdownController.multiCursorPrimaryIndex
        return ranges.enumerated().compactMap { index, range in
            index == primary ? nil : range
        }
    }

    /// Fill sits on top of `super.draw`, so the selected glyphs are drawn again.
    private func drawExtraSelections(_ ranges: [NSRange]) {
        guard let layoutManager, let textContainer, !ranges.isEmpty else { return }
        let origin = textContainerOrigin
        multiCursorSelectionColor.setFill()
        var glyphRanges: [NSRange] = []
        for range in ranges where range.length > 0 {
            let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard glyphs.length > 0, glyphs.location != NSNotFound else { continue }
            glyphRanges.append(glyphs)
            layoutManager.enumerateEnclosingRects(
                forGlyphRange: glyphs,
                withinSelectedGlyphRange: glyphs,
                in: textContainer
            ) { rect, _ in
                rect.offsetBy(dx: origin.x, dy: origin.y).fill()
            }
        }
        for glyphs in glyphRanges {
            layoutManager.drawGlyphs(forGlyphRange: glyphs, at: origin)
        }
    }

    private func drawExtraCarets(_ ranges: [NSRange], color: NSColor) {
        let rects = caretRects(for: ranges)
        guard !rects.isEmpty else { return }
        color.setFill()
        for rect in rects {
            rect.fill()
        }
    }

    private func caretRects(for ranges: [NSRange]) -> [NSRect] {
        ranges.compactMap { range in
            guard range.length == 0 else { return nil }
            return caretRect(at: range.location)
        }
    }

    /// x comes from `insertionMinX`. y and height come from that caret's line fragment.
    private func caretRect(at utf16: Int) -> NSRect? {
        guard let layoutManager, let textContainer else { return nil }
        layoutManager.ensureLayout(for: textContainer)
        let minX = markdownController.insertionMinX(
            at: utf16,
            layoutManager: layoutManager,
            textContainer: textContainer,
            text: string
        )
        let fragment = caretLineFragment(at: utf16, layoutManager: layoutManager)
        guard fragment.height > 0 else { return nil }
        let origin = textContainerOrigin
        return NSRect(
            x: minX + origin.x,
            y: fragment.minY + origin.y,
            width: 1,
            height: fragment.height
        )
    }

    private func caretLineFragment(at utf16: Int, layoutManager: NSLayoutManager) -> NSRect {
        let length = (string as NSString).length
        let index = min(max(0, utf16), length)
        if length == 0 || layoutManager.numberOfGlyphs == 0 {
            return layoutManager.extraLineFragmentRect
        }
        if index >= length, layoutManager.extraLineFragmentUsedRect.height > 0 {
            return layoutManager.extraLineFragmentRect
        }
        let probe = min(index, max(0, length - 1))
        let glyph = layoutManager.glyphIndexForCharacter(at: probe)
        guard layoutManager.isValidGlyphIndex(glyph) else { return .zero }
        return layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
    }

    private func updateRectangularSelection(with event: NSEvent) {
        let point = containerPoint(for: event)
        let box = NSRect(
            x: min(rectangularAnchor.x, point.x),
            y: min(rectangularAnchor.y, point.y),
            width: abs(point.x - rectangularAnchor.x),
            height: abs(point.y - rectangularAnchor.y)
        )
        let fragments = lineFragments(overlappingVertically: box)
        let ranges = MultiCursorEngine.rangesInBox(box, fragments: fragments) { x, fragment in
            self.insertionIndex(atContainerPoint: NSPoint(x: x, y: fragment.usedRect.midY))
        }
        markdownController.setRectangularRanges(
            ranges,
            primaryIndex: primaryFragmentIndex(in: fragments, pointerY: point.y),
            stillSelecting: trackingRectangle
        )
    }

    /// Same vertical test as `rangesInBox`, so the primary index lines up with the returned ranges.
    private func lineFragments(overlappingVertically box: NSRect) -> [MultiCursorFragment] {
        guard let layoutManager, let textContainer else { return [] }
        layoutManager.ensureLayout(for: textContainer)
        let glyphs = layoutManager.glyphRange(for: textContainer)
        var collected: [MultiCursorFragment] = []
        layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { _, usedRect, _, lineGlyphs, stop in
            if usedRect.minY > box.maxY {
                stop.pointee = true
                return
            }
            if usedRect.maxY < box.minY { return }
            let charRange = layoutManager.characterRange(forGlyphRange: lineGlyphs, actualGlyphRange: nil)
            let pieces = MultiCursorEngine.withoutLineBreak(charRange, in: self.string)
            let content = pieces.first ?? NSRange(location: charRange.location, length: 0)
            collected.append(MultiCursorFragment(usedRect: usedRect, contentRange: content))
        }
        // A trailing newline's blank line is extraLineFragmentUsedRect, not an enumerated fragment.
        let extra = layoutManager.extraLineFragmentUsedRect
        if extra.height > 0, extra.minY <= box.maxY, extra.maxY >= box.minY {
            let length = (string as NSString).length
            collected.append(
                MultiCursorFragment(
                    usedRect: extra,
                    contentRange: NSRange(location: length, length: 0)
                )
            )
        }
        return collected
    }

    private func primaryFragmentIndex(in fragments: [MultiCursorFragment], pointerY: CGFloat) -> Int {
        guard !fragments.isEmpty else { return 0 }
        for (index, fragment) in fragments.enumerated() {
            let used = fragment.usedRect
            if pointerY >= used.minY && pointerY < used.maxY {
                return index
            }
        }
        return fragments.count - 1
    }

    private func insertionIndex(for event: NSEvent) -> Int {
        insertionIndex(atContainerPoint: containerPoint(for: event))
    }

    private func containerPoint(for event: NSEvent) -> NSPoint {
        var point = convert(event.locationInWindow, from: nil)
        point.x -= textContainerOrigin.x
        point.y -= textContainerOrigin.y
        return point
    }

    /// May equal the string length. Callers must not clamp the result to `length - 1`.
    private func insertionIndex(atContainerPoint point: NSPoint) -> Int {
        let ns = string as NSString
        let length = ns.length
        guard let layoutManager, let textContainer else { return length }
        layoutManager.ensureLayout(for: textContainer)
        var fraction: CGFloat = 0
        let raw = layoutManager.characterIndex(
            for: point,
            in: textContainer,
            fractionOfDistanceBetweenInsertionPoints: &fraction
        )
        if raw == NSNotFound { return length }
        // Advance across a real character, including the right half of an emoji.
        // A line break stays at this index so the caret does not step onto the next line.
        if fraction >= 0.5, raw >= 0, raw < length, !isLineBreak(ns.character(at: raw)) {
            return NSMaxRange(ns.rangeOfComposedCharacterSequence(at: raw))
        }
        if raw < 0 { return 0 }
        if raw > length { return length }
        return raw
    }

    private func isLineBreak(_ character: unichar) -> Bool {
        character == 0x0A || character == 0x0D
    }
}
