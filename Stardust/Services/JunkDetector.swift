import Foundation
import os

/// Walks the scanned FileTree and detects junk matching each category's strategy.
/// Returns detected instances with size, path, and staleness info.
struct JunkDetector {
    let tree: FileTree
    let scanRoot: URL

    struct Result {
        let category: JunkCategory
        let instances: [DetectedJunk]
        var totalSize: UInt64 { instances.reduce(0) { $0 + $1.size } }
        /// The node index of the largest instance (for sunburst navigation)
        var primaryIndex: Int? { instances.max(by: { $0.size < $1.size })?.id }
    }

    /// Run all detections and return categories that have matches, sorted by total size.
    func detect() -> [Result] {
        var results: [Result] = []
        for category in JunkCategories.all() {
            let instances: [DetectedJunk]
            switch category.strategy {
            case .fixedPaths(let paths):
                instances = detectFixed(paths: paths)
            case .pattern(let nameMatch, let maxDepth):
                instances = detectPattern(nameMatch: nameMatch, maxDepth: maxDepth, markerChild: nil)
            case .patternWithMarker(let nameMatch, let markerChild, let maxDepth):
                instances = detectPattern(nameMatch: nameMatch, maxDepth: maxDepth, markerChild: markerChild)
            }
            if !instances.isEmpty {
                results.append(Result(category: category, instances: instances))
            }
        }
        results.sort { $0.totalSize > $1.totalSize }
        return results
    }

    // MARK: - Fixed path detection

    private func detectFixed(paths: [String]) -> [DetectedJunk] {
        var found: [DetectedJunk] = []
        let rootPath = scanRoot.path
        for absPath in paths {
            guard absPath.hasPrefix(rootPath) else { continue }
            let relative = String(absPath.dropFirst(rootPath.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let index: Int?
            if relative.isEmpty {
                index = tree.rootIndex
            } else {
                let components = relative.split(separator: "/").map(String.init)
                index = tree.findNode(relativeComponents: components)
            }
            guard let idx = index else { continue }
            let node = tree.nodes[idx]
            guard node.size > 0 else { continue }

            let displayName = URL(fileURLWithPath: absPath).lastPathComponent
            found.append(DetectedJunk(
                id: idx,
                name: displayName,
                size: node.size,
                path: absPath,
                modDate: nil  // Skip filesystem stat for fixed paths — always relevant
            ))
        }
        return found
    }

    // MARK: - Pattern-based detection (tree walk)

    private func detectPattern(nameMatch: String, maxDepth: Int, markerChild: String?) -> [DetectedJunk] {
        guard tree.nodeCount > 0 else { return [] }
        var found: [DetectedJunk] = []
        let rootDepth = tree.nodes[tree.rootIndex].depth

        // Walk all directory nodes looking for name matches
        for (i, node) in tree.nodes.enumerated() {
            guard node.isDirectory else { continue }
            guard node.name == nameMatch else { continue }
            guard node.size > 0 else { continue }

            // Depth limit relative to scan root
            let relativeDepth = node.depth - rootDepth
            if maxDepth > 0, relativeDepth > maxDepth { continue }

            // Don't match if this is a child of another match of the same name
            // (e.g. node_modules/foo/node_modules — skip nested ones)
            if isNestedMatch(index: i, nameMatch: nameMatch) { continue }

            // Marker child check: verify the directory contains the expected marker
            if let marker = markerChild {
                let childRange = tree.children(of: i)
                let hasMarker = childRange.contains { tree.nodes[$0].name == marker }
                if !hasMarker { continue }
            }

            // Build full path for display
            let fullPath = buildFullPath(for: i)

            // Get parent directory name for context (the project name)
            let contextName: String
            if node.parentIndex >= 0 {
                contextName = tree.nodes[node.parentIndex].name
            } else {
                contextName = nameMatch
            }

            let modDate = modificationDate(for: fullPath)
            found.append(DetectedJunk(
                id: i,
                name: contextName,
                size: node.size,
                path: fullPath,
                modDate: modDate
            ))
        }

        // Sort by size descending
        found.sort { $0.size > $1.size }
        return found
    }

    /// Check if an ancestor is also a match (nested node_modules etc.)
    private func isNestedMatch(index: Int, nameMatch: String) -> Bool {
        var current = tree.nodes[index].parentIndex
        while current >= 0 {
            if tree.nodes[current].name == nameMatch {
                return true
            }
            current = tree.nodes[current].parentIndex
        }
        return false
    }

    /// Build full filesystem path for a node index.
    private func buildFullPath(for index: Int) -> String {
        let treePath = tree.path(to: index)
        let rootName = tree.nodes[tree.rootIndex].name
        if treePath.hasPrefix(rootName) {
            let suffix = String(treePath.dropFirst(rootName.count))
            return scanRoot.path + suffix
        }
        return scanRoot.path
    }

    /// Get modification date for a path (best-effort, nil on failure).
    private func modificationDate(for path: String) -> Date? {
        try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date
    }
}
