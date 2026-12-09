import AppKit

/// One undo group for a run of multi-cursor edits. Later inserts in the burst
/// update `after*` in place so undo restores the whole run.
final class MultiCursorBurst {
    let beforeText: String
    let beforeCursors: [MultiCursor]
    let beforePrimary: Int
    var afterText: String
    var afterCursors: [MultiCursor]
    var afterPrimary: Int
    /// Grouping level to restore when the burst ends. Outside a run-loop event,
    /// `beginUndoGrouping()` opens two groups, and `undo()` throws above one.
    let groupFloor: Int
    var undoRegistered = false

    init(
        beforeText: String,
        beforeCursors: [MultiCursor],
        beforePrimary: Int,
        groupFloor: Int
    ) {
        self.beforeText = beforeText
        self.beforeCursors = beforeCursors
        self.beforePrimary = beforePrimary
        self.afterText = beforeText
        self.afterCursors = beforeCursors
        self.afterPrimary = beforePrimary
        self.groupFloor = groupFloor
    }
}

extension MarkdownEditingController {
    public var multiCursorRanges: [NSRange] {
        dropStoredCaretsIfDisabled()
        guard multiCursor.count >= 2 else { return [] }
        return multiCursor.map(\.range)
    }

    public var multiCursorPrimaryIndex: Int {
        multiCursorPrimary
    }

    public func multiCursorIsActive() -> Bool {
        dropStoredCaretsIfDisabled()
        return enabled(.multipleCursors) && multiCursor.count >= 2
    }

    // Flag off: drop stored carets the first time the session is observed.
    private func dropStoredCaretsIfDisabled() {
        guard !enabled(.multipleCursors), multiCursor.count >= 2 else { return }
        endMultiCursorBurst()
        multiCursor = []
        multiCursorPrimary = 0
        refreshMultiCursorChrome()
    }

    @discardableResult
    public func splitSelectionIntoLines() -> Bool {
        guard enabled(.multipleCursors), let textView else { return false }
        endMultiCursorBurst()
        let text = textView.string
        let sources: [NSRange]
        let sourcePrimary: Int
        if multiCursor.count >= 2 {
            sources = multiCursor.map(\.range)
            sourcePrimary = min(max(0, multiCursorPrimary), sources.count - 1)
        } else {
            sources = [textView.selectedRange()]
            sourcePrimary = 0
        }

        var pieces: [MultiCursor] = []
        var primaryPiece = 0
        for (index, range) in sources.enumerated() {
            let lines = MultiCursorEngine.splitIntoLines(range, in: text)
            if index == sourcePrimary {
                primaryPiece = pieces.count + max(0, lines.count - 1)
            }
            pieces.append(contentsOf: lines.map { MultiCursor(range: $0) })
        }

        let normalized = MultiCursorEngine.normalized(pieces, primaryIndex: primaryPiece, in: text)
        if normalized.cursors.count < 2 {
            clearMultiCursor()
            if let only = normalized.cursors.first {
                select(only.range)
            }
            return true
        }

        var cursors = normalized.cursors
        if let layoutManager = textView.layoutManager, let textContainer = textView.textContainer {
            layoutManager.ensureLayout(for: textContainer)
            for index in cursors.indices {
                cursors[index].preferredX = insertionMinX(
                    at: cursors[index].range.location,
                    layoutManager: layoutManager,
                    textContainer: textContainer,
                    text: text
                )
            }
        }
        install(cursors: cursors, primaryIndex: normalized.primaryIndex)
        return true
    }

    public func handleMultiCursorInsert(_ text: String) -> Bool {
        guard multiCursorIsActive(), let textView else { return false }
        let change = MultiCursorEngine.inserting(
            text,
            cursors: multiCursor,
            primaryIndex: multiCursorPrimary,
            in: textView.string
        )
        return apply(change, coalesce: true)
    }

    public func handleMultiCursorNewline() -> Bool {
        guard multiCursorIsActive(), let textView else { return false }
        let change = MultiCursorEngine.inserting(
            "\n",
            cursors: multiCursor,
            primaryIndex: multiCursorPrimary,
            in: textView.string
        )
        return apply(change, coalesce: true)
    }

