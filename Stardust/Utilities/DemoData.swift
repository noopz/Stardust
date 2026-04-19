import Foundation
import AppKit

/// Generates fake but realistic data for taking screenshots without revealing
/// personal filesystem info. Activated by passing `--demo` launch argument.
enum DemoData {

    // MARK: - Public API

    /// Populate the given AppState with a completed fake scan.
    @MainActor
    static func populate(_ appState: AppState) {
        let root = URL(fileURLWithPath: "/Users/alex")
        appState.currentScanRoot = root
        appState.tree = buildTree()
        appState.metricsSnapshot = buildMetrics()
        appState.scanStatus = .completed
        appState.selectedTab = .folders
        appState.focusedNodeIndex = 0
    }

    /// Fake volume list for the sidebar.
    static func volumes() -> [VolumeInfo] {
        [
            VolumeInfo(
                id: URL(fileURLWithPath: "/"),
                name: "Macintosh HD",
                totalSize: 1_000_000_000_000,   // 1 TB
                freeSize:    287_000_000_000,    // 287 GB free
                icon: NSImage(systemSymbolName: "internaldrive.fill", accessibilityDescription: nil)!
            ),
            VolumeInfo(
                id: URL(fileURLWithPath: "/Volumes/Projects"),
                name: "Projects",
                totalSize: 2_000_000_000_000,   // 2 TB
                freeSize:  1_450_000_000_000,
                icon: NSImage(systemSymbolName: "externaldrive.fill", accessibilityDescription: nil)!
            ),
        ]
    }

    // MARK: - Tree Builder

