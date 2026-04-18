import Foundation

/// Thread-safe metrics collection for scan operations.
/// Workers call actor methods; UI reads snapshots via polling.
actor ScanMetrics {
    private(set) var filesScanned: Int = 0
    private(set) var directoriesScanned: Int = 0
    private(set) var bytesAccountedFor: UInt64 = 0
    private(set) var permissionErrors: Int = 0

    private var phaseStarts: [Phase: ContinuousClock.Instant] = [:]
    private(set) var phaseElapsed: [Phase: Duration] = [:]

    private var scanStart: ContinuousClock.Instant?

    // Sub-phase cumulative timing (reported at end of scan)
    private(set) var subPhaseElapsed: [SubPhase: Duration] = [:]

    enum Phase: String, CaseIterable, Sendable {
        case scan, treeBuild, layoutComputation, render
    }

    enum SubPhase: String, CaseIterable, Sendable {
        case dirListing = "Dir listing"
        case attrFetch = "Attr fetch"
        case lstatCalls = "lstat calls"
        case actorHops = "Actor hops"
        case treeOps = "Tree ops"
        case sizePropagation = "Size propagation"
    }

    func reset() {
        filesScanned = 0
        directoriesScanned = 0
        bytesAccountedFor = 0
        permissionErrors = 0
        phaseStarts = [:]
        phaseElapsed = [:]
        subPhaseElapsed = [:]
        scanStart = nil
    }

    func beginScan() {
        scanStart = .now
    }

    func recordFile(bytes: UInt64) {
        filesScanned += 1
        bytesAccountedFor += bytes
    }

    /// Batch record multiple files at once (reduces actor hops).
    func recordFiles(count: Int, bytes: UInt64) {
        filesScanned += count
        bytesAccountedFor += bytes
    }

    func recordDirectory() {
        directoriesScanned += 1
    }

    func recordDirectories(count: Int) {
        directoriesScanned += count
    }

    func recordPermissionError() {
        permissionErrors += 1
    }

    func recordPermissionErrors(count: Int) {
        permissionErrors += count
    }

    /// Record accumulated sub-phase timings from a scan pass.
    func recordSubPhaseTimings(_ timings: [SubPhase: Duration]) {
        for (phase, duration) in timings {
            subPhaseElapsed[phase, default: .zero] += duration
        }
    }

    func beginPhase(_ phase: Phase) {
        phaseStarts[phase] = .now
    }

    func endPhase(_ phase: Phase) {
        guard let start = phaseStarts[phase] else { return }
        phaseElapsed[phase] = ContinuousClock.now - start
    }

    func snapshot() -> MetricsSnapshot {
        let elapsed: Duration = if let s = scanStart {
            ContinuousClock.now - s
        } else {
            .zero
        }
        return MetricsSnapshot(
            filesScanned: filesScanned,
            directoriesScanned: directoriesScanned,
            bytesAccountedFor: bytesAccountedFor,
            permissionErrors: permissionErrors,
            elapsed: elapsed,
            phaseElapsed: phaseElapsed,
            subPhaseElapsed: subPhaseElapsed
        )
    }
}

struct MetricsSnapshot: Sendable {
    let filesScanned: Int
    let directoriesScanned: Int
    let bytesAccountedFor: UInt64
    let permissionErrors: Int
    let elapsed: Duration
    let phaseElapsed: [ScanMetrics.Phase: Duration]
    let subPhaseElapsed: [ScanMetrics.SubPhase: Duration]

    static let empty = MetricsSnapshot(
        filesScanned: 0,
        directoriesScanned: 0,
        bytesAccountedFor: 0,
        permissionErrors: 0,
        elapsed: .zero,
        phaseElapsed: [:],
        subPhaseElapsed: [:]
    )

    var filesPerSecond: Double {
        let seconds = elapsed.asSeconds
        guard seconds > 0 else { return 0 }
        return Double(filesScanned) / seconds
    }
}

extension Duration {
    var asSeconds: Double {
        let (s, atto) = self.components
        return Double(s) + Double(atto) * 1e-18
    }

    var formatted: String {
        let s = asSeconds
        if s < 1 {
            return String(format: "%.0fms", s * 1000)
        } else if s < 60 {
            return String(format: "%.1fs", s)
        } else {
            let min = Int(s) / 60
            let sec = Int(s) % 60
            return "\(min)m \(sec)s"
        }
    }
}
