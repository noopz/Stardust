import Foundation

/// A flat-array-backed file tree. Value type with copy-on-write semantics
/// for safe UI snapshots.
struct FileTree: Sendable {
    var nodes: [FileNode] = []
    var rootIndex: Int = 0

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
    }

    mutating func addSize(_ size: UInt64, to index: Int) {
        nodes[index].size += size
    }

    mutating func setSize(_ size: UInt64, of index: Int) {
        nodes[index].size = size
    }

    func children(of index: Int) -> Range<Int> {
        let node = nodes[index]
        guard node.childCount > 0 else { return 0..<0 }
        return node.childStart..<(node.childStart + node.childCount)
    }

    func sortedChildren(of index: Int) -> [Int] {
        children(of: index).sorted { nodes[$0].size > nodes[$1].size }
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
        // Drop the root name if it's "/" to avoid double-slash
        if components.first == "/" {
            return "/" + components.dropFirst().joined(separator: "/")
        }
        return components.joined(separator: "/")
    }

    /// Finds a node by walking path components from the root.
    /// `relativeComponents` should be the path components relative to the scan root.
    /// e.g., for "/Users/zack/Library/Caches" scanned from "/Users/zack",
    /// pass ["Library", "Caches"].
    func findNode(relativeComponents: [String]) -> Int? {
        guard !nodes.isEmpty else { return nil }
        var current = rootIndex
        for component in relativeComponents {
            let childRange = children(of: current)
            guard let match = childRange.first(where: { nodes[$0].name == component }) else {
                return nil
            }
            current = match
        }
        return current
    }

    /// Returns the top N biggest files as (nodeIndex, size), sorted descending.
    func biggestFiles(limit: Int) -> [(index: Int, size: UInt64)] {
        var files: [(index: Int, size: UInt64)] = []
        files.reserveCapacity(min(limit * 2, nodes.count))
        for (i, node) in nodes.enumerated() where !node.isDirectory {
            files.append((i, node.size))
        }
        files.sort { $0.size > $1.size }
        return Array(files.prefix(limit))
    }
}
