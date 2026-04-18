import Foundation
import os

/// Update emitted by the scan engine as scanning progresses.
enum ScanUpdate: Sendable {
    case progress(filesScanned: Int, totalSize: UInt64, currentPath: String)
    case completed(FileTree)
}

/// High-performance directory scanner using fts(3) with parallel subtree walking.
///
/// Architecture:
///   1. fts_open/fts_read for the walk — no URL objects, no resourceValues overhead
///   2. Top-level subdirectories scanned in parallel via GCD
///   3. Entries collected into flat arrays, then assembled into FileTree with BFS ordering
///   4. APFS firm-link dedup via (device, inode) tracking
///   5. FTS_XDEV prevents crossing filesystem boundaries
final class ScanEngine: Sendable {
    let metrics: ScanMetrics
    private let progressThrottle = Throttle(interval: .milliseconds(100))

    init(metrics: ScanMetrics = ScanMetrics()) {
        self.metrics = metrics
    }

    func scan(root: URL) -> AsyncStream<ScanUpdate> {
        AsyncStream { continuation in
            Task.detached { [self] in
                await metrics.reset()
                await metrics.beginScan()
                await metrics.beginPhase(.scan)

                let tree = await buildTree(root: root, continuation: continuation)

                await metrics.endPhase(.scan)

                let snap = await metrics.snapshot()
                Log.scanning.info(
                    "Scan completed: \(snap.filesScanned, privacy: .public) files, \(snap.directoriesScanned, privacy: .public) dirs in \(snap.elapsed.formatted, privacy: .public)"
                )
                Log.perf.info("Throughput: \(Int(snap.filesPerSecond), privacy: .public) files/sec")

                continuation.yield(.completed(tree))
                continuation.finish()
            }
        }
    }

    // MARK: - Types

    private nonisolated(unsafe) struct DeviceInode: Hashable, Sendable {
        let device: dev_t
        let inode: ino_t
    }

    /// Raw entry collected during fts walk, before tree construction.
    private struct CollectedEntry {
        let name: String
        let size: UInt64
        let isDirectory: Bool
        let depth: Int
        let parentEntryIndex: Int   // index of parent in the entries array; -1 for root
    }

    /// Timing accumulators — lock-free, reported at end.
    private class ScanTimings: @unchecked Sendable {
        var ftsWalk: Duration = .zero
        var treeBuilding: Duration = .zero
        var sizePropagation: Duration = .zero
        var parallelMerge: Duration = .zero
        var actorHops: Duration = .zero

        func asDictionary() -> [ScanMetrics.SubPhase: Duration] {
            [
                .dirListing: ftsWalk,
                .treeOps: treeBuilding,
                .sizePropagation: sizePropagation,
                .actorHops: actorHops,
            ]
        }
    }

    // MARK: - Build pipeline

    private func buildTree(root: URL, continuation: AsyncStream<ScanUpdate>.Continuation) async -> FileTree {
        let timings = ScanTimings()
        let rootPath = root.path

        // Phase 1: Collect entries with parallel fts walks
        let entries = await collectEntriesParallel(
            rootPath: rootPath,
            timings: timings,
            continuation: continuation
        )

        // Phase 2: Build FileTree from flat entries (BFS for contiguous children)
        let treeStart = ContinuousClock.now
        var tree = buildTreeFromEntries(entries)
        timings.treeBuilding = ContinuousClock.now - treeStart

        // Phase 3: Bottom-up size propagation
        let propStart = ContinuousClock.now
        propagateSizes(tree: &tree)
        timings.sizePropagation = ContinuousClock.now - propStart

        await metrics.recordSubPhaseTimings(timings.asDictionary())
        return tree
    }

    // MARK: - Parallel entry collection

