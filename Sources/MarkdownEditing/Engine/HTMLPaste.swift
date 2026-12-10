import Foundation

/// Turns clipboard HTML into Markdown when it has real block structure.
/// A bold word or a single paragraph stays nil so the plain-text paste can win.
public enum HTMLPaste {
    public static func markdown(from html: String, bullet: String = "*") -> String? {
        guard hasBlockStructure(html) else { return nil }
        let root = Parser.parse(html)
        let rendered = Renderer(bullet: bullet).renderBlocks(root.children, depth: 0)
        let trimmed = rendered.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func hasBlockStructure(_ html: String) -> Bool {
        guard let regex = try? NSRegularExpression(
            pattern: #"<[\s/]*(h[1-6]|ul|ol|blockquote|pre|table|hr)\b"#,
            options: [.caseInsensitive]
        ) else { return false }
        let range = NSRange(location: 0, length: (html as NSString).length)
        return regex.firstMatch(in: html, range: range) != nil
    }
}

private struct HTMLNode {
    var name: String
    var attrs: [String: String] = [:]
    var text: String = ""
    var children: [HTMLNode] = []

    var isText: Bool { name.isEmpty }

    static func text(_ value: String) -> HTMLNode {
        HTMLNode(name: "", text: value)
    }
}

private enum HTMLEntities {
    static func decode(_ raw: String) -> String {
        guard raw.contains("&") else { return raw }
        var value = raw
        let named = [
            "&amp;": "&",
            "&lt;": "<",
            "&gt;": ">",
            "&quot;": "\"",
            "&apos;": "'",
            "&nbsp;": " "
        ]
        for (entity, replacement) in named where value.contains(entity) {
            value = value.replacingOccurrences(of: entity, with: replacement)
        }
        value = replaceNumeric(value, pattern: #"&#(\d+);"#, radix: 10)
        value = replaceNumeric(value, pattern: #"&#x([0-9a-fA-F]+);"#, radix: 16)
        return value
    }

    private static func replaceNumeric(_ value: String, pattern: String, radix: Int) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return value }
        let ns = value as NSString
        let matches = regex.matches(in: value, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return value }
        var result = value
        for match in matches.reversed() {
            let digits = ns.substring(with: match.range(at: 1))
            guard let code = UInt32(digits, radix: radix), let scalar = Unicode.Scalar(code) else { continue }
            result = (result as NSString).replacingCharacters(in: match.range, with: String(Character(scalar)))
        }
        return result
    }
}

private enum Parser {
    private static let voidTags: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"
    ]

    static func parse(_ html: String) -> HTMLNode {
        var root = HTMLNode(name: "root")
        var stack = [root]
        let chars = Array(html)
        var index = 0

        func appendText(_ text: String) {
            guard !text.isEmpty, !stack.isEmpty else { return }
            stack[stack.count - 1].children.append(.text(HTMLEntities.decode(text)))
        }

        while index < chars.count {
            if chars[index] == "<" {
                if starts(chars, at: index, with: "<!--") {
                    index = skipUntil(chars, from: index + 4, marker: "-->")
                    continue
                }
                if index + 1 < chars.count, chars[index + 1] == "/" {
                    let close = readName(chars, from: index + 2)
                    index = skipToTagEnd(chars, from: close.next)
                    pop(close.name, stack: &stack)
                    continue
                }
                if index + 1 < chars.count, chars[index + 1] == "!" || chars[index + 1] == "?" {
                    index = skipToTagEnd(chars, from: index + 2)
                    continue
                }
                let name = readName(chars, from: index + 1)
                let attrs = readAttributes(chars, from: name.next)
                index = attrs.next
                let tag = name.name.lowercased()
                guard !tag.isEmpty else { continue }
                let node = HTMLNode(name: tag, attrs: attrs.values)
                let selfClosing = attrs.selfClosing || voidTags.contains(tag)
                if selfClosing {
                    stack[stack.count - 1].children.append(node)
                } else if tag == "script" || tag == "style" {
                    index = skipUntil(chars, from: index, marker: "</\(tag)")
                    index = skipToTagEnd(chars, from: index)
                } else {
                    stack.append(node)
                }
            } else {
                var text = ""
                while index < chars.count, chars[index] != "<" {
                    text.append(chars[index])
                    index += 1
                }
                appendText(text)
            }
        }

        while stack.count > 1 {
            let done = stack.removeLast()
            stack[stack.count - 1].children.append(done)
        }
        root = stack[0]
        return root
    }

    private static func pop(_ name: String, stack: inout [HTMLNode]) {
        let tag = name.lowercased()
        guard stack.contains(where: { $0.name == tag }) else { return }
        while stack.count > 1 {
            let done = stack.removeLast()
            stack[stack.count - 1].children.append(done)
            if done.name == tag { break }
        }
    }

    private static func starts(_ chars: [Character], at index: Int, with marker: String) -> Bool {
        let markerChars = Array(marker)
        guard index + markerChars.count <= chars.count else { return false }
        return Array(chars[index..<(index + markerChars.count)]) == markerChars
    }