    /// Build a realistic macOS home directory tree. The structure matches
    /// what JunkDetector looks for so detection works on the fake data too.
    private static func buildTree() -> FileTree {
        var b = TreeBuilder()

        // Root: /Users/alex
        let root = b.addDir("alex", parent: -1, depth: 0)

        // ── Top-level directories
        let desktop   = b.addDir("Desktop", parent: root, depth: 1)
        let documents = b.addDir("Documents", parent: root, depth: 1)
        let downloads = b.addDir("Downloads", parent: root, depth: 1)
        let library   = b.addDir("Library", parent: root, depth: 1)
        let movies    = b.addDir("Movies", parent: root, depth: 1)
        let music     = b.addDir("Music", parent: root, depth: 1)
        let pictures  = b.addDir("Pictures", parent: root, depth: 1)
        let projects  = b.addDir("Projects", parent: root, depth: 1)
        let dotCargo  = b.addDir(".cargo", parent: root, depth: 1)
        let dotNpm    = b.addDir(".npm", parent: root, depth: 1)
        let dotTrash  = b.addDir(".Trash", parent: root, depth: 1)
        b.setChildren(root, start: desktop, count: 11)

        // ── Desktop
        let _ = b.addFile("Q3 Roadmap.pdf", parent: desktop, depth: 2, size: 2_400_000)
        let _ = b.addFile("Architecture Diagram.sketch", parent: desktop, depth: 2, size: 18_500_000)
        let _ = b.addFile("Meeting Notes.md", parent: desktop, depth: 2, size: 45_000)
        let _ = b.addFile("budget-2026.xlsx", parent: desktop, depth: 2, size: 890_000)
        b.setChildren(desktop, start: desktop + 1, count: 4)

        // ── Documents
        let docWork = b.addDir("Work", parent: documents, depth: 2)
        let docPersonal = b.addDir("Personal", parent: documents, depth: 2)
        b.setChildren(documents, start: docWork, count: 2)
        b.fillDir(docWork, depth: 3, files: [
            ("Project Proposal.docx", 1_200_000),
            ("API Spec v3.pdf", 4_800_000),
            ("Sprint Retro.md", 32_000),
        ])
        b.fillDir(docPersonal, depth: 3, files: [
            ("Tax Return 2025.pdf", 3_200_000),
            ("Lease Agreement.pdf", 1_100_000),
        ])

        // ── Downloads (includes stale installers for detection)
        let dlOldInstaller = b.addFile("Xcode_16.2.dmg", parent: downloads, depth: 2, size: 8_200_000_000,
                                        daysOld: 120)
        let _ = b.addFile("Docker.dmg", parent: downloads, depth: 2, size: 640_000_000, daysOld: 90)
        let _ = b.addFile("figma-font-helper.pkg", parent: downloads, depth: 2, size: 12_000_000, daysOld: 200)
        let _ = b.addFile("Slack-4.38.dmg", parent: downloads, depth: 2, size: 180_000_000, daysOld: 60)
        let _ = b.addFile("project-assets.zip", parent: downloads, depth: 2, size: 340_000_000, daysOld: 75)
        let _ = b.addFile("conference-talk.mp4", parent: downloads, depth: 2, size: 1_800_000_000, daysOld: 45)
        let _ = b.addFile("screenshot-2026-01.png", parent: downloads, depth: 2, size: 4_500_000, daysOld: 10)
        b.setChildren(downloads, start: dlOldInstaller, count: 7)

        // ── Library
        let libDev     = b.addDir("Developer", parent: library, depth: 2)
        let libCaches  = b.addDir("Caches", parent: library, depth: 2)
        let libAppSup  = b.addDir("Application Support", parent: library, depth: 2)
        let libLogs    = b.addDir("Logs", parent: library, depth: 2)
        let libContain = b.addDir("Containers", parent: library, depth: 2)
        b.setChildren(library, start: libDev, count: 5)

        // ── Library/Developer (Xcode)
        let devXcode = b.addDir("Xcode", parent: libDev, depth: 3)
        let devCoreSim = b.addDir("CoreSimulator", parent: libDev, depth: 3)
        b.setChildren(libDev, start: devXcode, count: 2)

        // Xcode subitems
        let xcDerived = b.addDir("DerivedData", parent: devXcode, depth: 4)
        let xcArchives = b.addDir("Archives", parent: devXcode, depth: 4)
        let xcDeviceSupport = b.addDir("iOS DeviceSupport", parent: devXcode, depth: 4)
        b.setChildren(devXcode, start: xcDerived, count: 3)

        // DerivedData projects
        b.fillDir(xcDerived, depth: 5, dirs: [
            ("Stardust-eznybq", 890_000_000),
            ("WeatherApp-akmxyz", 1_200_000_000),
            ("MyFramework-bcdefg", 2_400_000_000),
            ("SwiftUILab-hijklm", 680_000_000),
            ("NetworkKit-nopqrs", 1_500_000_000),
            ("ARExplorer-tuvwxy", 3_100_000_000),
            ("ChatApp-zabcde", 920_000_000),
            ("DataViz-fghijk", 1_800_000_000),
            ("CoreMLDemo-lmnopq", 2_200_000_000),
        ])

        // Archives
        b.fillDir(xcArchives, depth: 5, dirs: [
            ("2025-09-15", 4_500_000_000),
            ("2025-11-20", 3_800_000_000),
            ("2026-01-08", 5_200_000_000),
            ("2026-03-22", 2_900_000_000),
        ])

        // iOS Device Support
        b.fillDir(xcDeviceSupport, depth: 5, dirs: [
            ("17.0 (21A329)", 3_200_000_000),
            ("17.2 (21C62)", 3_400_000_000),
            ("17.4 (21E219)", 3_100_000_000),
            ("18.0 (22A3354)", 3_600_000_000),
            ("18.2 (22C152)", 3_500_000_000),
        ])

        // CoreSimulator
        b.fillDir(devCoreSim, depth: 4, dirs: [
            ("Devices", 18_000_000_000),
            ("Caches", 4_200_000_000),
            ("Runtime Disk Images", 8_500_000_000),
        ])

        // ── Library/Caches
        let cacheDtXcode    = b.addDir("com.apple.dt.Xcode", parent: libCaches, depth: 3)
        let cacheChrome     = b.addDir("Google", parent: libCaches, depth: 3)
        let cacheHomebrew   = b.addDir("Homebrew", parent: libCaches, depth: 3)
        let cacheSpotify    = b.addDir("com.spotify.client", parent: libCaches, depth: 3)
        let cacheSlack      = b.addDir("com.tinyspeck.slackmacgap", parent: libCaches, depth: 3)
        let cacheSafari     = b.addDir("com.apple.Safari", parent: libCaches, depth: 3)
        let cacheJetBrains  = b.addDir("JetBrains", parent: libCaches, depth: 3)
        let cachePip        = b.addDir("pip", parent: libCaches, depth: 3)
        b.setChildren(libCaches, start: cacheDtXcode, count: 8)
        b.setSize(cacheDtXcode, 4_800_000_000)
        b.setSize(cacheChrome, 2_100_000_000)
        b.setSize(cacheHomebrew, 3_600_000_000)
        b.setSize(cacheSpotify, 1_800_000_000)
        b.setSize(cacheSlack, 920_000_000)
        b.setSize(cacheSafari, 1_400_000_000)
        b.setSize(cacheJetBrains, 2_800_000_000)
        b.setSize(cachePip, 1_100_000_000)

        // ── Library/Application Support
        let asCode    = b.addDir("Code", parent: libAppSup, depth: 3)
        let asDocker  = b.addDir("com.docker.docker", parent: libAppSup, depth: 3)
        let asSlack   = b.addDir("Slack", parent: libAppSup, depth: 3)
        let asDiscord = b.addDir("discord", parent: libAppSup, depth: 3)
        let asNotion  = b.addDir("Notion", parent: libAppSup, depth: 3)
        let asObsidian = b.addDir("obsidian", parent: libAppSup, depth: 3)
        let asMobileSync = b.addDir("MobileSync", parent: libAppSup, depth: 3)
        b.setChildren(libAppSup, start: asCode, count: 7)
        b.setSize(asCode, 3_200_000_000)
        b.setSize(asDocker, 28_000_000_000)
        b.setSize(asSlack, 1_400_000_000)
        b.setSize(asDiscord, 780_000_000)
        b.setSize(asNotion, 620_000_000)
        b.setSize(asObsidian, 340_000_000)
        b.setSize(asMobileSync, 45_000_000_000)

        // ── Library/Logs
        b.setSize(libLogs, 2_800_000_000)

        // ── Library/Containers
        b.setSize(libContain, 8_500_000_000)

        // ── Movies
        let _ = b.addFile("Vacation 2025.mov", parent: movies, depth: 2, size: 12_400_000_000)
        let _ = b.addFile("Screen Recording.mov", parent: movies, depth: 2, size: 3_200_000_000)
        let _ = b.addFile("Tutorial Export.mp4", parent: movies, depth: 2, size: 5_800_000_000)
        b.setChildren(movies, start: movies + 1, count: 3)

        // ── Music
        b.setSize(music, 8_200_000_000)

        // ── Pictures
        let picPhotos = b.addDir("Photos Library.photoslibrary", parent: pictures, depth: 2)
        let _ = b.addFile("Screenshot 2026-04-01.png", parent: pictures, depth: 2, size: 5_200_000)
        b.setChildren(pictures, start: picPhotos, count: 2)
        b.setSize(picPhotos, 42_000_000_000)

        // ── Projects (code repos with node_modules, target/, .venv)
        let prjWeather  = b.addDir("weather-app", parent: projects, depth: 2)
        let prjBlog     = b.addDir("personal-blog", parent: projects, depth: 2)
        let prjApi      = b.addDir("api-service", parent: projects, depth: 2)
        let prjMl       = b.addDir("ml-pipeline", parent: projects, depth: 2)
        let prjRust     = b.addDir("image-tool", parent: projects, depth: 2)
        let prjIos      = b.addDir("fitness-tracker", parent: projects, depth: 2)
        b.setChildren(projects, start: prjWeather, count: 6)

        // weather-app (JS project with node_modules)
        let waNm = b.addDir("node_modules", parent: prjWeather, depth: 3)
        let _ = b.addFile("package.json", parent: prjWeather, depth: 3, size: 2_400)
        let waNext = b.addDir(".next", parent: prjWeather, depth: 3)
        b.setChildren(prjWeather, start: waNm, count: 3)
        b.setSize(waNm, 420_000_000)
        b.setSize(waNext, 180_000_000)

        // personal-blog (JS)
        let blNm = b.addDir("node_modules", parent: prjBlog, depth: 3)
        let _ = b.addFile("package.json", parent: prjBlog, depth: 3, size: 1_800)
        b.setChildren(prjBlog, start: blNm, count: 2)
        b.setSize(blNm, 380_000_000)

        // api-service (JS)
        let apiNm = b.addDir("node_modules", parent: prjApi, depth: 3)
        let _ = b.addFile("package.json", parent: prjApi, depth: 3, size: 3_100)
        b.setChildren(prjApi, start: apiNm, count: 2)
        b.setSize(apiNm, 510_000_000)

        // ml-pipeline (Python with .venv)
        let mlVenv = b.addDir(".venv", parent: prjMl, depth: 3)
        let _ = b.addFile("requirements.txt", parent: prjMl, depth: 3, size: 1_200)
        b.setChildren(prjMl, start: mlVenv, count: 2)
        b.setSize(mlVenv, 2_800_000_000)

        // image-tool (Rust with target/)
        let rustTarget = b.addDir("target", parent: prjRust, depth: 3)
        let rustMarker = b.addFile(".rustc_info.json", parent: rustTarget, depth: 4, size: 500)
        let _ = b.addFile("Cargo.toml", parent: prjRust, depth: 3, size: 800)
        b.setChildren(prjRust, start: rustTarget, count: 2)
        b.setChildren(rustTarget, start: rustMarker, count: 1)
        b.setSize(rustTarget, 4_200_000_000)

        // fitness-tracker (iOS — built via Xcode, small local files)
        let _ = b.addFile("FitnessTracker.xcodeproj", parent: prjIos, depth: 3, size: 24_000)
        let _ = b.addDir("Sources", parent: prjIos, depth: 3)
        b.setChildren(prjIos, start: prjIos + 1, count: 2)
        b.setSize(prjIos + 2, 12_000_000) // Sources

        // ── .cargo
        let cargoRegistry = b.addDir("registry", parent: dotCargo, depth: 2)
        let cargoGit = b.addDir("git", parent: dotCargo, depth: 2)
        b.setChildren(dotCargo, start: cargoRegistry, count: 2)
        b.setSize(cargoRegistry, 3_800_000_000)
        b.setSize(cargoGit, 1_200_000_000)

        // ── .npm/_cacache
        let npmCacache = b.addDir("_cacache", parent: dotNpm, depth: 2)
        b.setChildren(dotNpm, start: npmCacache, count: 1)
        b.setSize(npmCacache, 2_600_000_000)

        // ── .Trash
        let _ = b.addFile("old-project.tar.gz", parent: dotTrash, depth: 2, size: 450_000_000)
        let _ = b.addFile("backup-jan.zip", parent: dotTrash, depth: 2, size: 1_200_000_000)
        b.setChildren(dotTrash, start: dotTrash + 1, count: 2)

        // Propagate sizes up and build lookups
        b.propagateSizes()
        var tree = b.tree
        tree.buildAllLookups()
        return tree
    }

