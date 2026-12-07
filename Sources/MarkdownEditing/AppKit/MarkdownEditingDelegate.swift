import Foundation

/// Host-supplied completions for wiki titles and reference ids.
@MainActor
public protocol MarkdownEditingDelegate: AnyObject {
    /// Note / document titles for `[[` wiki completion.
    func markdownEditingWikiTitles(prefix: String) -> [String]

    /// Optional extra reference ids beyond those found in the document.
    func markdownEditingExtraReferenceIDs(prefix: String) -> [String]
}

public extension MarkdownEditingDelegate {
    func markdownEditingWikiTitles(prefix: String) -> [String] { [] }
    func markdownEditingExtraReferenceIDs(prefix: String) -> [String] { [] }
}
