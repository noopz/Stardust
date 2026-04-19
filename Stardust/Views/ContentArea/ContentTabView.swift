import SwiftUI
import AppKit
import UniformTypeIdentifiers
import os

enum ContentTab: CaseIterable {
    case folders, biggest, quickClean

    var label: String {
        switch self {
        case .folders: "Folders"
        case .biggest: "Biggest"
        case .quickClean: "Reclaimers"
        }
    }

    var icon: String {
        switch self {
        case .folders: "folder"
        case .biggest: "arrow.up.doc"
        case .quickClean: "sparkles"
        }
    }
}

struct ContentTabView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(spacing: 0) {
            // Header bar — matches breadcrumb bar height in sunburst panel
            HStack(spacing: 8) {
                Picker("", selection: Bindable(appState).selectedTab) {
                    ForEach(ContentTab.allCases, id: \.self) { tab in
                        Label(tab.label, systemImage: tab.icon)
                            .tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if let root = appState.tree.root {
                    Text(ByteFormatter.format(root.size))
                        .font(.system(.callout, design: .rounded, weight: .bold).monospacedDigit())
                        .foregroundStyle(Theme.accentBlue)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(Theme.bgBase)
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
        .background(Theme.bgElevated)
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
                            onTrash: { appState.trashItem(at: childIdx) },
                            isSelected: appState.selectedIndices.contains(childIdx),
                            onToggleSelect: { appState.toggleSelection(childIdx) },
                            badge: PathClassifier.classify(appState.fullPath(for: childIdx) ?? "")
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
                            onTrash: { appState.trashItem(at: item.index) },
                            isSelected: appState.selectedIndices.contains(item.index),
                            onToggleSelect: { appState.toggleSelection(item.index) },
                            badge: PathClassifier.classify(path)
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
    var isSelected: Bool = false
    var onToggleSelect: (() -> Void)? = nil
    var badge: PathBadge = .none

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            // Selection checkbox (visible on hover or when selected)
            if onToggleSelect != nil {
                Button {
                    onToggleSelect?()
                } label: {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? Theme.accentBlue : Theme.textTertiary)
                        .font(.body)
                }
                .buttonStyle(.plain)
                .opacity(isSelected || isHovered ? 1 : 0)
            }

            // Tappable main content (drill-down)
            Button {
                onTap?()
            } label: {
                HStack(spacing: 10) {
                    fileIcon
                        .frame(width: 20, height: 20)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(node.name)
                                .font(.callout)
                                .foregroundStyle(badge == .system ? Theme.textTertiary : Theme.textPrimary)
                                .lineLimit(1)

                            if badge != .none {
                                Text(badge.label)
                                    .font(.caption2.bold())
                                    .foregroundStyle(badge == .system ? Theme.textTertiary : Theme.accentGreen)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(
                                        Capsule().fill(
                                            badge == .system
                                                ? Theme.bgHighlight
                                                : Theme.accentGreen.opacity(0.15)
                                        )
                                    )
                            }
                        }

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
                .fill(isSelected ? Theme.accentBlue.opacity(0.12) : (isHovered ? Theme.bgSurface : Theme.bgElevated))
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
            Image(nsImage: IconCache.shared.icon(forFilename: node.name))
                .resizable()
                .aspectRatio(contentMode: .fit)
        }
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
