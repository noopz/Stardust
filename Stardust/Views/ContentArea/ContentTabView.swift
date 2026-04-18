import SwiftUI
import AppKit
import UniformTypeIdentifiers
import os

enum ContentTab: String, CaseIterable {
    case folders = "Folders Outline"
    case biggest = "Biggest Files"
    case quickClean = "Space Reclaimers"
}

struct ContentTabView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(spacing: 0) {
            // Tab bar
            HStack(spacing: 0) {
                ForEach(ContentTab.allCases, id: \.self) { tab in
                    tabButton(tab)
                }
                Spacer()

                if let root = appState.tree.root {
                    Text(ByteFormatter.format(root.size))
                        .font(.callout.bold())
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.trailing, 12)
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
            .background(Theme.bgElevated)
            .overlay(alignment: .bottom) {
                Theme.borderSubtle.frame(height: 1)
            }

            // Content
            switch appState.selectedTab {
            case .folders:
                folderOutlineView
            case .biggest:
                biggestFilesView
            case .quickClean:
                QuickCleanView()
            }
        }
    }

    private func tabButton(_ tab: ContentTab) -> some View {
        Button {
            appState.selectedTab = tab
        } label: {
            Text(tab.rawValue)
                .font(.callout.bold())
                .foregroundStyle(appState.selectedTab == tab ? Theme.textPrimary : Theme.textTertiary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(appState.selectedTab == tab ? Theme.bgHighlight : .clear)
                )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var folderOutlineView: some View {
        if appState.tree.nodeCount == 0 {
            emptyState
        } else {
            ScrollView {
                LazyVStack(spacing: 1) {
                    let children = appState.tree.sortedChildren(of: appState.focusedNodeIndex)
                    ForEach(children, id: \.self) { childIdx in
                        let node = appState.tree.nodes[childIdx]
                        FileRowView(
                            node: node,
                            index: childIdx,
                            subtitle: node.isDirectory
                                ? "\(appState.tree.children(of: childIdx).count) items"
                                : nil,
                            onTap: {
                                if node.isDirectory {
                                    withAnimation(.spring(duration: 0.3)) {
                                        appState.drillDown(to: childIdx)
                                    }
                                }
                            },
                            onRevealInFinder: { revealInFinder(childIdx) },
                            onCopyPath: { copyPath(childIdx) },
                            onTrash: { trashItem(childIdx) }
                        )
                    }
                }
                .padding(8)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bgElevated)
        }
    }

    @ViewBuilder
    private var biggestFilesView: some View {
        if appState.tree.nodeCount == 0 {
            emptyState
        } else {
            ScrollView {
                LazyVStack(spacing: 1) {
                    let biggest = appState.tree.biggestFiles(limit: 200)
                    ForEach(biggest, id: \.index) { item in
                        let node = appState.tree.nodes[item.index]
                        let path = appState.fullPath(for: item.index) ?? appState.tree.path(to: item.index)
                        FileRowView(
                            node: node,
                            index: item.index,
                            subtitle: path,
                            onTap: nil,
                            onRevealInFinder: { revealInFinder(item.index) },
                            onCopyPath: { copyPath(item.index) },
                            onTrash: { trashItem(item.index) }
                        )
                    }
                }
                .padding(8)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bgElevated)
        }
    }

    private func revealInFinder(_ index: Int) {
        guard let path = appState.fullPath(for: index) else { return }
        NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: "")
    }

    private func copyPath(_ index: Int) {
        guard let path = appState.fullPath(for: index) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
    }

    private func trashItem(_ index: Int) {
        guard let path = appState.fullPath(for: index) else { return }
        let url = URL(fileURLWithPath: path)
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            // Rescan to reflect changes
            if let root = appState.currentScanRoot {
                appState.rescan(root: root)
            }
        } catch {
            Log.cleanup.error("Failed to trash: \(error.localizedDescription, privacy: .public)")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "externaldrive")
                .font(.system(size: 40))
                .foregroundStyle(Theme.textTertiary)
            Text("Select a storage or folder to scan")
                .font(.callout)
                .foregroundStyle(Theme.textTertiary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bgElevated)
    }
}

// MARK: - File Row

struct FileRowView: View {
    let node: FileNode
    let index: Int
    let subtitle: String?
    let onTap: (() -> Void)?
    let onRevealInFinder: () -> Void
    let onCopyPath: () -> Void
    var onTrash: (() -> Void)? = nil

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            // Tappable main content (drill-down)
            Button {
                onTap?()
            } label: {
                HStack(spacing: 10) {
                    fileIcon
                        .frame(width: 20, height: 20)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(node.name)
                            .font(.callout)
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)

                        if let subtitle {
                            Text(subtitle)
                                .font(.caption2)
                                .foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }

                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Action buttons (visible on hover)
            if isHovered {
                HStack(spacing: 4) {
                    actionButton(icon: "folder", tooltip: "Reveal in Finder") {
                        onRevealInFinder()
                    }
                    actionButton(icon: "doc.on.doc", tooltip: "Copy Path") {
                        onCopyPath()
                    }
                    if let onTrash {
                        actionButton(icon: "trash", tooltip: "Move to Trash", tint: Theme.dangerRed) {
                            onTrash()
                        }
                    }
                }
                .transition(.opacity)
            }

            sizePill(node.size)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isHovered ? Theme.bgSurface : Theme.bgElevated)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
        .contextMenu {
            Button("Reveal in Finder") { onRevealInFinder() }
            Button("Copy Path") { onCopyPath() }
            if onTrash != nil {
                Divider()
                Button("Move to Trash", role: .destructive) { onTrash?() }
            }
        }
    }

    private func actionButton(icon: String, tooltip: String, tint: Color = Theme.textTertiary, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(Theme.bgHighlight, in: RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .help(tooltip)
    }

    @ViewBuilder
    private var fileIcon: some View {
        if node.isDirectory {
            Image(systemName: "folder.fill")
                .foregroundStyle(Theme.accentBlue)
        } else {
            let icon = Self.systemIcon(for: node.name)
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
        }
    }

    private static func systemIcon(for filename: String) -> NSImage {
        let ext = (filename as NSString).pathExtension
        if !ext.isEmpty, let utType = UTType(filenameExtension: ext) {
            return NSWorkspace.shared.icon(for: utType)
        }
        return NSWorkspace.shared.icon(for: .item)
    }

    private func sizePill(_ size: UInt64) -> some View {
        Text(ByteFormatter.format(size))
            .font(.caption.bold())
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(Theme.bgSurface)
            )
    }
}
