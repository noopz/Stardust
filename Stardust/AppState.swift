import Foundation
import SwiftUI
import os

/// Root application state. Manages scan lifecycle and provides data to the UI.
@Observable
@MainActor
final class AppState {
    var scanStatus: ScanStatus = .idle
    var tree: FileTree = FileTree()
    var metricsSnapshot: MetricsSnapshot = .empty
    var memoryBytes: Int64 = 0
    var showMetricsOverlay = false

    // Content tab selection (shared so Space Reclaimers can navigate to Folders)
    var selectedTab: ContentTab = .folders

    // Currently viewed node in the sunburst
    var focusedNodeIndex: Int = 0

    // Selection for batch cleanup
    var selectedIndices: Set<Int> = []
    var showTrashConfirmation = false

    // Track current scan root for path reconstruction
    var currentScanRoot: URL?

    // Incremented when nodes are removed from the tree (trash operations)
    // so views holding stale snapshots know to refresh
    var treeVersion: Int = 0

    // Track trash failures for user feedback
    var trashErrors: [(name: String, error: String)] = []

    // Cache completed scans so switching doesn't lose progress
    private var scanCache: [URL: CachedScan] = [:]

    private var scanTask: Task<Void, Never>?
    private var metricsTimer: Timer?

    let metrics = ScanMetrics()

    enum ScanStatus: Equatable {
        case idle
        case scanning(filesScanned: Int, currentPath: String, elapsed: String)
        case completed
    }

    struct CachedScan {
        let tree: FileTree
        let metricsSnapshot: MetricsSnapshot
    }

    func startScan(root: URL) {
        // Save current completed scan to cache
        if case .completed = scanStatus, let currentRoot = currentScanRoot {
            scanCache[currentRoot] = CachedScan(tree: tree, metricsSnapshot: metricsSnapshot)
        }

        // Check cache first
        if let cached = scanCache[root] {
            tree = cached.tree
            metricsSnapshot = cached.metricsSnapshot
            focusedNodeIndex = 0
            currentScanRoot = root
            scanStatus = .completed
            return
        }

        // Fresh scan
        scanTask?.cancel()
        tree = FileTree()
        focusedNodeIndex = 0
        currentScanRoot = root
        scanStatus = .scanning(filesScanned: 0, currentPath: root.path, elapsed: "0s")

        startMetricsPolling()

        let engine = ScanEngine(metrics: metrics)

        scanTask = Task {
            let stream = await engine.scan(root: root)
            for await update in stream {
                switch update {
                case .progress(let count, _, let path):
                    let elapsed = metricsSnapshot.elapsed.formatted
                    scanStatus = .scanning(filesScanned: count, currentPath: path, elapsed: elapsed)
                case .completed(var completedTree):
                    completedTree.buildAllLookups()
                    tree = completedTree
                    scanStatus = .completed
                    stopMetricsPolling()
                    metricsSnapshot = await metrics.snapshot()
                    memoryBytes = currentResidentMemoryBytes()
                    // Cache the result
                    scanCache[root] = CachedScan(tree: completedTree, metricsSnapshot: metricsSnapshot)
                }
            }
        }
    }

    func rescan(root: URL) {
        scanCache.removeValue(forKey: root)
        startScan(root: root)
    }