    public func handleMultiCursorTab() -> Bool {
        guard multiCursorIsActive(), let textView else { return false }
        let change = MultiCursorEngine.inserting(
            tabReplacement,
            cursors: multiCursor,
            primaryIndex: multiCursorPrimary,
            in: textView.string
        )
        return apply(change, coalesce: true)
    }

    public func handleMultiCursorDeleteBackward() -> Bool {
        editWithEngine(coalesce: false) { text in
            MultiCursorEngine.deletingBackward(cursors: multiCursor, primaryIndex: multiCursorPrimary, in: text)
        }
    }

    public func handleMultiCursorDeleteForward() -> Bool {
        editWithEngine(coalesce: false) { text in
            MultiCursorEngine.deletingForward(cursors: multiCursor, primaryIndex: multiCursorPrimary, in: text)
        }
    }

    public func handleMultiCursorDeleteWord(forward: Bool) -> Bool {
        editWithEngine(coalesce: false) { text in
            if forward {
                return MultiCursorEngine.deletingWordForward(
                    cursors: multiCursor,
                    primaryIndex: multiCursorPrimary,
                    in: text
                )
            }
            return MultiCursorEngine.deletingWordBackward(
                cursors: multiCursor,
                primaryIndex: multiCursorPrimary,
                in: text
            )
        }
    }

    public func handleMultiCursorMove(_ selector: Selector) -> Bool {
        guard multiCursorIsActive(), let textView else { return false }
        let text = textView.string
        let moved: (cursors: [MultiCursor], primaryIndex: Int)
        switch NSStringFromSelector(selector) {
        case "moveLeft:":
            moved = MultiCursorEngine.moveLeft(cursors: multiCursor, primaryIndex: multiCursorPrimary, in: text)
        case "moveRight:":
            moved = MultiCursorEngine.moveRight(cursors: multiCursor, primaryIndex: multiCursorPrimary, in: text)
        case "moveWordLeft:", "moveWordBackward:":
            moved = MultiCursorEngine.moveWordLeft(cursors: multiCursor, primaryIndex: multiCursorPrimary, in: text)
        case "moveWordRight:", "moveWordForward:":
            moved = MultiCursorEngine.moveWordRight(cursors: multiCursor, primaryIndex: multiCursorPrimary, in: text)
        case "moveToBeginningOfLine:", "moveToLeftEndOfLine:":
            moved = MultiCursorEngine.moveToLineStart(cursors: multiCursor, primaryIndex: multiCursorPrimary, in: text)
        case "moveToEndOfLine:", "moveToRightEndOfLine:":
            moved = MultiCursorEngine.moveToLineEnd(cursors: multiCursor, primaryIndex: multiCursorPrimary, in: text)
        case "moveToBeginningOfDocument:":
            moved = MultiCursorEngine.moveToDocumentEdge(
                cursors: multiCursor,
                primaryIndex: multiCursorPrimary,
                in: text,
                start: true
            )
        case "moveToEndOfDocument:":
            moved = MultiCursorEngine.moveToDocumentEdge(
                cursors: multiCursor,
                primaryIndex: multiCursorPrimary,
                in: text,
                start: false
            )
        case "moveUp:":
            moved = visualMove(down: false, in: textView)
        case "moveDown:":
            moved = visualMove(down: true, in: textView)
        case "moveLeftAndModifySelection:":
            moved = MultiCursorEngine.extendLeft(cursors: multiCursor, primaryIndex: multiCursorPrimary, in: text)
        case "moveRightAndModifySelection:":
            moved = MultiCursorEngine.extendRight(cursors: multiCursor, primaryIndex: multiCursorPrimary, in: text)
        case "moveWordLeftAndModifySelection:", "moveWordBackwardAndModifySelection:":
            moved = MultiCursorEngine.extendWordLeft(cursors: multiCursor, primaryIndex: multiCursorPrimary, in: text)
        case "moveWordRightAndModifySelection:", "moveWordForwardAndModifySelection:":
            moved = MultiCursorEngine.extendWordRight(cursors: multiCursor, primaryIndex: multiCursorPrimary, in: text)
        case "moveToBeginningOfLineAndModifySelection:", "moveToLeftEndOfLineAndModifySelection:":
            moved = MultiCursorEngine.extendToLineStart(cursors: multiCursor, primaryIndex: multiCursorPrimary, in: text)
        case "moveToEndOfLineAndModifySelection:", "moveToRightEndOfLineAndModifySelection:":
            moved = MultiCursorEngine.extendToLineEnd(cursors: multiCursor, primaryIndex: multiCursorPrimary, in: text)
        default:
            return false
        }
        endMultiCursorBurst()
        install(cursors: moved.cursors, primaryIndex: moved.primaryIndex)
        return true
    }

