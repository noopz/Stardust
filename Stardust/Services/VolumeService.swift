import Foundation
import AppKit

struct VolumeInfo: Identifiable {
    let id: URL
    let name: String
    let totalSize: UInt64
    let freeSize: UInt64
    let icon: NSImage

    var usedSize: UInt64 { totalSize - freeSize }
    var usedFraction: Double {
        totalSize > 0 ? Double(usedSize) / Double(totalSize) : 0
    }
}

enum VolumeService {
    static func mountedVolumes() -> [VolumeInfo] {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .effectiveIconKey,
        ]

        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: Array(keys),
            options: [.skipHiddenVolumes]
        ) else { return [] }

        return urls.compactMap { url -> VolumeInfo? in
            guard let values = try? url.resourceValues(forKeys: keys) else { return nil }
            let name = values.volumeName ?? url.lastPathComponent
            let total = UInt64(values.volumeTotalCapacity ?? 0)
            let free = UInt64(values.volumeAvailableCapacityForImportantUsage ?? 0)
            let icon = (values.effectiveIcon as? NSImage) ?? NSImage(systemSymbolName: "internaldrive", accessibilityDescription: nil)!

            return VolumeInfo(
                id: url,
                name: name,
                totalSize: total,
                freeSize: free,
                icon: icon
            )
        }
    }
}