    func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
        scanStatus = .idle
        stopMetricsPolling()
    }

    func toggleMetricsOverlay() {
        showMetricsOverlay.toggle()
    }

    // MARK: - Selection

    func toggleSelection(_ index: Int) {
        if selectedIndices.contains(index) {
            selectedIndices.remove(index)
        } else {
            selectedIndices.insert(index)
        }
    }

    func clearSelection() {
        selectedIndices.removeAll()
    }

    var selectedSize: UInt64 {
        selectedIndices.reduce(0) { total, idx in
            guard idx < tree.nodeCount else { return total }
            return total + tree.nodes[idx].size
        }
    }

    // MARK: - Trash

    func trashSelected() {
        var trashedIndices: [Int] = []
        var errors: [(name: String, error: String)] = []
        for index in selectedIndices {
            guard let path = fullPath(for: index) else { continue }
            let url = URL(fileURLWithPath: path)
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                trashedIndices.append(index)
            } catch {
                let name = tree.nodes[index].name
                errors.append((name: name, error: error.localizedDescription))
                Log.cleanup.error("Failed to trash \(path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        selectedIndices.removeAll()
        trashErrors = errors
        // Remove trashed nodes deepest-first so ancestor size subtraction is correct
        // when both a parent and child were selected
        trashedIndices.sort { tree.nodes[$0].depth > tree.nodes[$1].depth }
        for index in trashedIndices {
            tree.removeNode(at: index)
        }
        if !trashedIndices.isEmpty {
            treeVersion += 1
        }
    }

    func trashItem(at index: Int) {
        guard let path = fullPath(for: index) else { return }
        let url = URL(fileURLWithPath: path)
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            selectedIndices.remove(index)
            tree.removeNode(at: index)
            treeVersion += 1
        } catch {
            Log.cleanup.error("Failed to trash \(path, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Navigate to a parent node, or back to tree root.
    func drillUp() {
        guard focusedNodeIndex < tree.nodeCount else { return }
        let node = tree.nodes[focusedNodeIndex]
        if node.parentIndex >= 0 {
            focusedNodeIndex = node.parentIndex
        }
    }

    /// Navigate into a child directory.
    func drillDown(to index: Int) {
        guard index < tree.nodeCount, tree.nodes[index].isDirectory else { return }
        focusedNodeIndex = index
    }

    /// Build breadcrumb path from root to focused node.
    var breadcrumbs: [(index: Int, name: String)] {
        guard tree.nodeCount > 0, focusedNodeIndex < tree.nodeCount else { return [] }
        var crumbs: [(Int, String)] = []
        var current = focusedNodeIndex
        while current >= 0 {
            crumbs.append((current, tree.nodes[current].name))
            current = tree.nodes[current].parentIndex
        }
        crumbs.reverse()
        return crumbs
    }

    /// Get the full filesystem path for a node.
    func fullPath(for nodeIndex: Int) -> String? {
        guard let root = currentScanRoot else { return nil }
        let treePath = tree.path(to: nodeIndex)
        // treePath starts with the root node name
        let rootName = tree.nodes[tree.rootIndex].name
        if treePath.hasPrefix(rootName) {
            let suffix = String(treePath.dropFirst(rootName.count))
            return root.path + suffix
        }
        return root.path
    }

    /// Find a node index for an absolute filesystem path within the current scan.
    func findNodeIndex(forAbsolutePath absolutePath: String) -> Int? {
        guard let root = currentScanRoot else { return nil }
        let rootPath = root.path
        guard absolutePath.hasPrefix(rootPath) else { return nil }
        let relative = String(absolutePath.dropFirst(rootPath.count))
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !relative.isEmpty else { return tree.rootIndex }
        let components = relative.split(separator: "/").map(String.init)
        return tree.findNode(relativeComponents: components)
    }

    /// Navigate to a specific absolute path: drill down in sunburst and switch to Folders tab.
    func navigateToFolder(absolutePath: String) {
        guard let index = findNodeIndex(forAbsolutePath: absolutePath) else { return }
        withAnimation(.spring(duration: 0.3)) {
            focusedNodeIndex = index
            selectedTab = .folders
        }
    }

    private func startMetricsPolling() {
        metricsTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.metricsSnapshot = await self.metrics.snapshot()
                self.memoryBytes = currentResidentMemoryBytes()
                // Keep scanning status updated with latest elapsed + throughput
                if case .scanning(let count, let path, _) = self.scanStatus {
                    self.scanStatus = .scanning(
                        filesScanned: count,
                        currentPath: path,
                        elapsed: self.metricsSnapshot.elapsed.formatted
                    )
                }
            }
        }
    }

    private func stopMetricsPolling() {
        metricsTimer?.invalidate()
        metricsTimer = nil
    }
}