    public func handleMultiCursorPaste(_ string: String) -> Bool {
        guard multiCursorIsActive(), let textView else { return false }
        let change = MultiCursorEngine.inserting(
            string,
            cursors: multiCursor,
            primaryIndex: multiCursorPrimary,
            in: textView.string
        )
        return apply(change, coalesce: false)
    }

    @discardableResult
    public func toggleMultiCursor(at utf16Index: Int) -> Bool {
        guard enabled(.multipleCursors), let textView else { return false }
        let text = textView.string
        let length = (text as NSString).length
        let index = min(max(0, utf16Index), length)

        if !multiCursorIsActive() {
            let normalized = MultiCursorEngine.normalized(
                [
                    MultiCursor(range: textView.selectedRange()),
                    MultiCursor(range: NSRange(location: index, length: 0))
                ],
                primaryIndex: 1,
                in: text
            )
            installSession(normalized.cursors, primaryIndex: normalized.primaryIndex)
            return true
        }

        if let hit = multiCursor.firstIndex(where: { contains($0.range, index: index) }) {
            var remaining = multiCursor
            let removed = remaining.remove(at: hit)
            if remaining.count < 2 {
                clearMultiCursor()
                if let survivor = remaining.first {
                    select(survivor.range)
                }
                return true
            }
            let primary: Int
            if hit == multiCursorPrimary {
                primary = nearestIndex(to: removed, in: remaining)
            } else if hit < multiCursorPrimary {
                primary = multiCursorPrimary - 1
            } else {
                primary = multiCursorPrimary
            }
            let normalized = MultiCursorEngine.normalized(remaining, primaryIndex: primary, in: text)
            installSession(normalized.cursors, primaryIndex: normalized.primaryIndex)
            return true
        }

        var cursors = multiCursor
        cursors.append(MultiCursor(range: NSRange(location: index, length: 0)))
        let normalized = MultiCursorEngine.normalized(cursors, primaryIndex: cursors.count - 1, in: text)
        installSession(normalized.cursors, primaryIndex: normalized.primaryIndex)
        return true
    }

    public func setRectangularRanges(
        _ ranges: [NSRange],
        primaryIndex: Int,
        stillSelecting: Bool = false
    ) {
        guard enabled(.multipleCursors), let textView else { return }
        endMultiCursorBurst()
        let text = textView.string
        if ranges.isEmpty {
            clearMultiCursor()
            return
        }
        if ranges.count == 1 {
            clearMultiCursor()
            select(ranges[0], stillSelecting: stillSelecting)
            return
        }
        let cursors = ranges.map { MultiCursor(range: $0) }
        let primary = min(max(0, primaryIndex), cursors.count - 1)
        let normalized = MultiCursorEngine.normalized(cursors, primaryIndex: primary, in: text)
        installSession(
            normalized.cursors,
            primaryIndex: normalized.primaryIndex,
            stillSelecting: stillSelecting
        )
    }

    public func clearMultiCursor() {
        endMultiCursorBurst()
        let hadSession = multiCursor.count >= 2
        multiCursor = []
        multiCursorPrimary = 0
        if hadSession {
            refreshMultiCursorChrome()
        }
    }

    /// Drops the session when a host sets a selection other than the primary caret.
    /// Does not write `selectedRange`, so Find and other callers keep the range they set.
    func noteExternalMultiCursorChange() {
        if updatingMultiCursor || !multiCursorIsActive() { return }
        guard let textView else { return }
        let index = min(max(0, multiCursorPrimary), multiCursor.count - 1)
        if NSEqualRanges(textView.selectedRange(), multiCursor[index].range) { return }
        endMultiCursorBurst()
        multiCursor = []
        multiCursorPrimary = 0
        refreshMultiCursorChrome()
    }

    // MARK: - Apply and undo

    private var tabReplacement: String {
        if enabled(.softTabs) {
            let width = max(1, context()?.style.tabWidth ?? 4)
            return String(repeating: " ", count: width)
        }
        return "\t"
    }

