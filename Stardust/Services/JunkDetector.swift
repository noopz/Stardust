import Foundation
import AppKit
import CryptoKit
import os

/// Walks the scanned FileTree and detects junk matching each category's strategy.
/// Returns detected instances with size, path, staleness, and confidence info.
struct JunkDetector {
    var tree: FileTree
    let scanRoot: URL

    struct Result {
        let category: JunkCategory
        let instances: [DetectedJunk]
        var totalSize: UInt64 { instances.reduce(0) { $0 + $1.size } }
        var primaryIndex: Int? { instances.max(by: { $0.size < $1.size })?.id }
    }

    mutating func detect() -> [Result] {
        // Check running processes once upfront so we don't shell out per-category
        let runningProcesses = Self.runningProcessNames()
        var results: [Result] = []
        for category in JunkCategories.all() {
            var instances: [DetectedJunk]
            switch category.strategy {
            case .fixedPaths(let paths):
                instances = detectFixed(paths: paths, category: category)
            case .pattern(let nameMatch, let maxDepth):
                instances = detectPattern(nameMatch: nameMatch, maxDepth: maxDepth, markerChild: nil, category: category)
            case .patternWithMarker(let nameMatch, let markerChild, let maxDepth):
                instances = detectPattern(nameMatch: nameMatch, maxDepth: maxDepth, markerChild: markerChild, category: category)
            case .extensionMatch(let extensions, let minSize, let olderThanDays):
                instances = detectByExtension(extensions: extensions, minSize: minSize, olderThanDays: olderThanDays, category: category)
            case .orphanedAppData:
                instances = detectOrphanedAppData(category: category)
            case .staleDownloads(let directories, let extensions, let olderThanDays):
                instances = detectStaleDownloads(directories: directories, extensions: extensions, olderThanDays: olderThanDays, category: category)
            case .duplicates(let minSize):
                instances = detectDuplicates(minSize: minSize, category: category)
            }
            // If this category's owning process is running, cap confidence and warn
            if !category.activeProcessNames.isEmpty {
                let isActive = category.activeProcessNames.contains { runningProcesses.contains($0) }
                if isActive {
                    let matchedProcess = category.activeProcessNames.first { runningProcesses.contains($0) } ?? "unknown"
                    instances = instances.map { item in
                        let cappedConfidence = min(item.confidence, .low)
                        let warning = "⚠ \(matchedProcess) is running — quit it before deleting"
                        let newReason = item.reason.map { warning + ", " + $0 } ?? warning
                        return DetectedJunk(
                            id: item.id, name: item.name, size: item.size,
                            path: item.path, modDate: item.modDate,
                            accessDate: item.accessDate, confidence: cappedConfidence,
                            reason: newReason, isDirectory: item.isDirectory,
                            fileCount: item.fileCount
                        )
                    }
                }
            }
            if !instances.isEmpty {
                results.append(Result(category: category, instances: instances))
            }
        }
        results.sort { $0.totalSize > $1.totalSize }
        return results
    }

    // MARK: - Process Detection

