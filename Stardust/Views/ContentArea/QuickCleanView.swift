import SwiftUI

struct QuickCleanView: View {
    @Environment(AppState.self) private var appState

    /// Groups all matched paths per category and sums their sizes.
    private var matchedCategories: [(category: JunkCategory, nodeIndex: Int, totalSize: UInt64)] {
        guard appState.tree.nodeCount > 0, case .completed = appState.scanStatus else { return [] }
        var results: [(JunkCategory, Int, UInt64)] = []
        for category in JunkCategories.all() {
            var bestIndex: Int?
            var totalSize: UInt64 = 0
            for path in category.paths {
                if let index = appState.findNodeIndex(forAbsolutePath: path) {
                    let size = appState.tree.nodes[index].size
                    totalSize += size
                    if bestIndex == nil || size > appState.tree.nodes[bestIndex!].size {
                        bestIndex = index
                    }
                }
            }
            if let index = bestIndex, totalSize > 0 {
                results.append((category, index, totalSize))
            }
        }
        results.sort { $0.2 > $1.2 }
        return results
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Space Reclaimers")
                        .font(.headline.bold())
                        .foregroundStyle(Theme.textPrimary)
                    Text("Known locations that accumulate large caches — click to explore")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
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
            } else if matchedCategories.isEmpty {
                cleanState
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(matchedCategories, id: \.category.id) { item in
                            categoryRow(item.category, nodeIndex: item.nodeIndex, size: item.totalSize)
                        }
                    }
                    .padding(8)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .background(Theme.bgElevated)
    }

    private func categoryRow(_ category: JunkCategory, nodeIndex: Int, size: UInt64) -> some View {
        CategoryRowView(category: category, size: size) {
            withAnimation(.spring(duration: 0.3)) {
                appState.focusedNodeIndex = nodeIndex
                appState.selectedTab = .folders
            }
        }
    }

    private var noScanState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "externaldrive")
                .font(.system(size: 40))
                .foregroundStyle(Theme.textTertiary)
            Text("Scan a volume to see space reclaimers")
                .font(.callout)
                .foregroundStyle(Theme.textTertiary)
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
            Text("Space reclaimers will appear when the scan completes")
                .font(.caption)
                .foregroundStyle(Theme.textTertiary)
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
            Text("No common junk found in this scan")
                .font(.callout)
                .foregroundStyle(Theme.textSecondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Category Row with hover

private struct CategoryRowView: View {
    let category: JunkCategory
    let size: UInt64
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: category.icon)
                    .foregroundStyle(Theme.accentBlue)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(category.name)
                            .font(.callout.bold())
                            .foregroundStyle(Theme.textPrimary)

                        if let warning = category.warningMessage {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .font(.caption)
                                .help(warning)
                        }
                    }
                    Text(category.description)
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)

                Text(ByteFormatter.format(size))
                    .font(.callout.bold().monospacedDigit())
                    .foregroundStyle(sizeColor(size))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(Theme.bgSurface)
                    )
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isHovered ? Theme.bgSurface : Theme.bgElevated)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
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
