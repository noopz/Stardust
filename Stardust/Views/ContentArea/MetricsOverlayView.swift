import SwiftUI

struct MetricsOverlayView: View {
    let snapshot: MetricsSnapshot
    let memoryBytes: Int64

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Files: \(snapshot.filesScanned)  Dirs: \(snapshot.directoriesScanned)")
            Text("Throughput: \(Int(snapshot.filesPerSecond)) files/sec")
            Text("Elapsed: \(snapshot.elapsed.formatted)")
            Text("Scanned: \(ByteFormatter.format(snapshot.bytesAccountedFor))")
            if memoryBytes > 0 {
                Text("Memory: \(ByteFormatter.format(UInt64(memoryBytes)))")
            }
            if snapshot.permissionErrors > 0 {
                Text("Permission errors: \(snapshot.permissionErrors)")
                    .foregroundStyle(.orange)
            }
            if !snapshot.phaseElapsed.isEmpty {
                Divider()
                ForEach(ScanMetrics.Phase.allCases, id: \.self) { phase in
                    if let d = snapshot.phaseElapsed[phase] {
                        Text("\(phase.rawValue): \(d.formatted)")
                    }
                }
            }
            if !snapshot.subPhaseElapsed.isEmpty {
                Divider()
                Text("Breakdown:").bold()
                ForEach(ScanMetrics.SubPhase.allCases, id: \.self) { sub in
                    if let d = snapshot.subPhaseElapsed[sub] {
                        Text("  \(sub.rawValue): \(d.formatted)")
                    }
                }
            }
        }
        .font(.system(.caption, design: .monospaced))
        .foregroundStyle(.white.opacity(0.85))
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}
