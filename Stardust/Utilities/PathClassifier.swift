import Foundation

/// Classifies filesystem paths to help users understand what's deletable.
enum PathBadge: Sendable {
    case system      // OS-critical, do not delete
    case reclaimable // Known cache/build artifact, safe to delete
    case none

    var label: String {
        switch self {
        case .system: "System"
        case .reclaimable: "Cache"
        case .none: ""
        }
    }
}

enum PathClassifier {
    // MARK: - System paths (never delete)

    private static let systemPrefixes: [String] = [
        "/System",
        "/usr",
        "/bin",
        "/sbin",
        "/Library/Apple",
        "/Library/SystemMigration",
        "/Library/Frameworks",
        "/Library/Extensions",
        "/private/var/db",
        "/private/var/folders",
        "/private/var/run",
        "/private/etc",
    ]

    // System directories within ~/Library that should not be deleted
    private static let systemLibraryNames: Set<String> = [
        "Accounts", "Accessibility", "AddressBook", "AssistantServices",
        "BiomeAgent", "CallHistoryDB", "CloudDocs", "CoreData",
        "DataAccess", "FaceTime", "FileProvider", "GameKit",
        "IdentityServices", "Knowledge", "LoginItems", "Mail",
        "Messages", "Metadata", "MobileDevice", "Passes",
        "PersonalizationPortrait", "Photos", "Safari", "Sharing",
        "SiriAnalytics", "Suggestions", "SyncServices",
    ]

    // MARK: - Reclaimable names (directory names that indicate safe-to-delete)

    private static let reclaimableNames: Set<String> = [
        // Build artifacts
        "DerivedData", "node_modules", ".venv", "__pycache__",
        "Carthage", ".next", ".nuxt", "dist",
        // Caches
        "Caches", "Cache", "CachedData", "CachedExtensionVSIXs",
        "GPUCache", "Code Cache", "ShaderCache", "shader_cache",
        "ScriptCache", "GrShaderCache",
        // Trash & temp
        ".Trash", "Trash", "tmp", "temp",
        // Package caches
        ".pnpm-store", "_cacache",
    ]

    // MARK: - Reclaimable path patterns

    private static let reclaimablePathContains: [String] = [
        "/Library/Caches/",
        "/Library/Logs/",
        "/.cache/",
        "/.gradle/caches",
        "/.cargo/registry",
        "/.npm/_cacache",
        "/DerivedData/",
        "/Service Worker/CacheStorage",
        "/CachedExtensionVSIXs",
        "/Library/Developer/Xcode/DerivedData",
        "/Library/Developer/CoreSimulator",
        "/.ollama/models",
        "/PersistentCache/",
        "/Media Cache",
        "/Code Cache/",
        "/GPUCache/",
    ]

    // MARK: - Reclaimable file extensions (when encountered standalone)

    private static let reclaimableExtensions: Set<String> = [
        "log", "crash", "ips", "core", "dmp",
        "tmp", "temp", "swp", "swo",
    ]

    // MARK: - Classification

    /// Classify a full filesystem path.
    static func classify(_ absolutePath: String) -> PathBadge {
        guard !absolutePath.isEmpty else { return .none }

        // System check — absolute prefixes
        for prefix in systemPrefixes {
            if absolutePath.hasPrefix(prefix) {
                return .system
            }
        }

        // System check — within ~/Library, certain directories are system-critical
        let home = NSHomeDirectory()
        if absolutePath.hasPrefix(home + "/Library/") {
            let afterLibrary = String(absolutePath.dropFirst((home + "/Library/").count))
            let topDir = afterLibrary.split(separator: "/", maxSplits: 1).first.map(String.init) ?? afterLibrary
            if systemLibraryNames.contains(topDir) {
                return .system
            }
        }

        // Reclaimable by path content
        for pattern in reclaimablePathContains {
            if absolutePath.contains(pattern) {
                return .reclaimable
            }
        }

        // Reclaimable by directory name
        let lastComponent = (absolutePath as NSString).lastPathComponent
        if reclaimableNames.contains(lastComponent) {
            return .reclaimable
        }

        // Reclaimable by file extension
        let ext = (lastComponent as NSString).pathExtension.lowercased()
        if reclaimableExtensions.contains(ext) {
            return .reclaimable
        }

        return .none
    }
}