    /// Get the set of running process names by reading /proc-equivalent via sysctl.
    /// Uses NSWorkspace for GUI apps and `ps` for CLI processes. Called once per detection pass.
    private static func runningProcessNames() -> Set<String> {
        var names = Set<String>()
        // GUI apps via NSWorkspace (fast, no subprocess)
        for app in NSWorkspace.shared.runningApplications {
            if let name = app.localizedName {
                names.insert(name)
            }
            if let bundleID = app.bundleIdentifier {
                // Extract last component (e.g. "com.docker.backend" → "com.docker.backend")
                names.insert(bundleID)
            }
        }
        // CLI processes via sysctl — avoids shelling out to `ps`
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var size: Int = 0
        // First call to get buffer size
        guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0, size > 0 else {
            return names
        }
        let count = size / MemoryLayout<kinfo_proc>.stride
        var procs = [kinfo_proc](repeating: kinfo_proc(), count: count)
        guard sysctl(&mib, UInt32(mib.count), &procs, &size, nil, 0) == 0 else {
            return names
        }
        let actualCount = size / MemoryLayout<kinfo_proc>.stride
        for i in 0..<actualCount {
            var proc = procs[i]
            let procName = withUnsafePointer(to: &proc.kp_proc.p_comm) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXCOMLEN)) { cStr in
                    String(cString: cStr)
                }
            }
            if !procName.isEmpty {
                names.insert(procName)
            }
        }
        return names
    }

    // MARK: - Fixed path detection

    /// For fixed paths, show the CHILDREN of the matched directory as individual
    /// instances so users can selectively delete.
    private mutating func detectFixed(paths: [String], category: JunkCategory) -> [DetectedJunk] {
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

            // If this directory has children, expose each child as a separate instance
            // Skip trivially small children (<100KB) to reduce noise
            if node.isDirectory, node.childCount > 0 {
                let sortedChildren = tree.sortedChildren(of: idx)
                for childIdx in sortedChildren {
                    let child = tree.nodes[childIdx]
                    guard child.size >= 102_400 else { continue }
                    let childPath = absPath + "/" + child.name
                    let dates = fileDates(for: childPath)
                    let confidence = computeConfidence(
                        category: category,
                        modDate: dates.mod,
                        accessDate: dates.access,
                        size: child.size
                    )
                    let reason = buildReason(category: category, modDate: dates.mod, accessDate: dates.access, size: child.size)
                    found.append(DetectedJunk(
                        id: childIdx,
                        name: child.name,
                        size: child.size,
                        path: childPath,
                        modDate: dates.mod,
                        accessDate: dates.access,
                        confidence: confidence,
                        reason: reason,
                        isDirectory: child.isDirectory,
                        fileCount: child.isDirectory ? tree.fileCount(under: childIdx, limit: 10_000) : 0
                    ))
                }
            } else {
                let dates = fileDates(for: absPath)
                let confidence = computeConfidence(
                    category: category,
                    modDate: dates.mod,
                    accessDate: dates.access,
                    size: node.size
                )
                found.append(DetectedJunk(
                    id: idx,
                    name: URL(fileURLWithPath: absPath).lastPathComponent,
                    size: node.size,
                    path: absPath,
                    modDate: dates.mod,
                    accessDate: dates.access,
                    confidence: confidence,
                    reason: buildReason(category: category, modDate: dates.mod, accessDate: dates.access, size: node.size),
                    isDirectory: node.isDirectory,
                    fileCount: node.isDirectory ? tree.fileCount(under: idx, limit: 10_000) : 0
                ))
            }
        }

        found.sort { sortScore($0, category) > sortScore($1, category) }
        return found
    }

    // MARK: - Pattern-based detection (tree walk)

    private func detectPattern(nameMatch: String, maxDepth: Int, markerChild: String?, category: JunkCategory) -> [DetectedJunk] {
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
            let contextName = buildContextName(for: i)

            // For project build artifacts, check if the project is still active
            let dates = fileDates(for: fullPath)
            let projectActivity = checkProjectActivity(for: i)
            let confidence = computeConfidenceForProject(
                category: category,
                modDate: dates.mod,
                accessDate: dates.access,
                size: node.size,
                projectLastActive: projectActivity
            )
            let reason = buildProjectReason(
                category: category,
                modDate: dates.mod,
                projectLastActive: projectActivity
            )

            found.append(DetectedJunk(
                id: i,
                name: contextName,
                size: node.size,
                path: fullPath,
                modDate: dates.mod,
                accessDate: dates.access,
                confidence: confidence,
                reason: reason,
                isDirectory: node.isDirectory,
                fileCount: node.isDirectory ? tree.fileCount(under: i, limit: 10_000) : 0
            ))
        }

        found.sort { sortScore($0, category) > sortScore($1, category) }
        return found
    }

    // MARK: - Extension-based detection

    private func detectByExtension(extensions: [String], minSize: UInt64, olderThanDays: Int?, category: JunkCategory) -> [DetectedJunk] {
        guard tree.nodeCount > 0 else { return [] }
        let extSet = Set(extensions.map { $0.lowercased() })
        var found: [DetectedJunk] = []

        for (i, node) in tree.nodes.enumerated() {
            guard !node.isDirectory else { continue }
            guard node.size >= minSize else { continue }

            let ext = (node.name as NSString).pathExtension.lowercased()
            guard extSet.contains(ext) else { continue }

            let fullPath = buildFullPath(for: i)
            let dates = fileDates(for: fullPath)

            if let maxAge = olderThanDays {
                guard let modDate = dates.mod else { continue }
                let days = Calendar.current.dateComponents([.day], from: modDate, to: Date()).day ?? 0
                guard days >= maxAge else { continue }
            }

            let confidence = computeConfidence(
                category: category,
                modDate: dates.mod,
                accessDate: dates.access,
                size: node.size
            )

            found.append(DetectedJunk(
                id: i,
                name: node.name,
                size: node.size,
                path: fullPath,
                modDate: dates.mod,
                accessDate: dates.access,
                confidence: confidence,
                reason: buildReason(category: category, modDate: dates.mod, accessDate: dates.access, size: node.size),
                isDirectory: false,
                fileCount: 0
            ))
        }

        found.sort { sortScore($0, category) > sortScore($1, category) }
        return Array(found.prefix(50))
    }

    // MARK: - Stale downloads detection

    private mutating func detectStaleDownloads(directories: [String], extensions: [String], olderThanDays: Int, category: JunkCategory) -> [DetectedJunk] {
        guard tree.nodeCount > 0 else { return [] }
        let extSet = Set(extensions.map { $0.lowercased() })
        let rootPath = scanRoot.path
        var found: [DetectedJunk] = []

        for dirPath in directories {
            guard dirPath.hasPrefix(rootPath) else { continue }
            let relative = String(dirPath.dropFirst(rootPath.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let dirIndex: Int?
            if relative.isEmpty {
                dirIndex = tree.rootIndex
            } else {
                let components = relative.split(separator: "/").map(String.init)
                dirIndex = tree.findNode(relativeComponents: components)
            }
            guard let idx = dirIndex else { continue }

            let children = tree.children(of: idx)
            for childIdx in children {
                let child = tree.nodes[childIdx]
                guard !child.isDirectory else { continue }
                guard child.size > 0 else { continue }

                let ext = (child.name as NSString).pathExtension.lowercased()
                guard extSet.contains(ext) else { continue }

                let childPath = dirPath + "/" + child.name
                let dates = fileDates(for: childPath)
                guard let modDate = dates.mod else { continue }
                let days = Calendar.current.dateComponents([.day], from: modDate, to: Date()).day ?? 0
                guard days >= olderThanDays else { continue }

                let confidence = computeConfidence(
                    category: category,
                    modDate: dates.mod,
                    accessDate: dates.access,
                    size: child.size
                )

                found.append(DetectedJunk(
                    id: childIdx,
                    name: child.name,
                    size: child.size,
                    path: childPath,
                    modDate: dates.mod,
                    accessDate: dates.access,
                    confidence: confidence,
                    reason: buildReason(category: category, modDate: dates.mod, accessDate: dates.access, size: child.size),
                    isDirectory: false,
                    fileCount: 0
                ))
            }
        }

        found.sort { sortScore($0, category) > sortScore($1, category) }
        return found
    }

    // MARK: - Orphaned app data detection

    private mutating func detectOrphanedAppData(category: JunkCategory) -> [DetectedJunk] {
        let home = NSHomeDirectory()
        let rootPath = scanRoot.path

        let installedApps = gatherInstalledApps()

        let libraryDirs = [
            "\(home)/Library/Application Support",
            "\(home)/Library/Containers",
            "\(home)/Library/Group Containers",
        ]

        let knownSystemDirs: Set<String> = [
            "AddressBook", "Accounts", "CallHistoryDB", "CloudDocs",
            "CrashReporter", "FaceTime", "FileProvider", "Knowledge",
            "MobileSync", "SyncServices", "Dock", "com.apple.TCC",
            "com.apple.sharedfilelist", "com.apple.spotlight",
            "com.apple.icloud", "SiriAnalytics", "CloudStorage",
            "StatusKit", "AppleMediaServices", "AssistantServices",
        ]

        var found: [DetectedJunk] = []

        for dirPath in libraryDirs {
            guard dirPath.hasPrefix(rootPath) else { continue }
            let relative = String(dirPath.dropFirst(rootPath.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let dirIndex: Int?
            if relative.isEmpty {
                dirIndex = tree.rootIndex
            } else {
                let components = relative.split(separator: "/").map(String.init)
                dirIndex = tree.findNode(relativeComponents: components)
            }
            guard let idx = dirIndex else { continue }

            let children = tree.children(of: idx)
            for childIdx in children {
                let child = tree.nodes[childIdx]
                guard child.isDirectory else { continue }
                guard child.size > 10_000_000 else { continue } // < 10MB not worth showing

                let name = child.name
                if knownSystemDirs.contains(name) { continue }
                if name.hasPrefix("com.apple.") { continue }
                if name.hasPrefix(".") { continue }

                let looksLikeApp = name.contains(".") || isCapitalized(name)
                guard looksLikeApp else { continue }

                if isAppInstalled(name: name, installedApps: installedApps) { continue }

                let childPath = dirPath + "/" + name
                let dates = fileDates(for: childPath)

                // Orphaned data is higher confidence if it's also old
                var confidence: DeletionConfidence = .low
                if let mod = dates.mod {
                    let days = Calendar.current.dateComponents([.day], from: mod, to: Date()).day ?? 0
                    if days > 180 { confidence = .high }
                    else if days > 60 { confidence = .medium }
                }

                let reason: String
                if let mod = dates.mod {
                    let days = Calendar.current.dateComponents([.day], from: mod, to: Date()).day ?? 0
                    reason = "App not in /Applications, data untouched for \(days)d"
                } else {
                    reason = "App not found in /Applications"
                }

                found.append(DetectedJunk(
                    id: childIdx,
                    name: name,
                    size: child.size,
                    path: childPath,
                    modDate: dates.mod,
                    accessDate: dates.access,
                    confidence: confidence,
                    reason: reason,
                    isDirectory: child.isDirectory,
                    fileCount: child.isDirectory ? tree.fileCount(under: childIdx, limit: 10_000) : 0
                ))
            }
        }

        found.sort { sortScore($0, category) > sortScore($1, category) }
        return Array(found.prefix(30))
    }

    // MARK: - Duplicate File Detection
    //
    // Three-pass approach for efficiency at 2M+ files:
    // 1. Group by file size — only same-size files can be dupes (~95% eliminated)
    // 2. Hash first 4KB prefix — quick elimination of files that differ early (~90% of remainder)
    // 3. Full SHA-256 hash — confirm true duplicates (hardware-accelerated on Apple Silicon)

    /// Path components that indicate junk directories already handled by other categories.
    /// Skip these in duplicate detection to avoid redundant noise.
    private static let junkPathComponents: Set<String> = [
        "DerivedData", "node_modules", ".Trash", "Caches", "Cache",
        "GPUCache", "Code Cache", "CacheStorage", "target",
        "__pycache__", ".gradle", ".build", ".nuxt", ".next",
    ]

    /// Build a bitset marking all nodes inside junk directories. O(n) single pass.
    private func buildJunkMask() -> [Bool] {
        var isJunk = [Bool](repeating: false, count: tree.nodeCount)
        for (i, node) in tree.nodes.enumerated() {
            // Inherit junk status from parent
            if node.parentIndex >= 0 && isJunk[node.parentIndex] {
                isJunk[i] = true
            } else if node.isDirectory && Self.junkPathComponents.contains(node.name) {
                isJunk[i] = true
            }
        }
        return isJunk
    }

    private func detectDuplicates(minSize: UInt64, category: JunkCategory) -> [DetectedJunk] {
        guard tree.nodeCount > 0 else { return [] }

        // Pre-compute junk mask once — O(n) instead of O(n × depth)
        let isJunk = buildJunkMask()

        // Pass 1: Group file indices by size (only same-size files can be duplicates)
        // Skip files inside known junk directories — they're handled by other categories
        var sizeGroups: [UInt64: [Int]] = [:]
        for (i, node) in tree.nodes.enumerated() {
            guard !node.isDirectory && node.size >= minSize else { continue }
            guard !isJunk[i] else { continue }
            sizeGroups[node.size, default: []].append(i)
        }

        // Only keep groups with 2+ files
        let candidateGroups = sizeGroups.values.filter { $0.count >= 2 }
        guard !candidateGroups.isEmpty else { return [] }

        // Pass 2: Hash first 4KB prefix for quick elimination
        var prefixGroups: [[Int]] = []
        for group in candidateGroups {
            var prefixMap: [Data: [Int]] = [:]
            for idx in group {
                let path = buildFullPath(for: idx)
                guard let prefixHash = hashFilePrefix(path: path, bytes: 4096) else { continue }
                prefixMap[prefixHash, default: []].append(idx)
            }
            for subgroup in prefixMap.values where subgroup.count >= 2 {
                prefixGroups.append(subgroup)
            }
        }

        guard !prefixGroups.isEmpty else { return [] }

        // Pass 3: Full file hash to confirm true duplicates
        var found: [DetectedJunk] = []
        var seenHashes: Set<Data> = [] // track across groups to avoid reporting same hash twice

        for group in prefixGroups {
            var hashMap: [Data: [Int]] = [:]
            for idx in group {
                let path = buildFullPath(for: idx)
                guard let fullHash = hashFile(path: path) else { continue }
                hashMap[fullHash, default: []].append(idx)
            }

            for (hash, dupeIndices) in hashMap where dupeIndices.count >= 2 {
                guard !seenHashes.contains(hash) else { continue }
                seenHashes.insert(hash)

                // Sort by modification date — keep the oldest (original), surface the rest
                var withDates: [(idx: Int, mod: Date?)] = []
                for idx in dupeIndices {
                    let path = buildFullPath(for: idx)
                    let mod = fileDates(for: path).mod
                    withDates.append((idx, mod))
                }
                let sorted = withDates.sorted { a, b in
                    (a.mod ?? .distantPast) < (b.mod ?? .distantPast)
                }

                // Keep the first (oldest) as the "original", report the rest as duplicates
                let original = sorted[0]
                let originalName = tree.nodes[original.idx].name
                let originalPath = buildFullPath(for: original.idx)
                let copyCount = sorted.count - 1

                for entry in sorted.dropFirst() {
                    let node = tree.nodes[entry.idx]
                    let path = buildFullPath(for: entry.idx)
                    let dates = fileDates(for: path)

                    // Short description of original location
                    let originalDir = (originalPath as NSString).deletingLastPathComponent
                    let home = NSHomeDirectory()
                    let shortOriginal = originalDir.hasPrefix(home)
                        ? "~" + originalDir.dropFirst(home.count)
                        : originalDir

                    let countNote = copyCount > 1 ? " (\(copyCount) copies)" : ""
                    let nameNote = node.name != originalName ? " of \(originalName)" : ""
                    found.append(DetectedJunk(
                        id: entry.idx,
                        name: node.name,
                        size: node.size,
                        path: path,
                        modDate: dates.mod,
                        accessDate: dates.access,
                        confidence: .high,
                        reason: "Identical copy\(nameNote) — original at \(shortOriginal)\(countNote)",
                        isDirectory: false,
                        fileCount: 0
                    ))
                }
            }
        }

        found.sort { $0.size > $1.size }
        return Array(found.prefix(100)) // cap to avoid overwhelming UI
    }

    /// Hash the first N bytes of a file using SHA-256.
    private func hashFilePrefix(path: String, bytes: Int) -> Data? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { handle.closeFile() }
        let data = handle.readData(ofLength: bytes)
        guard !data.isEmpty else { return nil }
        let digest = SHA256.hash(data: data)
        return Data(digest)
    }

    /// Hash an entire file using SHA-256 with streaming reads (4MB chunks).
    /// Handles large files without loading them entirely into memory.
    private func hashFile(path: String) -> Data? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { handle.closeFile() }

        var hasher = SHA256()
        let chunkSize = 4 * 1024 * 1024 // 4MB chunks
        while true {
            let chunk = handle.readData(ofLength: chunkSize)
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return Data(digest)
    }

    // MARK: - Confidence Computation Engine

    /// Compute deletion confidence for a general item based on category, dates, and size.
    private func computeConfidence(category: JunkCategory, modDate: Date?, accessDate: Date?, size: UInt64) -> DeletionConfidence {
        // Pure caches (riskLevel .safe, no staleDays) are always high confidence
        if category.riskLevel == .safe && category.staleDays == nil {
            return .high
        }

        let modDays = modDate.map {
            Calendar.current.dateComponents([.day], from: $0, to: Date()).day ?? 0
        }

        let accessDays = accessDate.map {
            Calendar.current.dateComponents([.day], from: $0, to: Date()).day ?? 0
        }

        // If we have no date metadata at all, can't assess — be conservative
        guard modDays != nil || accessDays != nil else { return .low }

        // Use the MORE RECENT of mod/access as the "last activity" signal
        let effectiveAge = [modDays, accessDays].compactMap { $0 }.min() ?? 0

        // Compare against category-specific threshold
        let threshold = category.staleDays ?? 90

        switch category.riskLevel {
        case .safe:
            // Safe items: high if past threshold, medium otherwise
            if effectiveAge > threshold { return .high }
            if effectiveAge > threshold / 2 { return .medium }
            return .low
        case .caution:
            // Caution items: need to be significantly stale
            if effectiveAge > threshold * 2 { return .high }
            if effectiveAge > threshold { return .medium }
            return .low
        case .dangerous:
            // Dangerous: only high if very old and large
            if effectiveAge > 365 && size > 1_073_741_824 { return .medium }
            return .low
        }
    }

    /// Enhanced confidence for project-based artifacts (node_modules, target/, .venv).
    /// Uses project activity (recent git commits, source file changes) to determine
    /// if the build artifact is from an active project.
    private func computeConfidenceForProject(
        category: JunkCategory, modDate: Date?, accessDate: Date?,
        size: UInt64, projectLastActive: Date?
    ) -> DeletionConfidence {
        let threshold = category.staleDays ?? 30

        // If we found project activity info, use it
        if let projectDate = projectLastActive {
            let projectDays = Calendar.current.dateComponents([.day], from: projectDate, to: Date()).day ?? 0
            if projectDays > threshold * 3 {
                // Project hasn't been touched in a long time — high confidence
                return .high
            } else if projectDays > threshold {
                return .medium
            } else {
                // Active project — the artifact may be regenerated soon, low confidence
                return .low
            }
        }

        // Fall back to standard confidence
        return computeConfidence(category: category, modDate: modDate, accessDate: accessDate, size: size)
    }

    // MARK: - Project Activity Detection

    /// Check if the parent project directory has recent activity by looking at
    /// sibling files (.git, source files, lock files, etc.)
    private func checkProjectActivity(for index: Int) -> Date? {
        let node = tree.nodes[index]
        guard node.parentIndex >= 0 else { return nil }

        let parentIdx = node.parentIndex
        let fullPath = buildFullPath(for: parentIdx)

        // Check for common activity indicators in the parent directory
        let activityMarkers = [
            "/.git",           // git repo — we can check its mtime
            "/Cargo.lock",     // Rust
            "/package-lock.json", "/yarn.lock", "/pnpm-lock.yaml", // JS
            "/Pipfile.lock", "/poetry.lock",  // Python
        ]

        var mostRecent: Date? = nil

        for marker in activityMarkers {
            let markerPath = fullPath + marker
            if let dates = fileDatesIfExists(for: markerPath) {
                if let mod = dates.mod {
                    if mostRecent == nil || mod > mostRecent! {
                        mostRecent = mod
                    }
                }
            }
        }

        // If no lock files, check .git/FETCH_HEAD or .git/HEAD for recent git activity
        if mostRecent == nil {
            let gitHead = fullPath + "/.git/FETCH_HEAD"
            if let dates = fileDatesIfExists(for: gitHead) {
                mostRecent = dates.mod
            }
        }

        return mostRecent
    }

    // MARK: - Reason Generation

    /// Generate a human-readable reason for why we recommend deletion.
    private func buildReason(category: JunkCategory, modDate: Date?, accessDate: Date?, size: UInt64) -> String? {
        let modDays = modDate.map {
            Calendar.current.dateComponents([.day], from: $0, to: Date()).day ?? 0
        }
        let accessDays = accessDate.map {
            Calendar.current.dateComponents([.day], from: $0, to: Date()).day ?? 0
        }

        // Build reasons based on what we know
        var parts: [String] = []

        if let ad = accessDays, ad > 30 {
            parts.append("not accessed in \(formatDayCount(ad))")
        } else if let md = modDays, md > 14 {
            parts.append("unchanged for \(formatDayCount(md))")
        }

        if size > 10_737_418_240 { // > 10GB
            parts.append("very large (\(ByteFormatter.format(size)))")
        }

        // Describe what happens if deleted — be precise about regenerability
        if category.isCache {
            parts.append("cache — automatically regenerated")
        } else {
            switch category.riskLevel {
            case .safe:
                // Check if it's a build artifact (has staleDays) vs pure cleanup (downloads, trash)
                if category.staleDays != nil {
                    parts.append("build artifact — recreated on next build")
                } else {
                    parts.append("safe to remove — will not be regenerated")
                }
            case .caution:
                parts.append("review before deleting — may not be recoverable")
            case .dangerous:
                parts.append("may contain important data")
            }
        }

        return parts.isEmpty ? nil : parts.joined(separator: ", ").capitalizingFirst
    }

    private func buildProjectReason(category: JunkCategory, modDate: Date?, projectLastActive: Date?) -> String? {
        if let projectDate = projectLastActive {
            let projectDays = Calendar.current.dateComponents([.day], from: projectDate, to: Date()).day ?? 0
            let threshold = category.staleDays ?? 30

            if projectDays > threshold * 3 {
                return "Project inactive for \(formatDayCount(projectDays)) — safe to rebuild"
            } else if projectDays > threshold {
                return "Project idle for \(formatDayCount(projectDays))"
            } else {
                return "Active project — will be regenerated on next build"
            }
        }

        if let mod = modDate {
            let days = Calendar.current.dateComponents([.day], from: mod, to: Date()).day ?? 0
            if days > 90 { return "Build artifacts from \(formatDayCount(days)) ago" }
            if days > 30 { return "Not rebuilt in \(formatDayCount(days))" }
        }

        return category.riskLevel == .safe ? "Regenerable build artifact" : nil
    }

    private func formatDayCount(_ days: Int) -> String {
        if days < 7 { return "\(days) days" }
        if days < 30 { return "\(days / 7) weeks" }
        if days < 365 { return "\(days / 30) months" }
        return "\(days / 365)+ years"
    }

    // MARK: - Sorting

    /// Combined sort score: confidence first, then size (bigger = more impactful).
    private func sortScore(_ item: DetectedJunk, _ category: JunkCategory) -> Double {
        let confidenceMultiplier: Double
        switch item.confidence {
        case .high: confidenceMultiplier = 3.0
        case .medium: confidenceMultiplier = 2.0
        case .low: confidenceMultiplier = 1.0
        }
        // Log-scale size so a 100GB item doesn't completely dominate
        let sizeScore = log2(Double(max(item.size, 1)))
        return confidenceMultiplier * sizeScore
    }

    // MARK: - Tree Helpers

    private func buildContextName(for index: Int) -> String {
        let node = tree.nodes[index]
        guard node.parentIndex >= 0 else { return node.name }

        let parent = tree.nodes[node.parentIndex]
        let rootDepth = tree.nodes[tree.rootIndex].depth
        if parent.depth <= rootDepth + 2 {
            return parent.name
        }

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

    // MARK: - File Metadata

    private struct FileDates {
        let mod: Date?
        let access: Date?
    }

    /// Get both modification and access dates for a path.
    private func fileDates(for path: String) -> FileDates {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path) else {
            return FileDates(mod: nil, access: nil)
        }
        let mod = attrs[.modificationDate] as? Date
        // FileManager doesn't expose atime directly, but we can get it via stat
        let access = accessDate(for: path)
        return FileDates(mod: mod, access: access)
    }

    /// Returns FileDates only if the path exists.
    private func fileDatesIfExists(for path: String) -> FileDates? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        return fileDates(for: path)
    }

    /// Get file access time via POSIX stat — this tells us when the file was last READ,
    /// which is crucial for determining if something is "old but still being used."
    private func accessDate(for path: String) -> Date? {
        var statBuf = stat()
        guard stat(path, &statBuf) == 0 else { return nil }
        // st_atimespec is the last access time
        let seconds = TimeInterval(statBuf.st_atimespec.tv_sec)
        let nanos = TimeInterval(statBuf.st_atimespec.tv_nsec) / 1_000_000_000
        return Date(timeIntervalSince1970: seconds + nanos)
    }

    // MARK: - App Installation Detection

    private func gatherInstalledApps() -> Set<String> {
        var apps = Set<String>()
        let searchPaths = [
            "/Applications",
            NSHomeDirectory() + "/Applications",
            "/System/Applications",
        ]

        for searchPath in searchPaths {
            guard let contents = try? FileManager.default.contentsOfDirectory(atPath: searchPath) else { continue }
            for item in contents {
                if item.hasSuffix(".app") {
                    let appName = (item as NSString).deletingPathExtension
                    apps.insert(appName)
                    apps.insert(appName.lowercased())

                    let plistPath = "\(searchPath)/\(item)/Contents/Info.plist"
                    if let plist = NSDictionary(contentsOfFile: plistPath),
                       let bundleID = plist["CFBundleIdentifier"] as? String {
                        apps.insert(bundleID)
                        apps.insert(bundleID.lowercased())
                        let parts = bundleID.split(separator: ".")
                        if parts.count >= 2 {
                            apps.insert(String(parts.last!).lowercased())
                        }
                    }
                }
            }
        }
        return apps
    }

    private func isAppInstalled(name: String, installedApps: Set<String>) -> Bool {
        // Exact match on name or lowercased name
        if installedApps.contains(name) { return true }
        if installedApps.contains(name.lowercased()) { return true }

        // Bundle ID style: com.company.AppName — check last component
        let parts = name.split(separator: ".")
        if parts.count >= 2 {
            let fullLower = name.lowercased()
            if installedApps.contains(fullLower) { return true }
            // Only match last component if it's specific enough (>= 6 chars)
            let lastPart = String(parts.last!).lowercased()
            if lastPart.count >= 6 && installedApps.contains(lastPart) { return true }
        }

        return false
    }

    private func isCapitalized(_ str: String) -> Bool {
        guard let first = str.first else { return false }
        return first.isUppercase
    }
}

// MARK: - String Extension

private extension String {
    var capitalizingFirst: String {
        guard let first = self.first else { return self }
        return first.uppercased() + self.dropFirst()
    }
}
