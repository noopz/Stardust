import os

enum Log {
    static let subsystem = "com.meme.Stardust"

    /// Filesystem scanning operations
    static let scanning = Logger(subsystem: subsystem, category: "scanning")
    /// UI lifecycle, navigation, user actions
    static let ui = Logger(subsystem: subsystem, category: "ui")
    /// File cleanup / deletion operations
    static let cleanup = Logger(subsystem: subsystem, category: "cleanup")
    /// Performance metrics, timings
    static let perf = Logger(subsystem: subsystem, category: "performance")
}
