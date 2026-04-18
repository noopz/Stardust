import SwiftUI
import AppKit

struct QuickCleanView: View {
    @Environment(AppState.self) private var appState
    @State private var detectionResults: [JunkDetector.Result] = []
    @State private var expandedCategories: Set<String> = []
    @State private var isDetecting = false
    @State private var lastDetectedNodeCount = 0

    private var totalReclaimable: UInt64 {
        detectionResults.reduce(0) { $0 + $1.totalSize }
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
                        Text("\(detectionResults.count) categories · \(ByteFormatter.format(totalReclaimable)) reclaimable")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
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
                                            // Orient sunburst to largest instance on expand
                                            if let idx = result.primaryIndex {
                                                appState.focusedNodeIndex = idx
                                            }
                                        }
                                    }
                                },
                                onFocusSunburst: { nodeIndex in
                                    appState.focusedNodeIndex = nodeIndex
                                },
                                onNavigateToFolder: { path in
                                    appState.navigateToFolder(absolutePath: path)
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
        .onAppear {
            runDetection()
        }
    }

    private func runDetection() {
        guard appState.tree.nodeCount > 0, case .completed = appState.scanStatus,
              let root = appState.currentScanRoot else {
            detectionResults = []
            lastDetectedNodeCount = 0
            return
        }
        guard appState.tree.nodeCount != lastDetectedNodeCount else { return }

        isDetecting = true
        let tree = appState.tree
        let scanRoot = root
        Task.detached {
            let detector = JunkDetector(tree: tree, scanRoot: scanRoot)
            let results = detector.detect()
            await MainActor.run {
                detectionResults = results
                lastDetectedNodeCount = tree.nodeCount
                isDetecting = false
            }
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
    let onFocusSunburst: (Int) -> Void
    let onNavigateToFolder: (String) -> Void
    let onSelect: (Int) -> Void
    let onSelectAll: ([Int]) -> Void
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
                    if allSelected {
                        for idx in allInstanceIndices { onSelect(idx) }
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

                        VStack(alignment: .leading, spacing: 1) {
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
                                    Text("(\(result.instances.count))")
                                        .font(.caption)
                                        .foregroundStyle(Theme.textTertiary)
                                }
                            }

                            Text(result.category.description)
                                .font(.caption2)
                                .foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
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
                            onFocusSunburst: { onFocusSunburst(instance.id) },
                            onNavigateToFolder: { onNavigateToFolder(instance.path) },
                            onSelect: { onSelect(instance.id) }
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

// MARK: - Instance Row — click focuses sunburst, hover highlights

private struct InstanceRow: View {
    let instance: DetectedJunk
    let isSelected: Bool
    let onFocusSunburst: () -> Void
    let onNavigateToFolder: () -> Void
    let onSelect: () -> Void

    @State private var isHovered = false

    /// Short display path: trim home dir prefix for readability
    private var shortPath: String {
        let home = NSHomeDirectory()
        if instance.path.hasPrefix(home) {
            return "~" + instance.path.dropFirst(home.count)
        }
        return instance.path
    }

    var body: some View {
        HStack(spacing: 8) {
            // Checkbox
            Button { onSelect() } label: {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Theme.accentBlue : Theme.textTertiary)
                    .font(.callout)
            }
            .buttonStyle(.plain)
            .opacity(isSelected || isHovered ? 1 : 0.3)

            // Click to focus in sunburst
            Button { onFocusSunburst() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(Theme.accentBlue.opacity(0.7))
                        .font(.caption)
                        .frame(width: 14)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(instance.name)
                            .font(.caption.bold())
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)

                        Text(shortPath)
                            .font(.caption2)
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    if let staleness = instance.staleness {
                        Text(staleness)
                            .font(.caption2.bold())
                            .foregroundStyle(instance.isStale ? .orange : Theme.textTertiary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(
                                Capsule().fill(instance.isStale ? Color.orange.opacity(0.15) : Theme.bgSurface)
                            )
                    }

                    Spacer()

                    Text(ByteFormatter.format(instance.size))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(isSelected ? Theme.accentBlue.opacity(0.1) : (isHovered ? Theme.bgSurface.opacity(0.5) : .clear))
        )
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) { isHovered = hovering }
        }
        .contextMenu {
            Button("Reveal in Finder") {
                NSWorkspace.shared.selectFile(instance.path, inFileViewerRootedAtPath: "")
            }
            Button("Show in Folder Tree") { onNavigateToFolder() }
            Divider()
            Button(isSelected ? "Deselect" : "Select for Cleanup") { onSelect() }
        }
    }
}