    private func editWithEngine(
        coalesce: Bool,
        change: (String) -> MultiCursorChange
    ) -> Bool {
        guard multiCursorIsActive(), let textView else { return false }
        return apply(change(textView.string), coalesce: coalesce)
    }

    @discardableResult
    private func apply(_ change: MultiCursorChange, coalesce: Bool) -> Bool {
        guard let textView, let storage = textView.textStorage else { return false }
        let replacements = change.replacements.sorted { $0.range.location > $1.range.location }
        let length = storage.length
        for replacement in replacements {
            guard replacement.range.location >= 0, NSMaxRange(replacement.range) <= length else {
                return false
            }
        }

        if !coalesce {
            endMultiCursorBurst()
        }

        let editing = !replacements.isEmpty
        let openedBurst = editing && multiCursorBurst == nil
        if openedBurst {
            beginBurst()
        }

        let undo = textView.undoManager
        if editing {
            undo?.disableUndoRegistration()
        }
        var allowed = true
        if editing {
            for replacement in replacements {
                if !textView.shouldChangeText(in: replacement.range, replacementString: replacement.text) {
                    allowed = false
                    break
                }
            }
        }
        if !allowed {
            undo?.enableUndoRegistration()
            if openedBurst {
                endMultiCursorBurst()
            }
            return false
        }

        let wasUpdating = updatingMultiCursor
        updatingMultiCursor = true
        defer {
            if !wasUpdating {
                updatingMultiCursor = false
            }
        }

        if editing {
            storage.beginEditing()
            for replacement in replacements {
                storage.replaceCharacters(in: replacement.range, with: replacement.text)
            }
            storage.endEditing()
            install(cursors: change.cursors, primaryIndex: change.primaryIndex)
            textView.didChangeText()
            undo?.enableUndoRegistration()
            if openedBurst {
                registerBurstUndo()
            }
            if let burst = multiCursorBurst {
                burst.afterText = textView.string
                burst.afterCursors = multiCursor
                burst.afterPrimary = multiCursorPrimary
            }
            if !coalesce {
                endMultiCursorBurst()
            }
        } else {
            install(cursors: change.cursors, primaryIndex: change.primaryIndex)
        }
        return true
    }

    private func beginBurst() {
        guard multiCursorBurst == nil, let textView else { return }
        textView.breakUndoCoalescing()
        let undo = textView.undoManager
        let floor = undo?.groupingLevel ?? 0
        if let undo, undo.groupingLevel == 0 {
            undo.beginUndoGrouping()
            // One beginUndoGrouping() outside an event opens the automatic
            // event group and a nested group. undo() throws when more than
            // one group is open, so keep a single group above the floor.
            while undo.groupingLevel > floor + 1 {
                undo.endUndoGrouping()
            }
        }
        multiCursorBurst = MultiCursorBurst(
            beforeText: textView.string,
            beforeCursors: multiCursor,
            beforePrimary: multiCursorPrimary,
            groupFloor: floor
        )
    }

    private func registerBurstUndo() {
        guard let burst = multiCursorBurst, !burst.undoRegistered else { return }
        burst.undoRegistered = true
        textView?.undoManager?.registerUndo(withTarget: self) { target in
            target.restore(burst, useBefore: true)
        }
    }

    private func endMultiCursorBurst() {
        guard let burst = multiCursorBurst else { return }
        if let undo = textView?.undoManager {
            while undo.groupingLevel > burst.groupFloor {
                undo.endUndoGrouping()
            }
        }
        multiCursorBurst = nil
    }

    private func restore(_ burst: MultiCursorBurst, useBefore: Bool) {
        let text = useBefore ? burst.beforeText : burst.afterText
        let cursors = useBefore ? burst.beforeCursors : burst.afterCursors
        let primary = useBefore ? burst.beforePrimary : burst.afterPrimary
        let wasUpdating = updatingMultiCursor
        updatingMultiCursor = true
        defer {
            if !wasUpdating {
                updatingMultiCursor = false
            }
        }
        let undo = textView?.undoManager
        undo?.disableUndoRegistration()
        let changed = writeDocument(text)
        install(cursors: cursors, primaryIndex: primary)
        if changed {
            textView?.didChangeText()
        }
        undo?.enableUndoRegistration()
        if multiCursorBurst === burst {
            multiCursorBurst = nil
        }
        undo?.registerUndo(withTarget: self) { target in
            target.restore(burst, useBefore: !useBefore)
        }
    }

