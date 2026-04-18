import SwiftUI

struct MainWindow: View {
    @Environment(AppState.self) private var appState
    @State private var isSpinning = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                // Sidebar
                SidebarView()
                    .overlay(alignment: .trailing) {
                        Theme.borderSubtle.frame(width: 1)
                    }

                // Content area: file list + sunburst
                HSplitView {
                    ContentTabView()
                        .frame(minWidth: 280, idealWidth: 340, maxWidth: 420)

                    sunburstPanel
                        .frame(minWidth: 350)
                        .layoutPriority(1)
                }
            }

            // Cleanup bar at bottom when items are selected
            CleanupBar()
        }
        .background(Theme.bgDeepest)
        .sheet(isPresented: Bindable(appState).showTrashConfirmation) {
            CleanupSheet()
        }
        .overlay {
            // Metrics overlay
            if appState.showMetricsOverlay {
                VStack {
                    HStack {
                        Spacer()
                        MetricsOverlayView(
                            snapshot: appState.metricsSnapshot,
                            memoryBytes: appState.memoryBytes
                        )
                        .padding(12)
                    }
                    Spacer()
                }
            }
        }
    }

    @ViewBuilder
    private var sunburstPanel: some View {
        VStack(spacing: 0) {
            // Breadcrumb header — matches ContentTabView header height
            HStack(spacing: 0) {
                if appState.tree.nodeCount > 0, case .completed = appState.scanStatus {
                    BreadcrumbBar(
                        breadcrumbs: appState.breadcrumbs,
                        onNavigate: { index in
                            withAnimation(.spring(duration: 0.3)) {
                                appState.focusedNodeIndex = index
                            }
                        }
                    )
                } else {
                    Spacer()
                }
            }
            .frame(height: 36)
            .background(Theme.bgBase)
            .overlay(alignment: .bottom) {
                Theme.borderSubtle.frame(height: 1)
            }

            ZStack {
                Theme.bgDeepest

                if appState.tree.nodeCount > 0, case .completed = appState.scanStatus {
                    SunburstView(
                        tree: appState.tree,
                        focusedIndex: appState.focusedNodeIndex,
                        onDrillDown: { nodeIndex in
                            withAnimation(.spring(duration: 0.3)) {
                                appState.drillDown(to: nodeIndex)
                            }
                        },
                        onDrillUp: {
                            withAnimation(.spring(duration: 0.3)) {
                                appState.drillUp()
                            }
                        }
                    )
                    .padding(20)
                } else if case .scanning(let count, let path, let elapsed) = appState.scanStatus {
                    scanningView(count: count, path: path, elapsed: elapsed)
                } else {
                    emptyStateView
                }
            }
        }
    }

    private func scanningView(count: Int, path: String, elapsed: String) -> some View {
        VStack(spacing: 16) {
            // Smooth spinning ring (decoupled from file count)
            ZStack {
                Circle()
                    .stroke(Theme.bgHighlight, lineWidth: 20)
                    .frame(width: 200, height: 200)
                Circle()
                    .trim(from: 0, to: 0.25)
                    .stroke(
                        Theme.accentBlue,
                        style: StrokeStyle(lineWidth: 20, lineCap: .round)
                    )
                    .frame(width: 200, height: 200)
                    .rotationEffect(.degrees(isSpinning ? 360 : 0))
                    .animation(.linear(duration: 1.2).repeatForever(autoreverses: false), value: isSpinning)

                VStack(spacing: 4) {
                    Text(elapsed)
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .monospacedDigit()
                    Text("elapsed")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .onAppear { isSpinning = true }
            .onDisappear { isSpinning = false }

            Text("Scanning...")
                .font(.title3.bold())
                .foregroundStyle(Theme.textPrimary)

            HStack(spacing: 16) {
                Label("\(count.formatted()) files", systemImage: "doc")
                Label(ByteFormatter.format(appState.metricsSnapshot.bytesAccountedFor), systemImage: "internaldrive")
                Label("\(Int(appState.metricsSnapshot.filesPerSecond).formatted()) files/sec", systemImage: "speedometer")
            }
            .font(.callout)
            .foregroundStyle(Theme.textSecondary)

            Text(path)
                .font(.caption)
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 400)
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 60))
                .foregroundStyle(Theme.textTertiary.opacity(0.5))
            Text("Stardust")
                .font(.largeTitle.bold())
                .foregroundStyle(Theme.textTertiary)
            Text("Select a volume or folder to begin")
                .font(.callout)
                .foregroundStyle(Theme.textTertiary)
        }
    }
}
