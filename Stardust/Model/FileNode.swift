import Foundation

/// A single node in the file tree. Uses indices into a flat array for
/// cache-friendly, ARC-free traversal.
struct FileNode: Sendable {
    var name: String
    var size: UInt64            // total size including children
    var allocSize: UInt64       // allocated size on disk
    var isDirectory: Bool
    var childStart: Int         // first child index in FileTree.nodes
    var childCount: Int         // number of direct children
    var parentIndex: Int        // index of parent (-1 for root)
    var depth: Int

    init(
        name: String,
        size: UInt64 = 0,
        allocSize: UInt64 = 0,
        isDirectory: Bool,
        parentIndex: Int = -1,
        depth: Int = 0
    ) {
        self.name = name
        self.size = size
        self.allocSize = allocSize
        self.isDirectory = isDirectory
        self.childStart = 0
        self.childCount = 0
        self.parentIndex = parentIndex
        self.depth = depth
    }
}