    @discardableResult
    private func writeDocument(_ text: String) -> Bool {
        guard let textView, let storage = textView.textStorage else { return false }
        if storage.string == text { return false }
        let range = NSRange(location: 0, length: storage.length)
        let undo = textView.undoManager
        undo?.disableUndoRegistration()
        storage.replaceCharacters(in: range, with: text)
        undo?.enableUndoRegistration()
        return true
    }

    private func install(cursors: [MultiCursor], primaryIndex: Int, stillSelecting: Bool = false) {
        let wasUpdating = updatingMultiCursor
        updatingMultiCursor = true
        defer {
            if !wasUpdating {
                updatingMultiCursor = false
            }
        }
        multiCursor = cursors
        guard let textView, !cursors.isEmpty else {
            multiCursorPrimary = 0
            refreshMultiCursorChrome()
            return
        }
        let primary = min(max(0, primaryIndex), cursors.count - 1)
        multiCursorPrimary = primary
        textView.setSelectedRange(
            clamped(cursors[primary].range, to: textView.string),
            affinity: .downstream,
            stillSelecting: stillSelecting
        )
        refreshMultiCursorChrome()
    }

    /// Shows extra carets and restarts blinking after the stored ranges change.
    private func refreshMultiCursorChrome() {
        (textView as? MarkdownTextView)?.refreshMultiCursorChrome()
    }

    /// Fewer than two carets ends the session and selects the survivor.
    private func installSession(
        _ cursors: [MultiCursor],
        primaryIndex: Int,
        stillSelecting: Bool = false
    ) {
        if cursors.count < 2 {
            clearMultiCursor()
            if let only = cursors.first {
                select(only.range, stillSelecting: stillSelecting)
            }
            return
        }
        install(cursors: cursors, primaryIndex: primaryIndex, stillSelecting: stillSelecting)
    }

    private func select(_ range: NSRange, stillSelecting: Bool = false) {
        guard let textView else { return }
        let wasUpdating = updatingMultiCursor
        updatingMultiCursor = true
        textView.setSelectedRange(
            clamped(range, to: textView.string),
            affinity: .downstream,
            stillSelecting: stillSelecting
        )
        if !wasUpdating {
            updatingMultiCursor = false
        }
    }

    private func clamped(_ range: NSRange, to text: String) -> NSRange {
        let length = (text as NSString).length
        let location = min(max(0, range.location), length)
        let end: Int
        if range.length <= 0 {
            end = location
        } else {
            end = min(max(location, NSMaxRange(range)), length)
        }
        return NSRange(location: location, length: end - location)
    }

    private func contains(_ range: NSRange, index: Int) -> Bool {
        if range.length == 0 {
            return index == range.location
        }
        return index >= range.location && index < NSMaxRange(range)
    }

    private func nearestIndex(to removed: MultiCursor, in remaining: [MultiCursor]) -> Int {
        let target = removed.range.location
        var best = 0
        var bestDistance = Int.max
        for (index, cursor) in remaining.enumerated() {
            let distance = abs(cursor.range.location - target)
            let later = cursor.range.location > remaining[best].range.location
            if distance < bestDistance || (distance == bestDistance && later) {
                best = index
                bestDistance = distance
            }
        }
        return best
    }

    // MARK: - Visual lines

    private func visualMove(down: Bool, in textView: NSTextView) -> (cursors: [MultiCursor], primaryIndex: Int) {
        let text = textView.string
        guard let layoutManager = textView.layoutManager, let textContainer = textView.textContainer else {
            return logicalMove(down: down, in: text)
        }
        layoutManager.ensureLayout(for: textContainer)
        var prepared: [MultiCursor] = []
        var destinations: [Int] = []
        prepared.reserveCapacity(multiCursor.count)
        destinations.reserveCapacity(multiCursor.count)
        for cursor in multiCursor {
            let collapsed = min(max(0, NSMaxRange(cursor.range)), (text as NSString).length)
            let x = cursor.preferredX ?? insertionMinX(
                at: collapsed,
                layoutManager: layoutManager,
                textContainer: textContainer,
                text: text
            )
            var next = cursor
            next.preferredX = x
            prepared.append(next)
            destinations.append(
                visualDestination(
                    from: collapsed,
                    x: x,
                    down: down,
                    layoutManager: layoutManager,
                    textContainer: textContainer,
                    text: text
                )
            )
        }
        return MultiCursorEngine.placingCarets(
            prepared,
            primaryIndex: multiCursorPrimary,
            at: destinations,
            in: text,
            keepPreferredX: true
        )
    }

