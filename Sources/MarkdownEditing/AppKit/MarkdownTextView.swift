import AppKit

/// Drop-in `NSTextView` subclass with Markdown editing behaviors.
open class MarkdownTextView: NSTextView {
    public let markdownController = MarkdownEditingController()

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

    private func commonInit() {
        allowsUndo = true
        isEditable = true
        isSelectable = true
        markdownController.attach(to: self)
        markdown_associatedController = markdownController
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
            return
        }
        if markdownController.handleInsert(text) {
            return
        }
        super.insertText(string, replacementRange: replacementRange)
    }

    open override func deleteBackward(_ sender: Any?) {
        if markdownController.handleDeleteBackward() {
            return
        }
        super.deleteBackward(sender)
    }

    open override func insertNewline(_ sender: Any?) {
        if markdownController.handleNewline() {
            return
        }
        super.insertNewline(sender)
    }

    open override func insertTab(_ sender: Any?) {
        if markdownController.handleTab(backtab: false) {
            return
        }
        super.insertTab(sender)
    }

    open override func insertBacktab(_ sender: Any?) {
        if markdownController.handleTab(backtab: true) {
            return
        }
        super.insertBacktab(sender)
    }

    open override func paste(_ sender: Any?) {
        let pb = NSPasteboard.general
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
        super.keyDown(with: event)
    }

    open override func doCommand(by selector: Selector) {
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
        let point = convert(event.locationInWindow, from: nil)
        if let layoutManager, let textContainer {
            let glyphIndex = layoutManager.glyphIndex(for: point, in: textContainer, fractionOfDistanceThroughGlyph: nil)
            let charIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
            if markdownController.handleMouseDown(at: charIndex) {
                return
            }
        }
        super.mouseDown(with: event)
    }

    open override func completions(
        forPartialWordRange charRange: NSRange,
        indexOfSelectedItem index: UnsafeMutablePointer<Int>
    ) -> [String]? {
        if let custom = markdownController.completions(forPartialWordRange: charRange) {
            return custom
        }
        return super.completions(forPartialWordRange: charRange, indexOfSelectedItem: index)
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

    @objc public func markdownIncreaseHeading(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownIncreaseHeading(_:)))
    }

    @objc public func markdownDecreaseHeading(_ sender: Any?) {
        _ = markdownController.handleCommand(#selector(markdownDecreaseHeading(_:)))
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
