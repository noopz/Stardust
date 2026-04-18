import AppKit
import UniformTypeIdentifiers

/// LRU cache for file type icons, keyed by file extension.
/// Avoids repeated NSWorkspace.icon(for:) calls during scroll.
final class IconCache: @unchecked Sendable {
    static let shared = IconCache()

    private var cache: [String: NSImage] = [:]
    private let defaultIcon = NSWorkspace.shared.icon(for: .item)

    func icon(forFilename filename: String) -> NSImage {
        let ext = (filename as NSString).pathExtension.lowercased()
        guard !ext.isEmpty else { return defaultIcon }

        if let cached = cache[ext] {
            return cached
        }

        let image: NSImage
        if let utType = UTType(filenameExtension: ext) {
            image = NSWorkspace.shared.icon(for: utType)
        } else {
            image = defaultIcon
        }
        cache[ext] = image
        return image
    }
}
