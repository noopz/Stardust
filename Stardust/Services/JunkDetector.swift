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
        var primaryIndex: Int? { instances.max(by: { $0.size < $1.size })?.id }
    }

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

    /// For fixed paths, show the CHILDREN of the matched directory as individual
    /// instances so users can selectively delete (individual models, games, device
    /// support versions, etc.) rather than seeing one opaque blob.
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

            // If this directory has children, expose each child as a separate
            // selectable instance so users get fine-grained control
            if node.isDirectory, node.childCount > 0 {
                let sortedChildren = tree.sortedChildren(of: idx)
                for childIdx in sortedChildren {
                    let child = tree.nodes[childIdx]
                    guard child.size > 0 else { continue }
                    let childPath = absPath + "/" + child.name
                    found.append(DetectedJunk(
                        id: childIdx,
                        name: child.name,
                        size: child.size,
                        path: childPath,
                        modDate: modificationDate(for: childPath)
                    ))
                }
            } else {
                // Leaf file or empty dir — show as-is
                found.append(DetectedJunk(
                    id: idx,
                    name: URL(fileURLWithPath: absPath).lastPathComponent,
                    size: node.size,
                    path: absPath,
                    modDate: nil
                ))
            }
        }

        found.sort { $0.size > $1.size }
        return found
    }

    // MARK: - Pattern-based detection (tree walk)

    private func detectPattern(nameMatch: String, maxDepth: Int, markerChild: String?) -> [DetectedJunk] {
        guard tree.nodeCount > 0 else { return [] }
        var found: [DetectedJunk] = []
        let rootDepth = tree.nodes[tree.rootIndex].depth

        for (i, node) in tree.nodes.enumerated() {
            guard node.isDirectory else { continue }
            guard node.name == nameMatch else { continue }
            guard node.size > 0 else { continue }

            let relativeDepth = node.depth - rootDepth
            if maxDepth > 0, relativeDepth > maxDepth { continue }

            if isNestedMatch(index: i, nameMatch: nameMatch) { continue }

            if let marker = markerChild {
                let childRange = tree.children(of: i)
                let hasMarker = childRange.contains { tree.nodes[$0].name == marker }
                if !hasMarker { continue }
            }

            let fullPath = buildFullPath(for: i)

            // Build a meaningful context name from the path — show the project
            // folder name (parent) and grandparent for disambiguation
            let contextName = buildContextName(for: i)

            let modDate = modificationDate(for: fullPath)
            found.append(DetectedJunk(
                id: i,
                name: contextName,
                size: node.size,
                path: fullPath,
                modDate: modDate
            ))
        }

        found.sort { $0.size > $1.size }
        return found
    }

    /// Build a context name by walking up the tree to find the project root.
    /// e.g. for node_modules in ~/projects/myapp/node_modules → "myapp"
    /// For deeper nesting like ~/projects/myapp/packages/web/node_modules → "myapp/packages/web"
    private func buildContextName(for index: Int) -> String {
        let node = tree.nodes[index]
        guard node.parentIndex >= 0 else { return node.name }

        let parent = tree.nodes[node.parentIndex]
        // If parent is close to root (depth <= rootDepth + 2), just use parent name
        let rootDepth = tree.nodes[tree.rootIndex].depth
        if parent.depth <= rootDepth + 2 {
            return parent.name
        }

        // Walk up to build a short relative path from a recognizable ancestor
        var components: [String] = []
        var current = node.parentIndex
        let maxComponents = 3
        while current >= 0, components.count < maxComponents {
            let n = tree.nodes[current]
            if n.depth <= rootDepth { break }
            components.insert(n.name, at: 0)
            current = n.parentIndex
        }
        return components.joined(separator: "/")
    }

    private func isNestedMatch(index: Int, nameMatch: String) -> Bool {
        var current = tree.nodes[index].parentIndex
        while current >= 0 {
            if tree.nodes[current].name == nameMatch { return true }
            current = tree.nodes[current].parentIndex
        }
        return false
    }

    private func buildFullPath(for index: Int) -> String {
        let treePath = tree.path(to: index)
        let rootName = tree.nodes[tree.rootIndex].name
        if treePath.hasPrefix(rootName) {
            let suffix = String(treePath.dropFirst(rootName.count))
            return scanRoot.path + suffix
        }
        return scanRoot.path
    }

    private func modificationDate(for path: String) -> Date? {
        try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date
    }
}
