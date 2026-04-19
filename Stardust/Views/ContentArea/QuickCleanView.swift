import SwiftUI
import AppKit

struct QuickCleanView: View {
    @Environment(AppState.self) private var appState
    @State private var detectionResults: [JunkDetector.Result] = []
    @State private var expandedCategories: Set<String> = []
    @State private var isDetecting = false
    @State private var lastDetectedScanRoot: URL?
    @State private var lastDetectedNodeCount = 0
    @State private var detectionTask: Task<Void, Never>?

    private var totalReclaimable: UInt64 {
        detectionResults.reduce(0) { $0 + $1.totalSize }
    }

    private var highConfidenceTotal: UInt64 {
        detectionResults.reduce(0) { total, result in
            total + result.instances.filter { $0.confidence == .high }.reduce(0) { $0 + $1.size }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Space Reclaimers")
                        .font(.headline.bold())
                        .foregroundStyle(Theme.textPrimary)
                    if !detectionResults.isEmpty {
                        HStack(spacing: 6) {
                            Text("\(ByteFormatter.format(highConfidenceTotal)) recommended")
                                .font(.caption.bold())
                                .foregroundStyle(Theme.accentGreen)
                            Text("·")
                                .foregroundStyle(Theme.textTertiary)
                            Text("\(ByteFormatter.format(totalReclaimable)) total")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                            Text("·")
                                .foregroundStyle(Theme.textTertiary)
                            let totalInstances = detectionResults.reduce(0) { $0 + $1.instances.count }
                            Text("\(totalInstances) items in \(detectionResults.count) categories")
                                .font(.caption)
                                .foregroundStyle(Theme.textTertiary)
                        }
                    } else {
                        Text("Scans for caches, build artifacts, and stale data across your disk")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().overlay(Theme.borderSubtle)

            if appState.tree.nodeCount == 0 {
                noScanState
            } else if case .scanning = appState.scanStatus {
                scanningState
            } else if isDetecting {
                detectingState
            } else if detectionResults.isEmpty {
                cleanState
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(detectionResults, id: \.category.id) { result in
                            CategorySection(
                                result: result,
                                isExpanded: expandedCategories.contains(result.category.id),
                                onToggleExpand: {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        if expandedCategories.contains(result.category.id) {
                                            expandedCategories.remove(result.category.id)
                                        } else {
                                            expandedCategories.insert(result.category.id)
                                        }
                                    }
                                },
                                onRevealInFinder: { path in
                                    NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: "")
                                },
                                onSelect: { nodeIndex in
                                    appState.toggleSelection(nodeIndex)
                                },
                                onSelectAll: { indices in
                                    for idx in indices {
                                        if !appState.selectedIndices.contains(idx) {
                                            appState.toggleSelection(idx)
                                        }
                                    }
                                },
                                onFocusInSunburst: { nodeIndex in
                                    // Navigate sunburst to the parent directory of this item
                                    let parentIdx = appState.tree.nodes[nodeIndex].parentIndex
                                    let target = parentIdx >= 0 ? parentIdx : nodeIndex
                                    withAnimation(.spring(duration: 0.3)) {
                                        appState.focusedNodeIndex = target
                                    }
                                },
                                selectedIndices: appState.selectedIndices
                            )
                        }
                    }
                    .padding(8)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .background(Theme.bgElevated)
        .onChange(of: appState.scanStatus) {
            runDetection()
        }
        .onChange(of: appState.currentScanRoot) {
            runDetection()
        }
        .onChange(of: appState.treeVersion) {
            // After trash operations, prune instances whose nodes are now zero-size
            refreshAfterTrash()
        }
        .onAppear {
            runDetection()
        }
    }

