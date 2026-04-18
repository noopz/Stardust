import os

enum Signposts {
    static let scanSignposter = OSSignposter(subsystem: Log.subsystem, category: "Scan")
    static let layoutSignposter = OSSignposter(subsystem: Log.subsystem, category: "Layout")
    static let renderSignposter = OSSignposter(subsystem: Log.subsystem, category: "Render")

    /// Wrap a phase in a signpost interval for Instruments.
    static func measure<T>(
        _ signposter: OSSignposter,
        name: StaticString,
        around body: () async throws -> T
    ) async rethrows -> T {
        let state = signposter.beginInterval(name)
        defer { signposter.endInterval(name, state) }
        return try await body()
    }
}
