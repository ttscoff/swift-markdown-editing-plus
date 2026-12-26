import Foundation

enum FenceLanguageCompletion {
    struct Context: Sendable, Equatable {
        var range: NSRange

        static let none = Context(
            range: NSRange(location: NSNotFound, length: 0)
        )

        var isActive: Bool { range.location != NSNotFound }
    }

    static func context(in document: String, at location: Int) -> Context {
        let ns = document as NSString
        guard location >= 0, location <= ns.length else { return .none }

        let line = LineHelpers.line(in: document, containing: location)
        let contentEnd = line.range.location + (line.content as NSString).length
        guard location == contentEnd else { return .none }
        guard let fence = LineHelpers.isFenceLine(line.content), !fence.language.isEmpty else {
            return .none
        }
        guard line.content.hasSuffix(fence.language) else { return .none }
        guard isOpeningFence(in: document, at: line.range.location) else { return .none }

        let language = fence.language as NSString
        let languageStart = contentEnd - language.length
        guard languageStart >= line.range.location else { return .none }
        return Context(range: NSRange(location: languageStart, length: language.length))
    }

    static func candidates(query: String) -> [String] {
        let filtered: [String]
        if query.isEmpty {
            filtered = FenceLanguageIdentifiers.all
        } else {
            filtered = FenceLanguageIdentifiers.all.filter {
                $0.range(of: query, options: [.caseInsensitive, .anchored]) != nil
            }
        }
        return filtered.sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    private static func isOpeningFence(in text: String, at location: Int) -> Bool {
        var inFence = false
        var fenceMarker: String?
        var pos = 0
        let ns = text as NSString
        while pos < ns.length {
            let info = LineHelpers.line(in: text, containing: pos)
            let lineStart = info.range.location
            if lineStart == location {
                return !inFence && LineHelpers.isFenceLine(info.content) != nil
            }
            if lineStart > location { break }

            if let fence = LineHelpers.isFenceLine(info.content) {
                if !inFence {
                    inFence = true
                    fenceMarker = String(fence.marker.prefix(1))
                } else if let marker = fenceMarker, fence.marker.hasPrefix(marker) {
                    inFence = false
                    fenceMarker = nil
                }
            }

            let next = NSMaxRange(info.range)
            if next <= pos { break }
            pos = next
        }
        return false
    }
}
