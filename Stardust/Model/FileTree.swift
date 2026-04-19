import Foundation

/// A flat-array-backed file tree. Value type with copy-on-write semantics
/// for safe UI snapshots.
///
/// Why a flat array:
/// - 2M nodes × ~80 bytes = ~160MB contiguous memory → fits in L3, prefetch-friendly
/// - Zero ARC overhead (struct value types, no heap allocations per node)
/// - O(1) random access by index
/// - Free CoW snapshots for SwiftUI (Array semantics)
/// - Sequential iteration for full-tree scans is ~10× faster than pointer-chasing
///
/// Accelerator: `childLookup` provides O(1) amortized name→index resolution
/// for directories with many children (avoiding O(k) linear scan).
struct FileTree: Sendable {
    var nodes: [FileNode] = []
    var rootIndex: Int = 0

    /// Hash-based child lookup: [parentIndex: [childName: childIndex]]
    /// Built lazily on first findNode call. Gives O(1) path resolution
    /// instead of O(children) per path component.
    private var childLookup: [Int: [String: Int]] = [:]

    var root: FileNode? {
        nodes.isEmpty ? nil : nodes[rootIndex]
    }

    var totalSize: UInt64 {
        root?.size ?? 0
    }

    var nodeCount: Int { nodes.count }

    @discardableResult
    mutating func addNode(_ node: FileNode) -> Int {
        let index = nodes.count
        nodes.append(node)
        return index
    }

    mutating func setChildren(of parentIndex: Int, start: Int, count: Int) {
        nodes[parentIndex].childStart = start
        nodes[parentIndex].childCount = count
        // Invalidate lookup for this parent since children changed
        childLookup.removeValue(forKey: parentIndex)
    }

    mutating func addSize(_ size: UInt64, to index: Int) {
        nodes[index].size += size
    }

    mutating func setSize(_ size: UInt64, of index: Int) {
        nodes[index].size = size
    }

    /// Remove a node from the tree by zeroing its size and subtracting from all ancestors.
    /// The node remains in the array (to preserve indices) but becomes invisible to the UI
    /// since sortedChildren/biggestFiles skip zero-size nodes.
    mutating func removeNode(at index: Int) {
        let size = nodes[index].size
        guard size > 0 else { return }

        // Invalidate child lookup for this node's parent so ghost nodes aren't resolved
        let parentIdx = nodes[index].parentIndex
        if parentIdx >= 0 {
            childLookup[parentIdx]?.removeValue(forKey: nodes[index].name)
        }

        // Zero out this node and all its descendants
        zeroSubtree(at: index)

        // Subtract size from all ancestors
        var parent = parentIdx
        while parent >= 0 {
            if nodes[parent].size >= size {
                nodes[parent].size -= size
            } else {
                nodes[parent].size = 0
            }
            parent = nodes[parent].parentIndex
        }
    }

    private mutating func zeroSubtree(at index: Int) {
        nodes[index].size = 0
        let childRange = children(of: index)
        for child in childRange {
            zeroSubtree(at: child)
        }
    }

    func children(of index: Int) -> Range<Int> {
        let node = nodes[index]
        guard node.childCount > 0 else { return 0..<0 }
        return node.childStart..<(node.childStart + node.childCount)
    }

    func sortedChildren(of index: Int) -> [Int] {
        children(of: index)
            .filter { nodes[$0].size > 0 }
            .sorted { nodes[$0].size > nodes[$1].size }
    }

    /// Count non-directory nodes in a subtree. Fast O(childCount) for shallow dirs,
    /// recursive for deep trees. Capped at `limit` to avoid excessive counting.
    func fileCount(under index: Int, limit: Int = 100_000) -> Int {
        let node = nodes[index]
        guard node.isDirectory else { return 1 }
        var count = 0
        let range = children(of: index)
        for childIdx in range {
            if nodes[childIdx].isDirectory {
                count += fileCount(under: childIdx, limit: limit - count)
            } else if nodes[childIdx].size > 0 {
                count += 1
            }
            if count >= limit { return count }
        }
        return count
    }

