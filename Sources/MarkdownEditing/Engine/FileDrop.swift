import Foundation

/// Resolves a drop of files to Markdown.
public enum FileDrop {
    /// The provider wins when it returns non-blank Markdown.
    /// Otherwise image files become `![name](path)` when `imagesEnabled` is true.
    public static func markdown(
        for fileURLs: [URL],
        relativeTo documentURL: URL?,
        imagesEnabled: Bool = true,
        provider: (([URL]) -> String?)? = nil
    ) -> String? {
        if let provided = provider?(fileURLs)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !provided.isEmpty {
            return provided
        }
        guard imagesEnabled else { return nil }
        return ImageDrop.markdown(for: fileURLs, relativeTo: documentURL)
    }
}
