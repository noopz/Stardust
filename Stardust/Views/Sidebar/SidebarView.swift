import SwiftUI

struct SidebarView: View {
    @Environment(AppState.self) private var appState
    @State private var volumes: [VolumeInfo] = []
    @State private var selectedVolume: URL?
    @State private var refreshTimer: Timer?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                Image(systemName: "sparkles")
                    .foregroundStyle(Theme.accentBlue)
                Text("Stardust")
                    .font(.headline.bold())
                    .foregroundStyle(Theme.textPrimary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()
                .overlay(Theme.borderSubtle)

            // Volumes
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    sectionHeader("Storages")

                    ForEach(volumes) { volume in
                        VolumeRow(
                            volume: volume,
                            isSelected: selectedVolume == volume.id,
                            isScanning: isScanningVolume(volume)
                        ) {
                            selectedVolume = volume.id
                            appState.startScan(root: volume.id)
                        }
                    }

                    Divider()
                        .overlay(Theme.borderSubtle)
                        .padding(.vertical, 8)

                    sectionHeader("Quick Access")

                    if StardustApp.isDemo {
                        let fakeHome = URL(fileURLWithPath: "/Users/alex")
                        quickAccessItem(icon: "house.fill", name: "Home", url: fakeHome)
                        quickAccessItem(icon: "arrow.down.circle.fill", name: "Downloads", url: fakeHome.appendingPathComponent("Downloads"))
                        quickAccessItem(icon: "doc.fill", name: "Documents", url: fakeHome.appendingPathComponent("Documents"))
                        quickAccessItem(icon: "desktopcomputer", name: "Desktop", url: fakeHome.appendingPathComponent("Desktop"))
                        quickAccessItem(icon: "folder.fill", name: "Developer", url: fakeHome.appendingPathComponent("Library/Developer"))
                    } else {
                        quickAccessItem(icon: "house.fill", name: "Home", url: URL(fileURLWithPath: NSHomeDirectory()))
                        quickAccessItem(icon: "arrow.down.circle.fill", name: "Downloads", url: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!)
                        quickAccessItem(icon: "doc.fill", name: "Documents", url: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!)
                        quickAccessItem(icon: "desktopcomputer", name: "Desktop", url: FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first!)
                        quickAccessItem(icon: "folder.fill", name: "Developer", url: URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Developer"))
                    }

                    // Scan status removed — shown in sunburst pane
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }

            Spacer()

            // Bottom: Choose folder button
            Button {
                chooseFolder()
            } label: {
                HStack {
                    Image(systemName: "folder.badge.plus")
                    Text("Choose Folder...")
                }
                .font(.callout)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            .background(Theme.bgBase)
            .overlay(alignment: .top) {
                Theme.borderSubtle.frame(height: 1)
            }
        }
        .frame(width: Theme.sidebarWidth)
        .background(Theme.bgBase)
        .onAppear {
            if StardustApp.isDemo {
                volumes = DemoData.volumes()
            } else {
                volumes = VolumeService.mountedVolumes()
                // Refresh volume free space every 5 seconds
                refreshTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
                    Task { @MainActor in
                        volumes = VolumeService.mountedVolumes()
                    }
                }
            }
        }
        .onDisappear {
            refreshTimer?.invalidate()
            refreshTimer = nil
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption2.bold())
            .foregroundStyle(Theme.textTertiary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
    }

    private func quickAccessItem(icon: String, name: String, url: URL) -> some View {
        QuickAccessRow(icon: icon, name: name) {
            appState.startScan(root: url)
        }
    }

    private func isScanningVolume(_ volume: VolumeInfo) -> Bool {
        if case .scanning = appState.scanStatus { return selectedVolume == volume.id }
        return false
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose a folder to scan"
        if panel.runModal() == .OK, let url = panel.url {
            appState.startScan(root: url)
        }
    }
}

// MARK: - Quick Access Row with hover

private struct QuickAccessRow: View {
    let icon: String
    let name: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .frame(width: 16)
                    .foregroundStyle(Theme.accentBlue)
                Text(name)
                    .font(.callout)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isHovered ? Theme.bgHighlight : .clear)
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
}