    private static func skipUntil(_ chars: [Character], from index: Int, marker: String) -> Int {
        let markerChars = Array(marker.lowercased())
        var i = index
        while i + markerChars.count <= chars.count {
            let slice = chars[i..<(i + markerChars.count)].map { Character(String($0).lowercased()) }
            if slice == markerChars { return i + markerChars.count }
            i += 1
        }
        return chars.count
    }

    private static func skipToTagEnd(_ chars: [Character], from index: Int) -> Int {
        var i = index
        var openQuote: Character?
        while i < chars.count {
            let ch = chars[i]
            if let current = openQuote {
                if ch == current { openQuote = nil }
            } else if ch == "\"" || ch == "'" {
                openQuote = ch
            } else if ch == ">" {
                return i + 1
            }
            i += 1
        }
        return i
    }

    private static func readName(_ chars: [Character], from index: Int) -> (name: String, next: Int) {
        var i = index
        while i < chars.count, chars[i].isWhitespace { i += 1 }
        var name = ""
        while i < chars.count, chars[i].isLetter || chars[i].isNumber || chars[i] == "-" || chars[i] == ":" {
            name.append(chars[i])
            i += 1
        }
        return (name, i)
    }

    private static func readAttributes(
        _ chars: [Character],
        from index: Int
    ) -> (values: [String: String], next: Int, selfClosing: Bool) {
        var i = index
        var values: [String: String] = [:]
        var selfClosing = false
        while i < chars.count {
            while i < chars.count, chars[i].isWhitespace { i += 1 }
            if i >= chars.count { break }
            if chars[i] == ">" { return (values, i + 1, selfClosing) }
            if chars[i] == "/" {
                selfClosing = true
                i += 1
                continue
            }
            let name = readName(chars, from: i)
            i = name.next
            guard !name.name.isEmpty else { break }
            while i < chars.count, chars[i].isWhitespace { i += 1 }
            var raw = ""
            if i < chars.count, chars[i] == "=" {
                i += 1
                while i < chars.count, chars[i].isWhitespace { i += 1 }
                if i < chars.count, chars[i] == "\"" || chars[i] == "'" {
                    let quote = chars[i]
                    i += 1
                    while i < chars.count, chars[i] != quote {
                        raw.append(chars[i])
                        i += 1
                    }
                    if i < chars.count { i += 1 }
                } else {
                    while i < chars.count, !chars[i].isWhitespace, chars[i] != ">" && chars[i] != "/" {
                        raw.append(chars[i])
                        i += 1
                    }
                }
            }
            values[name.name.lowercased()] = HTMLEntities.decode(raw)
        }
        return (values, i, selfClosing)
    }
}

private struct Renderer {
    var bullet: String

    func renderBlocks(_ children: [HTMLNode], depth: Int) -> String {
        var blocks: [String] = []
        var inline = ""

        func flush() {
            let text = normalize(inline)
            if !text.isEmpty { blocks.append(text) }
            inline = ""
        }

        for child in children {
            if child.isText {
                inline += child.text
                continue
            }
            if isBlock(child.name) {
                flush()
                let block = renderBlock(child, depth: depth)
                if !block.isEmpty { blocks.append(block) }
            } else if transparent(child.name) {
                flush()
                let inner = renderBlocks(child.children, depth: depth)
                if !inner.isEmpty { blocks.append(inner) }
            } else {
                inline += inlinePiece(child, depth: depth)
            }
        }
        flush()
        return blocks.joined(separator: "\n\n")
    }

    private func renderBlock(_ node: HTMLNode, depth: Int) -> String {
        switch node.name {
        case "h1", "h2", "h3", "h4", "h5", "h6":
            let level = Int(node.name.dropFirst()) ?? 1
            let text = normalize(inlineContents(node, depth: depth))
            return String(repeating: "#", count: level) + " " + text
        case "p":
            return normalize(inlineContents(node, depth: depth))
        case "ul":
            return renderList(node, ordered: false, depth: depth)
        case "ol":
            return renderList(node, ordered: true, depth: depth)
        case "blockquote":
            let inner = renderBlocks(node.children, depth: depth)
            guard !inner.isEmpty else { return "" }
            return inner.split(separator: "\n", omittingEmptySubsequences: false)
                .map { "> \($0)" }
                .joined(separator: "\n")
        case "pre":
            let language = codeLanguage(node)
            let body = fenceBody(node)
            let opener = language.isEmpty ? "```" : "```\(language)"
            return "\(opener)\n\(body)\n```"
        case "table":
            return renderTable(node)
        case "hr":
            return "---"
        default:
            return ""
        }
    }

    private func renderList(_ node: HTMLNode, ordered: Bool, depth: Int) -> String {
        var number = 1
        var lines: [String] = []
        let indent = String(repeating: "  ", count: depth)
        for child in node.children where child.name == "li" {
            let content = normalize(inlineContents(child, depth: depth))
            let marker = ordered ? "\(number). " : "\(bullet) "
            number += 1
            let parts = content.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            if parts.isEmpty || (parts.count == 1 && parts[0].isEmpty) {
                lines.append(indent + marker.trimmingCharacters(in: .whitespaces))
                continue
            }
            lines.append(indent + marker + parts[0])
            lines.append(contentsOf: parts.dropFirst())
        }
        return lines.joined(separator: "\n")
    }