    // MARK: - Metrics

    private static func buildMetrics() -> MetricsSnapshot {
        MetricsSnapshot(
            filesScanned: 1_847_293,
            directoriesScanned: 142_850,
            bytesAccountedFor: 713_000_000_000,
            permissionErrors: 47,
            elapsed: .seconds(3) + .milliseconds(280),
            phaseElapsed: [
                .scan: .seconds(2) + .milliseconds(810),
                .treeBuild: .milliseconds(380),
                .layoutComputation: .milliseconds(65),
                .render: .milliseconds(25),
            ],
            subPhaseElapsed: [
                .dirListing: .seconds(1) + .milliseconds(420),
                .attrFetch: .milliseconds(980),
                .treeOps: .milliseconds(290),
                .sizePropagation: .milliseconds(120),
            ]
        )
    }
}

// MARK: - Tree Builder Helper

/// Convenience wrapper that makes building a fake flat-array tree less painful.
private struct TreeBuilder {
    var tree = FileTree()
    private var fileDates: [Int: Date] = [:]

    @discardableResult
    mutating func addDir(_ name: String, parent: Int, depth: Int) -> Int {
        tree.addNode(FileNode(name: name, isDirectory: true, parentIndex: parent, depth: depth))
    }

    @discardableResult
    mutating func addFile(_ name: String, parent: Int, depth: Int, size: UInt64,
                          daysOld: Int = 0) -> Int {
        let idx = tree.addNode(FileNode(name: name, size: size, allocSize: size,
                                         isDirectory: false, parentIndex: parent, depth: depth))
        if daysOld > 0 {
            fileDates[idx] = Date().addingTimeInterval(Double(-daysOld) * 86400)
        }
        return idx
    }