    private func collectEntriesParallel(
        rootPath: String,
        timings: ScanTimings,
        continuation: AsyncStream<ScanUpdate>.Continuation
    ) async -> [CollectedEntry] {
        // Step 1: Shallow scan of root to get top-level children
        let ftsStart = ContinuousClock.now
        var rootVisited = Set<DeviceInode>()
        let (rootEntries, topDirs) = shallowScan(path: rootPath, visitedDirs: &rootVisited)
        timings.ftsWalk += ContinuousClock.now - ftsStart

        guard !rootEntries.isEmpty else { return rootEntries }

        // Report initial progress
        let hopStart = ContinuousClock.now
        await metrics.recordDirectories(count: 1)
        await metrics.recordFiles(count: rootEntries.count - 1 - topDirs.count, bytes: rootEntries.filter { !$0.isDirectory }.reduce(0) { $0 + $1.size })
        timings.actorHops += ContinuousClock.now - hopStart

        if topDirs.isEmpty {
            return rootEntries
        }

        // Step 2: Parallel fts walks of each top-level subdirectory
        // Use withCheckedContinuation + GCD to avoid blocking the cooperative pool
        let subtreeResults: [(topDirMainIndex: Int, entries: [CollectedEntry])]
        subtreeResults = await withTaskGroup(of: (Int, [CollectedEntry], Int, UInt64, Int).self) { group in
            for (mainIndex, path) in topDirs {
                group.addTask { [rootVisited] in
                    // Run blocking fts on a GCD thread
                    await withCheckedContinuation { cont in
                        DispatchQueue.global(qos: .userInitiated).async {
                            var localVisited = rootVisited
                            let entries = self.ftsWalkFull(path: path, visitedDirs: &localVisited)
                            let fileCount = entries.filter { !$0.isDirectory }.count
                            let dirCount = entries.filter { $0.isDirectory }.count
                            let totalBytes = entries.filter { !$0.isDirectory }.reduce(0 as UInt64) { $0 + $1.size }
                            cont.resume(returning: (mainIndex, entries, fileCount + dirCount, totalBytes, dirCount))
                        }
                    }
                }
            }

            var results: [(Int, [CollectedEntry])] = []
            for await (mainIdx, entries, totalCount, totalBytes, dirCount) in group {
                results.append((mainIdx, entries))

                // Report progress for completed subtree
                let hopS = ContinuousClock.now
                await self.metrics.recordFiles(count: totalCount - dirCount, bytes: totalBytes)
                await self.metrics.recordDirectories(count: dirCount)
                timings.actorHops += ContinuousClock.now - hopS

                if await self.progressThrottle.shouldFire() {
                    let snap = await self.metrics.snapshot()
                    continuation.yield(.progress(
                        filesScanned: snap.filesScanned,
                        totalSize: snap.bytesAccountedFor,
                        currentPath: "Scanning..."
                    ))
                }
            }
            return results
        }

        let ftsEnd = ContinuousClock.now

        // Step 3: Merge subtree results into main entries array
        let mergeStart = ContinuousClock.now
        var merged = rootEntries
        merged.reserveCapacity(rootEntries.count + subtreeResults.reduce(0) { $0 + $1.entries.count })

        for (topDirMainIndex, subtreeEntries) in subtreeResults {
            guard !subtreeEntries.isEmpty else { continue }
            let mergeOffset = merged.count

            // Skip subtree's root (index 0) — it's already in merged as topDirMainIndex
            for i in 1..<subtreeEntries.count {
                let entry = subtreeEntries[i]
                let newParent: Int
                if entry.parentEntryIndex == 0 {
                    // Direct child of subtree root → parent is the top-level dir in merged
                    newParent = topDirMainIndex
                } else {
                    // Deeper entry → remap: subtree index j maps to merged index (mergeOffset + j - 1)
                    newParent = mergeOffset + entry.parentEntryIndex - 1
                }
                merged.append(CollectedEntry(
                    name: entry.name,
                    size: entry.size,
                    isDirectory: entry.isDirectory,
                    depth: entry.depth,
                    parentEntryIndex: newParent
                ))
            }
        }

        timings.parallelMerge = ContinuousClock.now - mergeStart
        timings.ftsWalk += ftsEnd - ftsStart  // approximate total fts time (includes parallel)

        return merged
    }

    // MARK: - fts walks