    /// Returns the full path from root to the given node.
    func path(to index: Int) -> String {
        var components: [String] = []
        var current = index
        while current >= 0 {
            components.append(nodes[current].name)
            current = nodes[current].parentIndex
        }
        components.reverse()
        if components.first == "/" {
            return "/" + components.dropFirst().joined(separator: "/")
        }
        return components.joined(separator: "/")
    }

    /// Finds a node by walking path components from the root.
    /// Uses hash-based child lookup for O(1) per component instead of O(children).
    mutating func findNode(relativeComponents: [String]) -> Int? {
        guard !nodes.isEmpty else { return nil }
        var current = rootIndex
        for component in relativeComponents {
            if let cached = childLookup[current]?[component] {
                current = cached
            } else {
                // Build lookup for this parent on first access
                buildChildLookup(for: current)
                guard let match = childLookup[current]?[component] else {
                    return nil
                }
                current = match
            }
        }
        return current
    }

    private mutating func buildChildLookup(for parentIndex: Int) {
        let range = children(of: parentIndex)
        var lookup: [String: Int] = [:]
        lookup.reserveCapacity(range.count)
        for childIdx in range {
            lookup[nodes[childIdx].name] = childIdx
        }
        childLookup[parentIndex] = lookup
    }

    /// Returns the top N biggest files using partial sort (O(n) single pass + O(k log k) sort).
    /// Much faster than sorting all 2M nodes when k << n.
    func biggestFiles(limit: Int) -> [(index: Int, size: UInt64)] {
        guard !nodes.isEmpty, limit > 0 else { return [] }

        // For small trees, just sort directly
        if nodes.count < limit * 4 {
            var files: [(index: Int, size: UInt64)] = []
            for (i, node) in nodes.enumerated() where !node.isDirectory && node.size > 0 {
                files.append((i, node.size))
            }
            files.sort { $0.size > $1.size }
            return Array(files.prefix(limit))
        }

        // Use a min-heap of size `limit` for O(n log k) selection
        var heap = MinHeap(capacity: limit)
        for (i, node) in nodes.enumerated() where !node.isDirectory && node.size > 0 {
            heap.insertIfLarger(index: i, size: node.size)
        }
        // Extract sorted descending
        var result = heap.drain()
        result.sort { $0.size > $1.size }
        return result
    }

    /// Build a lookup table for all children of all directories.
    /// Call once after scan completes for fastest subsequent path resolution.
    mutating func buildAllLookups() {
        childLookup.removeAll()
        childLookup.reserveCapacity(nodes.count / 10) // ~10% are directories
        for (i, node) in nodes.enumerated() where node.isDirectory && node.childCount > 0 {
            buildChildLookup(for: i)
        }
    }
}

// MARK: - Min-Heap for top-K selection

/// A fixed-capacity min-heap for efficiently finding the K largest items in O(n log k).
/// Much better than O(n log n) full sort when k << n (e.g., top 200 of 2M files).
private struct MinHeap {
    private var storage: [(index: Int, size: UInt64)]
    private let capacity: Int

    init(capacity: Int) {
        self.capacity = capacity
        self.storage = []
        self.storage.reserveCapacity(capacity + 1)
    }

    var minSize: UInt64 {
        storage.isEmpty ? 0 : storage[0].size
    }

    mutating func insertIfLarger(index: Int, size: UInt64) {
        if storage.count < capacity {
            storage.append((index, size))
            siftUp(storage.count - 1)
        } else if size > minSize {
            storage[0] = (index, size)
            siftDown(0)
        }
    }

    mutating func drain() -> [(index: Int, size: UInt64)] {
        return storage
    }

    private mutating func siftUp(_ idx: Int) {
        var i = idx
        while i > 0 {
            let parent = (i - 1) / 2
            if storage[i].size < storage[parent].size {
                storage.swapAt(i, parent)
                i = parent
            } else {
                break
            }
        }
    }

    private mutating func siftDown(_ idx: Int) {
        var i = idx
        let count = storage.count
        while true {
            var smallest = i
            let left = 2 * i + 1
            let right = 2 * i + 2
            if left < count && storage[left].size < storage[smallest].size {
                smallest = left
            }
            if right < count && storage[right].size < storage[smallest].size {
                smallest = right
            }
            if smallest != i {
                storage.swapAt(i, smallest)
                i = smallest
            } else {
                break
            }
        }
    }
}