    /// Set size on a directory node (leaf dir with known total).
    mutating func setSize(_ index: Int, _ size: UInt64) {
        tree.setSize(size, of: index)
    }

    mutating func setChildren(_ parent: Int, start: Int, count: Int) {
        tree.setChildren(of: parent, start: start, count: count)
    }

    /// Quick helper: add N child files to a directory.
    mutating func fillDir(_ parent: Int, depth: Int, files: [(String, UInt64)]) {
        let start = tree.nodeCount
        for (name, size) in files {
            addFile(name, parent: parent, depth: depth, size: size)
        }
        tree.setChildren(of: parent, start: start, count: files.count)
    }

    /// Quick helper: add N child directories to a directory.
    mutating func fillDir(_ parent: Int, depth: Int, dirs: [(String, UInt64)]) {
        let start = tree.nodeCount
        for (name, size) in dirs {
            let idx = addDir(name, parent: parent, depth: depth)
            tree.setSize(size, of: idx)
        }
        tree.setChildren(of: parent, start: start, count: dirs.count)
    }

    /// Walk the tree bottom-up and sum child sizes into parents.
    mutating func propagateSizes() {
        // Process in reverse order (children before parents in flat array)
        for i in stride(from: tree.nodeCount - 1, through: 0, by: -1) {
            let node = tree.nodes[i]
            if node.parentIndex >= 0 && node.size > 0 {
                tree.addSize(node.size, to: node.parentIndex)
            }
        }
    }
}