    /// Shallow scan: returns root + immediate children only. Also returns (mainIndex, path) for subdirectories.
    nonisolated private func shallowScan(path: String, visitedDirs: inout Set<DeviceInode>) -> (entries: [CollectedEntry], topDirs: [(mainIndex: Int, path: String)]) {
        var entries: [CollectedEntry] = []
        var topDirs: [(Int, String)] = []

        let pathCStr = strdup(path)!
        defer { free(pathCStr) }
        var argv: [UnsafeMutablePointer<CChar>?] = [pathCStr, nil]

        let opts = Int32(FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR)
        guard let fts = fts_open(&argv, opts, nil) else { return (entries, topDirs) }
        defer { fts_close(fts) }

        while let ent = fts_read(fts) {
            let info = Int32(ent.pointee.fts_info)
            let level = Int(ent.pointee.fts_level)

            switch info {
            case FTS_D: // Directory pre-visit
                if let statp = ent.pointee.fts_statp {
                    let di = DeviceInode(device: statp.pointee.st_dev, inode: statp.pointee.st_ino)
                    if !visitedDirs.insert(di).inserted {
                        fts_set(fts, ent, FTS_SKIP)
                        continue
                    }
                }

                let name = ftsEntryName(ent)
                let entryIdx = entries.count
                entries.append(CollectedEntry(
                    name: name.isEmpty ? URL(fileURLWithPath: path).lastPathComponent : name,
                    size: 0,
                    isDirectory: true,
                    depth: level,
                    parentEntryIndex: level == 0 ? -1 : 0
                ))

                if level == 1 {
                    // Top-level subdirectory — record for parallel scanning, skip deeper
                    let fullPath = String(cString: ent.pointee.fts_path)
                    topDirs.append((entryIdx, fullPath))
                    fts_set(fts, ent, FTS_SKIP)
                } else if level > 1 {
                    fts_set(fts, ent, FTS_SKIP)
                }

            case FTS_F, FTS_NSOK: // Regular file at depth 0 or 1
                if level <= 1 {
                    let name = ftsEntryName(ent)
                    var allocSize: UInt64 = 0
                    if let statp = ent.pointee.fts_statp {
                        allocSize = UInt64(statp.pointee.st_blocks) * 512
                    }
                    entries.append(CollectedEntry(
                        name: name,
                        size: allocSize,
                        isDirectory: false,
                        depth: level,
                        parentEntryIndex: 0
                    ))
                }

            default:
                break
            }
        }

        return (entries, topDirs)
    }

    /// Full recursive fts walk of a subtree. Runs synchronously on a GCD thread.
    ///
    /// Uses level-indexed parent tracking instead of a push/pop dirStack.
    /// This avoids FTS_DP balance issues with FTS_SKIP (whose post-order
    /// behavior is platform-dependent).
    nonisolated private func ftsWalkFull(path: String, visitedDirs: inout Set<DeviceInode>) -> [CollectedEntry] {
        var entries: [CollectedEntry] = []
        entries.reserveCapacity(50_000)

        // levelParent[N] = entry index of the most recently entered directory at fts_level N.
        // A file or directory at level N has its parent at levelParent[N-1].
        var levelParent: [Int] = []

        let pathCStr = strdup(path)!
        defer { free(pathCStr) }
        var argv: [UnsafeMutablePointer<CChar>?] = [pathCStr, nil]

        let opts = Int32(FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR)
        guard let fts = fts_open(&argv, opts, nil) else { return entries }
        defer { fts_close(fts) }

        while let ent = fts_read(fts) {
            let info = Int32(ent.pointee.fts_info)
            let level = Int(ent.pointee.fts_level)

            switch info {
            case FTS_D: // Directory pre-visit
                // Firm-link dedup (skip level 0 — it's the subtree root, already tracked by shallowScan)
                if level > 0, let statp = ent.pointee.fts_statp {
                    let di = DeviceInode(device: statp.pointee.st_dev, inode: statp.pointee.st_ino)
                    if !visitedDirs.insert(di).inserted {
                        fts_set(fts, ent, FTS_SKIP)
                        continue
                    }
                }

                let name = ftsEntryName(ent)
                let parentIdx = level > 0 ? levelParent[level - 1] : -1
                let entryIdx = entries.count
                entries.append(CollectedEntry(
                    name: name.isEmpty ? URL(fileURLWithPath: path).lastPathComponent : name,
                    size: 0,
                    isDirectory: true,
                    depth: level,
                    parentEntryIndex: parentIdx
                ))

                // Track this directory as the parent for deeper entries
                if level >= levelParent.count {
                    levelParent.append(entryIdx)
                } else {
                    levelParent[level] = entryIdx
                }

            case FTS_DP: // Directory post-visit — no-op with level-based tracking
                break

            case FTS_F, FTS_NSOK: // Regular file
                let name = ftsEntryName(ent)
                let parentIdx = level > 0 ? levelParent[level - 1] : -1
                var allocSize: UInt64 = 0
                if let statp = ent.pointee.fts_statp {
                    allocSize = UInt64(statp.pointee.st_blocks) * 512
                }
                entries.append(CollectedEntry(
                    name: name,
                    size: allocSize,
                    isDirectory: false,
                    depth: level,
                    parentEntryIndex: parentIdx
                ))

            case FTS_SL, FTS_SLNONE:
                break // skip symlinks

            default:
                break // FTS_DNR, FTS_ERR, etc.
            }
        }

        return entries
    }