    private func renderTable(_ table: HTMLNode) -> String {
        var rows: [[String]] = []
        func walk(_ node: HTMLNode) {
            if node.name == "tr" {
                let cells = node.children.compactMap { child -> String? in
                    guard child.name == "td" || child.name == "th" else { return nil }
                    return normalize(inlineContents(child, depth: 0))
                        .replacingOccurrences(of: "|", with: "\\|")
                }
                if !cells.isEmpty { rows.append(cells) }
                return
            }
            for child in node.children where child.name != "table" {
                walk(child)
            }
        }
        for child in table.children { walk(child) }
        guard let columns = rows.map(\.count).max(), columns > 0 else { return "" }
        func line(_ cells: [String]) -> String {
            var padded = cells
            while padded.count < columns { padded.append("") }
            return "| " + padded.joined(separator: " | ") + " |"
        }
        var lines = [line(rows[0]), "| " + Array(repeating: "---", count: columns).joined(separator: " | ") + " |"]
        lines.append(contentsOf: rows.dropFirst().map(line))
        return lines.joined(separator: "\n")
    }

    private func inlineContents(_ node: HTMLNode, depth: Int) -> String {
        node.children.map { inlinePiece($0, depth: depth) }.joined()
    }

    private func inlinePiece(_ node: HTMLNode, depth: Int) -> String {
        if node.isText { return node.text }
        switch node.name {
        case "br":
            return "\n"
        case "b", "strong":
            let inner = normalize(inlineContents(node, depth: depth))
            return inner.isEmpty ? "" : "**\(inner)**"
        case "i", "em":
            let inner = normalize(inlineContents(node, depth: depth))
            return inner.isEmpty ? "" : "*\(inner)*"
        case "code":
            return "`\(rawText(node))`"
        case "a":
            let text = normalize(inlineContents(node, depth: depth))
            let href = node.attrs["href"] ?? ""
            guard !href.isEmpty else { return text }
            return "[\(text)](\(href))"
        case "ul":
            return "\n" + renderList(node, ordered: false, depth: depth + 1)
        case "ol":
            return "\n" + renderList(node, ordered: true, depth: depth + 1)
        case "p":
            return inlineContents(node, depth: depth)
        default:
            return inlineContents(node, depth: depth)
        }
    }

    private func codeLanguage(_ node: HTMLNode) -> String {
        if let language = language(in: node.attrs["class"]) { return language }
        for child in node.children where child.name == "code" {
            if let language = language(in: child.attrs["class"]) { return language }
        }
        return ""
    }

    private func language(in className: String?) -> String? {
        guard let className else { return nil }
        for part in className.split(separator: " ") {
            let token = String(part)
            if token.hasPrefix("language-"), token.count > "language-".count {
                return String(token.dropFirst("language-".count))
            }
            if token.hasPrefix("lang-"), token.count > "lang-".count {
                return String(token.dropFirst("lang-".count))
            }
        }
        return nil
    }

    private func fenceBody(_ node: HTMLNode) -> String {
        var text = rawText(node)
        if text.hasPrefix("\r\n") {
            text.removeFirst(2)
        } else if text.hasPrefix("\n") || text.hasPrefix("\r") {
            text.removeFirst()
        }
        if text.hasSuffix("\r\n") {
            text.removeLast(2)
        } else if text.hasSuffix("\n") || text.hasSuffix("\r") {
            text.removeLast()
        }
        return text
    }

    private func rawText(_ node: HTMLNode) -> String {
        if node.isText { return node.text }
        return node.children.map(rawText).joined()
    }

    private func isBlock(_ name: String) -> Bool {
        switch name {
        case "h1", "h2", "h3", "h4", "h5", "h6", "p", "ul", "ol", "blockquote", "pre", "table", "hr":
            return true
        default:
            return false
        }
    }

    private func transparent(_ name: String) -> Bool {
        switch name {
        case "div", "section", "article", "main", "body", "html", "header", "footer", "span":
            return name != "span"
        default:
            return false
        }
    }

    private func normalize(_ raw: String) -> String {
        var result = ""
        var pendingSpace = false
        var afterNewline = true
        for character in raw {
            if character == "\n" {
                while result.last == " " || result.last == "\t" { result.removeLast() }
                result.append("\n")
                pendingSpace = false
                afterNewline = true
            } else if character == " " || character == "\t" {
                if afterNewline {
                    result.append(character)
                } else {
                    pendingSpace = true
                }
            } else {
                if pendingSpace {
                    result.append(" ")
                }
                pendingSpace = false
                afterNewline = false
                result.append(character)
            }
        }
        while result.last == " " || result.last == "\t" { result.removeLast() }
        while result.first == "\n" || result.first == "\r" { result.removeFirst() }
        while result.last == "\n" || result.last == "\r" { result.removeLast() }
        return result
    }
}
