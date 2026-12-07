import Foundation

public enum NewlineBehavior {
    public struct Options: Sendable {
        public var codeFencePairing: Bool
        public var listContinuation: Bool
        public var emptyItemCleanup: Bool
        public var blockquoteContinuation: Bool
        public var headerContinuation: Bool
        public var tableRowContinuation: Bool

        public init(
            codeFencePairing: Bool = true,
            listContinuation: Bool = true,
            emptyItemCleanup: Bool = true,
            blockquoteContinuation: Bool = true,
            headerContinuation: Bool = true,
            tableRowContinuation: Bool = true
        ) {
            self.codeFencePairing = codeFencePairing
            self.listContinuation = listContinuation
            self.emptyItemCleanup = emptyItemCleanup
            self.blockquoteContinuation = blockquoteContinuation
            self.headerContinuation = headerContinuation
            self.tableRowContinuation = tableRowContinuation
        }
    }

    public static func edit(in context: EditingContext, options: Options) -> TextEdit? {
        let loc = context.selectedRange.location
        let line = LineHelpers.line(in: context.text, containing: loc)

        if options.codeFencePairing,
           let fence = LineHelpers.isFenceLine(line.content),
           isOpeningFence(in: context.text, at: line.range.location) {
            // Pair only for an opening fence (even number of fences before this line).
            let indent = line.indent
            let insertion = "\n\(indent)\n\(indent)\(fence.marker)"
            let afterContent = line.range.location + (line.content as NSString).length
            return TextEdit(
                range: NSRange(location: afterContent, length: 0),
                replacement: insertion,
                selectedRange: NSRange(location: afterContent + 1 + (indent as NSString).length, length: 0)
            )
        }

        if options.listContinuation || options.emptyItemCleanup,
           let list = LineHelpers.listMatch(in: line.content) {
            let onlyMarker = list.content.trimmingCharacters(in: .whitespaces).isEmpty
            if onlyMarker, options.emptyItemCleanup {
                return TextEdit(
                    range: line.range,
                    replacement: "\n",
                    selectedRange: NSRange(location: line.range.location, length: 0)
                )
            }
            if options.listContinuation {
                let indent = line.indent
                let nextMarker: String
                switch list.kind {
                case .unordered(let bullet):
                    nextMarker = "\(bullet) "
                case .ordered(_, let delim):
                    let next = LineHelpers.nextOrderedNumber(
                        in: context.text,
                        indent: indent,
                        before: loc,
                        tabWidth: context.style.tabWidth
                    )
                    // Prefer continuing from current number + 1 when on this line
                    if case .ordered(let number, _) = list.kind {
                        nextMarker = "\(number + 1)\(delim) "
                    } else {
                        nextMarker = "\(next)\(delim) "
                    }
                case .task(_, let bullet):
                    nextMarker = "\(bullet) [ ] "
                }
                let insertion = "\n\(indent)\(nextMarker)"
                let afterContent = line.range.location + (line.content as NSString).length
                return TextEdit.insert(insertion, at: afterContent)
            }
        }

        if options.blockquoteContinuation,
           let quote = LineHelpers.blockquotePrefix(of: line.content) {
            let onlyMarker = quote.content.trimmingCharacters(in: .whitespaces).isEmpty
            if onlyMarker, options.emptyItemCleanup {
                return TextEdit(
                    range: line.range,
                    replacement: "\n",
                    selectedRange: NSRange(location: line.range.location, length: 0)
                )
            }
            let afterContent = line.range.location + (line.content as NSString).length
            return TextEdit.insert("\n\(quote.prefix)", at: afterContent)
        }

        if options.headerContinuation {
            let body = LineHelpers.stripLeadingWhitespace(line.content)
            if let header = headerMatch(body) {
                let onlyHashes = header.content.trimmingCharacters(in: .whitespaces).isEmpty
                if onlyHashes {
                    return TextEdit(
                        range: line.range,
                        replacement: "\n",
                        selectedRange: NSRange(location: line.range.location, length: 0)
                    )
                }
                // Title-case optional; just break out of header on newline
                let afterContent = line.range.location + (line.content as NSString).length
                return TextEdit.insert("\n", at: afterContent)
            }
        }

        if options.tableRowContinuation,
           let tableEdit = tableNewline(in: context, line: line) {
            return tableEdit
        }

        return nil
    }

    private static func isOpeningFence(in text: String, at location: Int) -> Bool {
        var count = 0
        var pos = 0
        let ns = text as NSString
        while pos < location && pos < ns.length {
            let info = LineHelpers.line(in: text, containing: pos)
            if info.range.location >= location { break }
            if LineHelpers.isFenceLine(info.content) != nil {
                count += 1
            }
            let next = NSMaxRange(info.range)
            if next <= pos { break }
            pos = next
        }
        return count % 2 == 0
    }

    private static func headerMatch(_ body: String) -> (level: Int, content: String)? {
        guard let regex = try? NSRegularExpression(pattern: #"^(#{1,6})\s+(.*)$"#),
              let match = regex.firstMatch(
                in: body,
                range: NSRange(location: 0, length: (body as NSString).length)
              ),
              let hashes = Range(match.range(at: 1), in: body),
              let content = Range(match.range(at: 2), in: body) else {
            return nil
        }
        return (String(body[hashes]).count, String(body[content]))
    }

    private static func tableNewline(in context: EditingContext, line: LineInfo) -> TextEdit? {
        let content = line.content
        guard content.contains("|"),
              content.trimmingCharacters(in: .whitespaces).hasPrefix("|")
                || content.contains("|") else {
            return nil
        }
        // Simple pipe table row: split cells and create empty row with same structure
        let trimmed = content.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") else { return nil }
        let parts = content.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count >= 3 else { return nil }
        var newCells: [String] = []
        for (index, part) in parts.enumerated() {
            if index == 0 || index == parts.count - 1 {
                newCells.append(String(part))
            } else {
                let width = max(1, part.count)
                newCells.append(String(repeating: " ", count: width))
            }
        }
        // If this looks like a separator row, don't continue
        let inner = parts.dropFirst().dropLast()
        if inner.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).allSatisfy { $0 == "-" || $0 == ":" || $0 == " " } }) {
            return nil
        }
        let newRow = newCells.joined(separator: "|")
        let afterContent = line.range.location + (line.content as NSString).length
        let insertion = "\n\(newRow)"
        // Place cursor in first cell
        let firstCellOffset = 1 + (newCells.first?.count ?? 0)
        return TextEdit(
            range: NSRange(location: afterContent, length: 0),
            replacement: insertion,
            selectedRange: NSRange(location: afterContent + 1 + firstCellOffset, length: 0)
        )
    }
}
