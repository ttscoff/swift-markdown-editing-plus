import Foundation

public enum MoveBlock {
    public static func move(in context: EditingContext, down: Bool) -> TextEdit? {
        let ns = context.text as NSString
        let block = blockRange(at: context.selectedRange.location, in: context.text)
        guard block.length > 0 else { return nil }

        if down {
            let after = NSMaxRange(block)
            guard after < ns.length else { return nil }
            let next = blockRange(at: after, in: context.text)
            guard next.length > 0, NSMaxRange(next) <= ns.length else { return nil }
            let blockText = ns.substring(with: block)
            let nextText = ns.substring(with: next)
            let replacement = nextText + blockText
            let full = NSRange(location: block.location, length: NSMaxRange(next) - block.location)
            let newSel = NSRange(location: block.location + (nextText as NSString).length, length: block.length)
            return TextEdit(range: full, replacement: replacement, selectedRange: newSel)
        } else {
            guard block.location > 0 else { return nil }
            let prev = blockRange(at: block.location - 1, in: context.text)
            guard prev.location < block.location else { return nil }
            let blockText = ns.substring(with: block)
            let prevText = ns.substring(with: prev)
            let replacement = blockText + prevText
            let full = NSRange(location: prev.location, length: NSMaxRange(block) - prev.location)
            let newSel = NSRange(location: prev.location, length: block.length)
            return TextEdit(range: full, replacement: replacement, selectedRange: newSel)
        }
    }

    private static func blockRange(at location: Int, in text: String) -> NSRange {
        let line = LineHelpers.line(in: text, containing: location)
        if LineHelpers.locationIsInsideFence(in: text, location: location)
            || LineHelpers.isFenceLine(line.content) != nil {
            return fenceBlock(at: location, in: text)
        }
        if LineHelpers.listMatch(in: line.content) != nil {
            return listItemBlock(at: location, in: text)
        }
        // Paragraph: current line through contiguous non-blank? Spec says paragraph including newline
        return line.range
    }

    private static func fenceBlock(at location: Int, in text: String) -> NSRange {
        let ns = text as NSString
        var start = LineHelpers.line(in: text, containing: location)
        // walk up to opening fence
        var pos = start.range.location
        while pos >= 0 {
            let info = LineHelpers.line(in: text, containing: pos)
            if LineHelpers.isFenceLine(info.content) != nil {
                start = info
                // check if this is opening by scanning
                break
            }
            if info.range.location == 0 { break }
            pos = info.range.location - 1
        }
        // find opening: scan from doc start
        var inFence = false
        var openRange: NSRange?
        var closeRange: NSRange?
        var p = 0
        while p < ns.length {
            let info = LineHelpers.line(in: text, containing: p)
            if LineHelpers.isFenceLine(info.content) != nil {
                if !inFence {
                    inFence = true
                    openRange = info.range
                } else {
                    closeRange = info.range
                    if let open = openRange,
                       location >= open.location,
                       location < NSMaxRange(info.range) {
                        return NSRange(location: open.location, length: NSMaxRange(info.range) - open.location)
                    }
                    inFence = false
                    openRange = nil
                    closeRange = nil
                }
            }
            let next = NSMaxRange(info.range)
            if next <= p { break }
            p = next
        }
        _ = closeRange
        return start.range
    }

    private static func listItemBlock(at location: Int, in text: String) -> NSRange {
        let ns = text as NSString
        let start = LineHelpers.line(in: text, containing: location)
        let baseCol = LineHelpers.indentColumn(of: start.indent, tabWidth: 4)
        var end = start
        var pos = NSMaxRange(start.range)
        while pos < ns.length {
            let info = LineHelpers.line(in: text, containing: pos)
            if LineHelpers.isBlankOrWhitespace(info.content) {
                // peek further — blank may be inside nested item; stop if next is peer/outdent list or text
                let peekPos = NSMaxRange(info.range)
                if peekPos >= ns.length { break }
                let peek = LineHelpers.line(in: text, containing: peekPos)
                let peekCol = LineHelpers.indentColumn(of: peek.indent, tabWidth: 4)
                if let match = LineHelpers.listMatch(in: peek.content), peekCol <= baseCol {
                    _ = match
                    break
                }
                if LineHelpers.listMatch(in: peek.content) == nil && peekCol <= baseCol
                    && !LineHelpers.isBlankOrWhitespace(peek.content) {
                    break
                }
                end = info
                pos = peekPos
                continue
            }
            let col = LineHelpers.indentColumn(of: info.indent, tabWidth: 4)
            if let _ = LineHelpers.listMatch(in: info.content), col <= baseCol {
                break
            }
            if col <= baseCol && LineHelpers.listMatch(in: info.content) == nil {
                // continuation only if indented more than base content — treat non-indented as end
                if col <= baseCol && info.indent.count <= start.indent.count {
                    break
                }
            }
            if col > baseCol || (LineHelpers.listMatch(in: info.content) == nil && col >= baseCol) {
                end = info
                pos = NSMaxRange(info.range)
                continue
            }
            break
        }
        return NSRange(location: start.range.location, length: NSMaxRange(end.range) - start.range.location)
    }
}