    // MARK: - Helpers

    /// Extract the filename from an FTSENT. fts_name is a flexible array member
    /// that Swift can't access directly, so we use fts_path + fts_namelen.
    nonisolated private func ftsEntryName(_ ent: UnsafeMutablePointer<FTSENT>) -> String {
        let pathPtr = ent.pointee.fts_path!
        let nameLen = Int(ent.pointee.fts_namelen)
        guard nameLen > 0 else { return "" }
        let pathLen = strlen(pathPtr)
        let nameStart = pathPtr.advanced(by: Int(pathLen) - nameLen)
        return String(cString: nameStart)
    }

    // MARK: - Tree construction

    /// Build a FileTree from flat collected entries. Uses BFS ordering to ensure
    /// each parent's children are contiguous in the nodes array.
    nonisolated private func buildTreeFromEntries(_ entries: [CollectedEntry]) -> FileTree {
        var tree = FileTree()
        guard !entries.isEmpty else { return tree }

        // Count children per parent for efficient grouping
        var childCount = [Int](repeating: 0, count: entries.count)
        for entry in entries where entry.parentEntryIndex >= 0 {
            childCount[entry.parentEntryIndex] += 1
        }

        // Build children-of mapping using flat arrays (avoids array-of-arrays heap allocations)
        // childStart[i] = offset into childrenFlat where i's children begin
        var childStartArr = [Int](repeating: 0, count: entries.count)
        var offset = 0
        for i in 0..<entries.count {
            childStartArr[i] = offset
            offset += childCount[i]
        }
        var childrenFlat = [Int](repeating: 0, count: entries.count)
        var insertPos = childStartArr // write cursors
        for (i, entry) in entries.enumerated() where entry.parentEntryIndex >= 0 {
            let p = entry.parentEntryIndex
            childrenFlat[insertPos[p]] = i
            insertPos[p] += 1
        }

        // BFS: add nodes so children are contiguous in tree.nodes
        var entryToNode = [Int](repeating: -1, count: entries.count)

        // Root
        let rootEntry = entries[0]
        entryToNode[0] = tree.addNode(FileNode(
            name: rootEntry.name, size: 0, isDirectory: true, parentIndex: -1, depth: rootEntry.depth
        ))
        tree.rootIndex = entryToNode[0]

        // Pre-allocate nodes array capacity
        tree.nodes.reserveCapacity(entries.count)

        var queue = [0]
        queue.reserveCapacity(entries.count / 4) // rough estimate: 1/4 are directories
        var head = 0

        while head < queue.count {
            let parentEntryIdx = queue[head]
            head += 1

            let cc = childCount[parentEntryIdx]
            if cc == 0 { continue }

            let parentNodeIdx = entryToNode[parentEntryIdx]
            let nodeChildStart = tree.nodeCount
            let csStart = childStartArr[parentEntryIdx]

            for j in 0..<cc {
                let childEntryIdx = childrenFlat[csStart + j]
                let entry = entries[childEntryIdx]
                entryToNode[childEntryIdx] = tree.addNode(FileNode(
                    name: entry.name,
                    size: entry.size,
                    allocSize: entry.size,
                    isDirectory: entry.isDirectory,
                    parentIndex: parentNodeIdx,
                    depth: entry.depth
                ))
                if entry.isDirectory {
                    queue.append(childEntryIdx)
                }
            }

            tree.setChildren(of: parentNodeIdx, start: nodeChildStart, count: cc)
        }

        return tree
    }

    // MARK: - Size propagation

    nonisolated private func propagateSizes(tree: inout FileTree) {
        for i in stride(from: tree.nodeCount - 1, through: 0, by: -1) {
            let node = tree.nodes[i]
            if !node.isDirectory { continue }

            var totalSize: UInt64 = 0
            for childIdx in tree.children(of: i) {
                totalSize += tree.nodes[childIdx].size
            }
            tree.nodes[i].size = totalSize
            tree.nodes[i].allocSize = totalSize
        }
    }
}