    private struct VisualFragment {
        var rect: NSRect
        var glyphRange: NSRange
        var isExtra: Bool
    }

    private func visualDestination(
        from caret: Int,
        x: CGFloat,
        down: Bool,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer,
        text: String
    ) -> Int {
        let length = (text as NSString).length
        guard let current = fragment(
            forCaret: caret,
            layoutManager: layoutManager,
            textContainer: textContainer,
            length: length
        ) else {
            return logicalDestination(from: caret, down: down, in: text)
        }
        guard let next = fragment(
            oneLineAwayFrom: current,
            down: down,
            layoutManager: layoutManager,
            textContainer: textContainer
        ) else {
            return down ? length : 0
        }
        if next.isExtra {
            return length
        }
        return index(
            atX: x,
            in: next,
            layoutManager: layoutManager,
            textContainer: textContainer,
            text: text
        )
    }

    private func fragment(
        forCaret caret: Int,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer,
        length: Int
    ) -> VisualFragment? {
        if length == 0 || layoutManager.numberOfGlyphs == 0 {
            return VisualFragment(
                rect: layoutManager.extraLineFragmentRect,
                glyphRange: NSRange(location: 0, length: 0),
                isExtra: true
            )
        }
        if caret >= length, layoutManager.extraLineFragmentRect.height > 0 {
            return VisualFragment(
                rect: layoutManager.extraLineFragmentRect,
                glyphRange: NSRange(location: layoutManager.numberOfGlyphs, length: 0),
                isExtra: true
            )
        }
        let probe = min(max(0, caret), length - 1)
        let glyph = layoutManager.glyphIndexForCharacter(at: probe)
        guard layoutManager.isValidGlyphIndex(glyph) else { return nil }
        var glyphRange = NSRange()
        let rect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &glyphRange)
        return VisualFragment(rect: rect, glyphRange: glyphRange, isExtra: false)
    }

    private func fragment(
        oneLineAwayFrom current: VisualFragment,
        down: Bool,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer
    ) -> VisualFragment? {
        var best: VisualFragment?
        let glyphs = layoutManager.glyphRange(for: textContainer)
        if glyphs.length > 0 {
            layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, range, _ in
                if down {
                    guard rect.minY >= current.rect.maxY - 0.1 else { return }
                    if best == nil || rect.minY < best!.rect.minY {
                        best = VisualFragment(rect: rect, glyphRange: range, isExtra: false)
                    }
                } else {
                    guard rect.maxY <= current.rect.minY + 0.1 else { return }
                    if best == nil || rect.maxY > best!.rect.maxY {
                        best = VisualFragment(rect: rect, glyphRange: range, isExtra: false)
                    }
                }
            }
        }
        if down, best == nil {
            let extra = layoutManager.extraLineFragmentRect
            if extra.height > 0, extra.minY >= current.rect.maxY - 0.1 {
                return VisualFragment(
                    rect: extra,
                    glyphRange: NSRange(location: layoutManager.numberOfGlyphs, length: 0),
                    isExtra: true
                )
            }
        }
        return best
    }

    private func index(
        atX x: CGFloat,
        in fragment: VisualFragment,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer,
        text: String
    ) -> Int {
        let ns = text as NSString
        let length = ns.length
        var fraction: CGFloat = 0
        var index = layoutManager.characterIndex(
            for: NSPoint(x: x, y: fragment.rect.midY),
            in: textContainer,
            fractionOfDistanceBetweenInsertionPoints: &fraction
        )
        if fraction >= 0.5, index >= 0, index < length {
            index = NSMaxRange(ns.rangeOfComposedCharacterSequence(at: index))
        }
        if fragment.glyphRange.length > 0 {
            let charRange = layoutManager.characterRange(forGlyphRange: fragment.glyphRange, actualGlyphRange: nil)
            let pieces = MultiCursorEngine.withoutLineBreak(charRange, in: text)
            if let limit = pieces.map(NSMaxRange).max(), index > limit {
                index = limit
            }
        }
        return min(max(0, index), length)
    }

    /// Horizontal position of the caret. `NSLayoutManager.insertionPointRect(forGlyphAt:in:)`
    /// is not in this SDK; the insertion-point list is the same minX in container coordinates.
    func insertionMinX(
        at utf16: Int,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer,
        text: String
    ) -> CGFloat {
        layoutManager.ensureLayout(for: textContainer)
        let length = (text as NSString).length
        let index = min(max(0, utf16), length)
        if length == 0 || layoutManager.numberOfGlyphs == 0 {
            let extra = layoutManager.extraLineFragmentUsedRect
            if extra.height > 0 { return extra.minX }
            return layoutManager.extraLineFragmentRect.minX
        }
        if index >= length, layoutManager.extraLineFragmentUsedRect.height > 0 {
            return layoutManager.extraLineFragmentUsedRect.minX
        }
        let probe = min(index, length - 1)
        let glyph = layoutManager.glyphIndexForCharacter(at: probe)
        guard layoutManager.isValidGlyphIndex(glyph) else { return 0 }
        var glyphRange = NSRange()
        let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &glyphRange)
        let count = layoutManager.getLineFragmentInsertionPoints(
            forCharacterAt: probe,
            alternatePositions: false,
            inDisplayOrder: false,
            positions: nil,
            characterIndexes: nil
        )
        guard count > 0 else {
            return fragment.minX + layoutManager.location(forGlyphAt: glyph).x
        }
        var positions = [CGFloat](repeating: 0, count: count)
        var indexes = [Int](repeating: 0, count: count)
        let filled = positions.withUnsafeMutableBufferPointer { positionBuffer in
            indexes.withUnsafeMutableBufferPointer { indexBuffer in
                layoutManager.getLineFragmentInsertionPoints(
                    forCharacterAt: probe,
                    alternatePositions: false,
                    inDisplayOrder: false,
                    positions: positionBuffer.baseAddress,
                    characterIndexes: indexBuffer.baseAddress
                )
            }
        }
        let limit = min(filled, count)
        guard limit > 0 else {
            return fragment.minX + layoutManager.location(forGlyphAt: glyph).x
        }
        if let match = indexes.prefix(limit).firstIndex(of: index) {
            return fragment.minX + positions[match]
        }
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        if index >= length || index >= NSMaxRange(charRange) {
            return fragment.minX + positions[limit - 1]
        }
        return fragment.minX + layoutManager.location(forGlyphAt: glyph).x
    }

    private func logicalMove(down: Bool, in text: String) -> (cursors: [MultiCursor], primaryIndex: Int) {
        let destinations = multiCursor.map { cursor in
            logicalDestination(from: NSMaxRange(cursor.range), down: down, in: text)
        }
        return MultiCursorEngine.placingCarets(
            multiCursor,
            primaryIndex: multiCursorPrimary,
            at: destinations,
            in: text,
            keepPreferredX: true
        )
    }

    private func logicalDestination(from utf16: Int, down: Bool, in text: String) -> Int {
        let ns = text as NSString
        let length = ns.length
        if length == 0 { return 0 }
        let location = min(max(0, utf16), length)
        if !down, location == 0 { return 0 }
        if down, location == length { return length }
        let probe = min(location == length ? length - 1 : location, length - 1)
        let line = ns.lineRange(for: NSRange(location: probe, length: 0))
        let content = MultiCursorEngine.withoutLineBreak(line, in: text).first
            ?? NSRange(location: line.location, length: 0)
        let column = max(0, location - content.location)
        if down {
            let nextStart = NSMaxRange(line)
            if nextStart >= length { return length }
            let nextLine = ns.lineRange(for: NSRange(location: min(nextStart, length - 1), length: 0))
            let nextContent = MultiCursorEngine.withoutLineBreak(nextLine, in: text).first
                ?? NSRange(location: nextLine.location, length: 0)
            return min(nextContent.location + column, NSMaxRange(nextContent))
        }
        if line.location == 0 { return 0 }
        let previous = ns.lineRange(for: NSRange(location: line.location - 1, length: 0))
        let previousContent = MultiCursorEngine.withoutLineBreak(previous, in: text).first
            ?? NSRange(location: previous.location, length: 0)
        return min(previousContent.location + column, NSMaxRange(previousContent))
    }
}