    private func runDetection() {
        // Cancel any in-flight detection before starting or clearing
        detectionTask?.cancel()
        detectionTask = nil

        guard appState.tree.nodeCount > 0, case .completed = appState.scanStatus,
              let root = appState.currentScanRoot else {
            detectionResults = []
            lastDetectedScanRoot = nil
            lastDetectedNodeCount = 0
            isDetecting = false
            return
        }
        // Skip if we already detected for this exact scan
        guard appState.tree.nodeCount != lastDetectedNodeCount
           || root != lastDetectedScanRoot else { return }

        isDetecting = true
        let tree = appState.tree
        let scanRoot = root
        detectionTask = Task.detached {
            var detector = JunkDetector(tree: tree, scanRoot: scanRoot)
            let results = detector.detect()
            guard !Task.isCancelled else { return }
            await MainActor.run {
                detectionResults = results
                lastDetectedScanRoot = scanRoot
                lastDetectedNodeCount = tree.nodeCount
                isDetecting = false
            }
        }
    }

    /// After a trash operation, filter out instances whose tree nodes are now zero-size
    /// instead of re-running the full (expensive) detection.
    private func refreshAfterTrash() {
        detectionResults = detectionResults.compactMap { result in
            let liveInstances = result.instances.filter { instance in
                instance.id < appState.tree.nodeCount && appState.tree.nodes[instance.id].size > 0
            }
            guard !liveInstances.isEmpty else { return nil }
            return JunkDetector.Result(category: result.category, instances: liveInstances)
        }
    }

    // MARK: - Empty states

