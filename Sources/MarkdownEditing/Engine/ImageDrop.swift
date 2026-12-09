import Foundation
import UniformTypeIdentifiers

public enum ImageDrop {
    /// Markdown for the image files in `fileURLs`, or nil when none are images.
    /// Destinations are relative to `documentURL`'s directory when that URL is a
    /// file on the same volume. Otherwise they are absolute POSIX paths.
    public static func markdown(for fileURLs: [URL], relativeTo documentURL: URL?) -> String? {
        let images = fileURLs.filter(isImageFile)
        guard !images.isEmpty else { return nil }
        return images.map { url in
            "![\(altText(for: url))](\(destination(for: url, relativeTo: documentURL)))"
        }.joined(separator: "\n")
    }

    static func isImageFile(_ url: URL) -> Bool {
        if url.pathExtension.lowercased() == "svg" { return true }
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image)
    }

    private static func altText(for url: URL) -> String {
        let stem = url.deletingPathExtension().lastPathComponent
        return stem
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "]", with: "\\]")
    }

    private static func destination(for file: URL, relativeTo documentURL: URL?) -> String {
        let target = file.standardizedFileURL
        let absolute = target.path
        guard let documentURL, documentURL.isFileURL, file.isFileURL else {
            return wrap(absolute)
        }
        let base = documentURL.standardizedFileURL.deletingLastPathComponent()
        guard sharesVolume(base, target) else { return wrap(absolute) }
        return wrap(relativePath(from: base, to: target))
    }

    private static func sharesVolume(_ directory: URL, _ file: URL) -> Bool {
        let key = URLResourceKey.volumeIdentifierKey
        guard let directoryID = try? directory.resourceValues(forKeys: [key]).volumeIdentifier,
              let fileID = try? file.resourceValues(forKeys: [key]).volumeIdentifier else {
            return true
        }
        return (directoryID as AnyObject).isEqual(fileID)
    }

    /// `base` is a directory. A file in that directory is `name.jpg`, not `./name.jpg`.
    private static func relativePath(from base: URL, to target: URL) -> String {
        func parts(_ url: URL) -> [String] {
            url.pathComponents.filter { $0 != "/" }
        }
        let from = parts(base)
        let to = parts(target)
        var index = 0
        while index < from.count, index < to.count, from[index] == to[index] {
            index += 1
        }
        let ups = Array(repeating: "..", count: from.count - index)
        let down = Array(to[index...])
        let relative = (ups + down).joined(separator: "/")
        return relative.isEmpty ? target.lastPathComponent : relative
    }

    private static func wrap(_ path: String) -> String {
        let needsBrackets = path.contains { character in
            character == " " || character == "\t" || character == "(" || character == ")" || character == "<"
        }
        return needsBrackets ? "<\(path)>" : path
    }
}