    private var noScanState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "externaldrive")
                .font(.system(size: 40))
                .foregroundStyle(Theme.textTertiary)
            Text("Scan a volume to find reclaimable space")
                .font(.callout)
                .foregroundStyle(Theme.textTertiary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var detectingState: some View {
        VStack(spacing: 12) {
            Spacer()
            ProgressView()
                .controlSize(.large)
            Text("Analyzing scan results...")
                .font(.callout)
                .foregroundStyle(Theme.textSecondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var scanningState: some View {
        VStack(spacing: 12) {
            Spacer()
            ProgressView()
                .controlSize(.large)
            Text("Scan in progress...")
                .font(.callout)
                .foregroundStyle(Theme.textSecondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var cleanState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "sparkles")
                .font(.system(size: 40))
                .foregroundStyle(Theme.accentGreen)
            Text("No reclaimable space found")
                .font(.callout)
                .foregroundStyle(Theme.textSecondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Category Section

private struct CategorySection: View {
    let result: JunkDetector.Result
    let isExpanded: Bool
    let onToggleExpand: () -> Void
    let onRevealInFinder: (String) -> Void
    let onSelect: (Int) -> Void
    let onSelectAll: ([Int]) -> Void
    let onFocusInSunburst: (Int) -> Void
    let selectedIndices: Set<Int>

    @State private var isHovered = false

    private var allInstanceIndices: [Int] {
        result.instances.map(\.id)
    }

    private var allSelected: Bool {
        !allInstanceIndices.isEmpty && allInstanceIndices.allSatisfy { selectedIndices.contains($0) }
    }

    private var someSelected: Bool {
        !allSelected && allInstanceIndices.contains { selectedIndices.contains($0) }
    }

    private var checkboxIcon: String {
        if allSelected { return "checkmark.circle.fill" }
        if someSelected { return "minus.circle.fill" }
        return "circle"
    }

    private var checkboxColor: Color {
        if allSelected { return Theme.accentBlue }
        if someSelected { return .orange }
        return Theme.textTertiary
    }

    var body: some View {
        VStack(spacing: 0) {
            // Category header
            HStack(spacing: 10) {
                // Select-all checkbox — always visible
                Button {
                    if allSelected || someSelected {
                        // Deselect all when fully or partially selected
                        for idx in allInstanceIndices where selectedIndices.contains(idx) {
                            onSelect(idx)
                        }
                    } else {
                        onSelectAll(allInstanceIndices)
                    }
                } label: {
                    Image(systemName: checkboxIcon)
                        .foregroundStyle(checkboxColor)
                        .font(.body)
                }
                .buttonStyle(.plain)

                // Expand/collapse
                Button { onToggleExpand() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: result.category.icon)
                            .foregroundStyle(Theme.accentBlue)
                            .frame(width: 20)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(result.category.name)
                                    .font(.callout.bold())
                                    .foregroundStyle(Theme.textPrimary)

                                if result.category.warningMessage != nil {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(.orange)
                                        .font(.caption2)
                                        .help(result.category.warningMessage!)
                                }

                                if result.instances.count > 1 {
                                    Text("(\(result.instances.count) items)")
                                        .font(.caption)
                                        .foregroundStyle(Theme.textTertiary)
                                }
                            }

                            // Description + confidence breakdown
                            HStack(spacing: 6) {
                                Text(result.category.description)
                                    .font(.caption2)
                                    .foregroundStyle(Theme.textTertiary)
                                    .lineLimit(1)

                                let highCount = result.instances.filter { $0.confidence == .high }.count
                                let reviewCount = result.instances.filter { $0.confidence == .low }.count
                                if highCount > 0 && highCount < result.instances.count {
                                    Text("·")
                                        .foregroundStyle(Theme.textTertiary)
                                    Text("\(highCount) recommended")
                                        .font(.caption2)
                                        .foregroundStyle(Theme.accentGreen)
                                }
                                if reviewCount > 0 {
                                    Text("\(reviewCount) needs review")
                                        .font(.caption2)
                                        .foregroundStyle(Theme.textTertiary)
                                }
                            }
                        }

                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)

                Text(ByteFormatter.format(result.totalSize))
                    .font(.callout.bold().monospacedDigit())
                    .foregroundStyle(sizeColor(result.totalSize))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.bgSurface))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isHovered ? Theme.bgSurface : Theme.bgElevated)
            )
            .onHover { h in
                withAnimation(.easeInOut(duration: 0.15)) { isHovered = h }
            }

            // Expanded instances
            if isExpanded {
                VStack(spacing: 1) {
                    ForEach(result.instances) { instance in
                        InstanceRow(
                            instance: instance,
                            isSelected: selectedIndices.contains(instance.id),
                            onRevealInFinder: { onRevealInFinder(instance.path) },
                            onSelect: { onSelect(instance.id) },
                            onFocusInSunburst: { onFocusInSunburst(instance.id) }
                        )
                    }
                }
                .padding(.leading, 20)
                .padding(.trailing, 4)
                .padding(.vertical, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func sizeColor(_ size: UInt64) -> Color {
        if size >= 10_737_418_240 { return Theme.dangerRed }
        if size >= 1_073_741_824  { return .orange }
        if size >= 104_857_600    { return Theme.textPrimary }
        return Theme.textSecondary
    }
}

// MARK: - Instance Row — click toggles selection

private struct InstanceRow: View {
    let instance: DetectedJunk
    let isSelected: Bool
    let onRevealInFinder: () -> Void
    let onSelect: () -> Void
    let onFocusInSunburst: () -> Void

    @State private var isHovered = false

    /// Short display path: trim home dir prefix for readability
    private var shortPath: String {
        let home = StardustApp.isDemo ? "/Users/alex" : NSHomeDirectory()
        if instance.path.hasPrefix(home) {
            return "~" + instance.path.dropFirst(home.count)
        }
        return instance.path
    }

    private var confidenceColor: Color {
        switch instance.confidence {
        case .high: Theme.accentGreen
        case .medium: .orange
        case .low: Theme.textTertiary
        }
    }

    private var itemIcon: String {
        if instance.isDirectory { return "folder.fill" }
        let ext = (instance.name as NSString).pathExtension.lowercased()
        switch ext {
        case "dmg": return "opticaldiscdrive.fill"
        case "pkg": return "shippingbox.fill"
        case "zip", "tar", "gz", "tgz", "rar", "7z": return "doc.zipper"
        case "app": return "app.fill"
        case "iso": return "opticaldisc.fill"
        case "mp4", "mov", "avi", "mkv": return "film.fill"
        case "core": return "xmark.octagon.fill"
        default: return "doc.fill"
        }
    }

    /// Formatted file count for directories
    private var fileCountLabel: String? {
        guard instance.isDirectory && instance.fileCount > 0 else { return nil }
        if instance.fileCount >= 10_000 { return "10,000+ files" }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        let count = formatter.string(from: NSNumber(value: instance.fileCount)) ?? "\(instance.fileCount)"
        return "\(count) file\(instance.fileCount == 1 ? "" : "s")"
    }

    var body: some View {
        HStack(spacing: 8) {
            // Checkbox
            Button { onSelect() } label: {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Theme.accentBlue : Theme.textTertiary)
                    .font(.callout)
                    .opacity(isSelected || isHovered ? 1 : 0.3)
            }
            .buttonStyle(.plain)

            // Content — clicking expands context
            Button { onSelect() } label: {
                HStack(spacing: 8) {
                    Image(systemName: itemIcon)
                        .foregroundStyle(instance.isDirectory ? Theme.accentBlue.opacity(0.7) : Theme.textTertiary)
                        .font(.caption)
                        .frame(width: 16)

                    VStack(alignment: .leading, spacing: 2) {
                        // Row 1: Name + badges
                        HStack(spacing: 6) {
                            Text(instance.name)
                                .font(.caption.bold())
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)

                            Text(instance.confidence.label)
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(confidenceColor)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(confidenceColor.opacity(0.12)))

                            if let staleness = instance.staleness {
                                Text(staleness)
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(instance.isStale ? .orange : Theme.textTertiary)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(
                                        Capsule().fill(instance.isStale ? Color.orange.opacity(0.15) : Theme.bgSurface)
                                    )
                            }
                        }

                        // Row 2: Path
                        Text(shortPath)
                            .font(.caption2)
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        // Row 3: Reason + metadata
                        HStack(spacing: 8) {
                            if let reason = instance.reason {
                                Text(reason)
                                    .font(.caption2)
                                    .foregroundStyle(confidenceColor.opacity(0.8))
                                    .lineLimit(1)
                            }

                            if let fileCount = fileCountLabel {
                                Text(fileCount)
                                    .font(.caption2)
                                    .foregroundStyle(Theme.textTertiary)
                            }

                            if let accessed = instance.lastAccessed {
                                Text("accessed \(accessed)")
                                    .font(.caption2)
                                    .foregroundStyle(Theme.textTertiary)
                            }
                        }
                    }

                    Spacer()

                    Text(ByteFormatter.format(instance.size))
                        .font(.callout.bold().monospacedDigit())
                        .foregroundStyle(sizeColor(instance.size))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Action buttons on hover
            if isHovered {
                HStack(spacing: 2) {
                    Button { onFocusInSunburst() } label: {
                        Image(systemName: "sun.max.fill")
                            .font(.caption2)
                            .foregroundStyle(Theme.textTertiary)
                            .frame(width: 22, height: 22)
                            .background(Theme.bgHighlight, in: RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                    .help("Show in Sunburst")

                    Button { onRevealInFinder() } label: {
                        Image(systemName: "folder")
                            .font(.caption2)
                            .foregroundStyle(Theme.textTertiary)
                            .frame(width: 22, height: 22)
                            .background(Theme.bgHighlight, in: RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                    .help("Reveal in Finder")
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isSelected ? Theme.accentBlue.opacity(0.1) : (isHovered ? Theme.bgSurface.opacity(0.5) : .clear))
        )
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) { isHovered = hovering }
        }
        .contextMenu {
            Button("Show in Sunburst") { onFocusInSunburst() }
            Button("Reveal in Finder") { onRevealInFinder() }
            Divider()
            Button(isSelected ? "Deselect" : "Select for Cleanup") { onSelect() }
        }
    }

    private func sizeColor(_ size: UInt64) -> Color {
        if size >= 10_737_418_240 { return Theme.dangerRed }
        if size >= 1_073_741_824  { return .orange }
        if size >= 104_857_600    { return Theme.textPrimary }
        return Theme.textSecondary
    }
}
