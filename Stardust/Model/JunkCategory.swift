import Foundation

/// How a junk category is detected in the scanned tree.
enum DetectionStrategy: Sendable {
    /// Match against known absolute paths (expanded from ~).
    case fixedPaths([String])
    /// Walk the scanned tree for directories matching a name.
    case pattern(nameMatch: String, maxDepth: Int)
    /// Walk the tree for directories matching name + containing a marker child.
    case patternWithMarker(nameMatch: String, markerChild: String, maxDepth: Int)
    /// Find files by extension pattern anywhere in the tree (e.g. ".dmg", ".pkg").
    case extensionMatch(extensions: [String], minSize: UInt64, olderThanDays: Int?)
    /// Detect ~/Library data for apps that are no longer installed in /Applications.
    case orphanedAppData
    /// Find large files in specific directories matching age criteria.
    case staleDownloads(directories: [String], extensions: [String], olderThanDays: Int)
    /// Find true duplicate files (identical content) above a minimum size.
    case duplicates(minSize: UInt64)
}

/// Confidence that deleting this item is safe and beneficial.
/// Comparable: .low < .medium < .high so that higher confidence sorts greater.
enum DeletionConfidence: Comparable, Sendable {
    case low         // Maybe safe: recently touched or unclear purpose
    case medium      // Probably safe: stale build artifacts, old downloads
    case high        // Definitely safe: pure cache, very old, regenerable

    var label: String {
        switch self {
        case .high: "Recommended"
        case .medium: "Likely Safe"
        case .low: "Review"
        }
    }

    var sortOrder: Int {
        switch self {
        case .high: 0
        case .medium: 1
        case .low: 2
        }
    }
}

/// A single detected instance of reclaimable space.
struct DetectedJunk: Identifiable, Sendable {
    let id: Int              // node index in tree
    let name: String         // context name (project name, app name, etc.)
    let size: UInt64
    let path: String         // full filesystem path
    let modDate: Date?       // last modification (for staleness)
    let accessDate: Date?    // last access — distinguishes "old but read" from "abandoned"
    let confidence: DeletionConfidence
    let reason: String?      // why we recommend deletion (shown to user)
    let isDirectory: Bool    // directory vs file — affects icon and context
    let fileCount: Int       // number of files inside (directories only)

    init(id: Int, name: String, size: UInt64, path: String,
         modDate: Date?, accessDate: Date? = nil,
         confidence: DeletionConfidence = .medium, reason: String? = nil,
         isDirectory: Bool = true, fileCount: Int = 0) {
        self.id = id
        self.name = name
        self.size = size
        self.path = path
        self.modDate = modDate
        self.accessDate = accessDate
        self.confidence = confidence
        self.reason = reason
        self.isDirectory = isDirectory
        self.fileCount = fileCount
    }

    /// How long ago this was last modified.
    var staleness: String? {
        guard let date = modDate else { return nil }
        return Self.formatAge(date)
    }

    /// How long since last access (read).
    var lastAccessed: String? {
        guard let date = accessDate else { return nil }
        return Self.formatAge(date)
    }

    var isStale: Bool {
        guard let date = modDate else { return false }
        let days = Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
        return days > 90
    }

    /// Days since last modification.
    var ageDays: Int {
        guard let date = modDate else { return 0 }
        return Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
    }

    /// Days since last access.
    var accessAgeDays: Int {
        guard let date = accessDate else { return ageDays }
        return Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
    }

    private static func formatAge(_ date: Date) -> String {
        let days = Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
        if days < 1 { return "today" }
        if days < 7 { return "\(days)d ago" }
        if days < 30 { return "\(days / 7)w ago" }
        if days < 365 { return "\(days / 30)mo ago" }
        return "\(days / 365)y ago"
    }
}

struct JunkCategory: Identifiable, Sendable {
    let id: String
    let name: String
    let icon: String
    let description: String
    let strategy: DetectionStrategy
    let riskLevel: RiskLevel
    /// Days of inactivity before we consider this "stale" and boost confidence.
    /// nil means always safe regardless of age (pure caches).
    let staleDays: Int?
    /// True if contents are automatically regenerated (caches, build artifacts).
    /// False for downloads, archives, user data that won't come back.
    let isCache: Bool
    /// Process names to check via `pgrep`. If any are running, confidence is
    /// capped at `.low` and a warning is shown — prevents trashing files
    /// actively in use by a running process.
    let activeProcessNames: [String]

    init(id: String, name: String, icon: String, description: String,
         strategy: DetectionStrategy, riskLevel: RiskLevel, staleDays: Int? = nil,
         isCache: Bool = true, activeProcessNames: [String] = []) {
        self.id = id
        self.name = name
        self.icon = icon
        self.description = description
        self.strategy = strategy
        self.riskLevel = riskLevel
        self.staleDays = staleDays
        self.isCache = isCache
        self.activeProcessNames = activeProcessNames
    }

    enum RiskLevel: Sendable {
        case safe           // Caches, build artifacts — always regenerable
        case caution        // Data that might still be needed
        case dangerous      // User data that may not be recoverable
    }

    var warningMessage: String? {
        switch riskLevel {
        case .safe: return nil
        case .caution:
            switch id {
            case "docker": return "This includes Docker images, containers, and volumes"
            case "simulators": return "This includes all iOS Simulator runtimes and data"
            case "android_avd": return "This includes Android emulator disk images"
            case "steam_games": return "This will remove downloaded game files"
            case "vm_images": return "This includes virtual machine disk images"
            case "old_ios_backups": return "Backups cannot be restored once deleted"
            case "orphaned_app_data": return "Some data may belong to CLI tools or services"
            case "zoom_recordings": return "Local recordings will be permanently lost"
            default: return "Review contents before deleting"
            }
        case .dangerous: return "This data may not be recoverable"
        }
    }
}

// MARK: - All Categories

enum JunkCategories {
    static func all() -> [JunkCategory] {
        let home = NSHomeDirectory()
        return [

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Duplicate Files
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "duplicate_files",
                name: "Duplicate Files",
                icon: "doc.on.doc.fill",
                description: "Identical file copies wasting disk space — keeps the oldest, surfaces the rest",
                strategy: .duplicates(minSize: 1_048_576), // 1MB minimum
                riskLevel: .safe,
                isCache: false
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Xcode & Apple Development
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "derived_data",
                name: "Xcode Derived Data",
                icon: "hammer.fill",
                description: "Build artifacts, indexes, and logs from Xcode projects",
                strategy: .fixedPaths(["\(home)/Library/Developer/Xcode/DerivedData"]),
                riskLevel: .safe,
                activeProcessNames: ["Xcode", "xcodebuild", "ibtoold", "SwiftCompile"]
            ),
            JunkCategory(
                id: "xcode_archives",
                name: "Xcode Archives",
                icon: "archivebox.fill",
                description: "Old archived builds (.xcarchive) — keep only recent releases",
                strategy: .fixedPaths(["\(home)/Library/Developer/Xcode/Archives"]),
                riskLevel: .safe,
                isCache: false
            ),
            JunkCategory(
                id: "ios_device_support",
                name: "iOS Device Support",
                icon: "iphone",
                description: "Debug symbols for previously-connected iOS/watchOS devices",
                strategy: .fixedPaths([
                    "\(home)/Library/Developer/Xcode/iOS DeviceSupport",
                    "\(home)/Library/Developer/Xcode/watchOS DeviceSupport",
                    "\(home)/Library/Developer/Xcode/tvOS DeviceSupport",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "simulators",
                name: "iOS Simulators",
                icon: "ipad.landscape",
                description: "Simulator runtimes, app data, and caches",
                strategy: .fixedPaths(["\(home)/Library/Developer/CoreSimulator"]),
                riskLevel: .caution,
                staleDays: 90
            ),
            JunkCategory(
                id: "xcode_caches",
                name: "Xcode Caches",
                icon: "xmark.bin.fill",
                description: "Build caches, precompiled headers, index stores",
                strategy: .fixedPaths([
                    "\(home)/Library/Caches/com.apple.dt.Xcode",
                    "\(home)/Library/Developer/Xcode/Products",
                    "\(home)/Library/Developer/Xcode/UserData/IB Support",
                ]),
                riskLevel: .safe,
                activeProcessNames: ["Xcode", "xcodebuild"]
            ),
            JunkCategory(
                id: "swift_pm_cache",
                name: "Swift Package Cache",
                icon: "shippingbox.fill",
                description: "Swift Package Manager resolved dependencies and artifacts",
                strategy: .fixedPaths([
                    "\(home)/Library/Caches/org.swift.swiftpm",
                    "\(home)/Library/org.swift.swiftpm",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "playground_data",
                name: "Xcode Playgrounds",
                icon: "play.square.fill",
                description: "Swift Playground cached builds and execution data",
                strategy: .fixedPaths([
                    "\(home)/Library/Developer/XCPGDevices",
                    "\(home)/Library/Developer/Xcode/UserData/Playgrounds",
                ]),
                riskLevel: .safe
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: JavaScript / Web
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "node_modules",
                name: "node_modules",
                icon: "cube.fill",
                description: "npm/yarn/pnpm dependency folders — recreated by npm/yarn install",
                strategy: .pattern(nameMatch: "node_modules", maxDepth: 6),
                riskLevel: .safe,
                staleDays: 30,
                isCache: false
            ),
            JunkCategory(
                id: "npm_cache",
                name: "npm / Yarn / pnpm Cache",
                icon: "shippingbox",
                description: "Global package manager download caches",
                strategy: .fixedPaths([
                    "\(home)/.npm/_cacache",
                    "\(home)/Library/Caches/Yarn",
                    "\(home)/Library/pnpm-store",
                    "\(home)/.pnpm-store",
                    "\(home)/.yarn/cache",
                    "\(home)/.cache/yarn",
                ]),
                riskLevel: .safe,
                activeProcessNames: ["node", "npm", "yarn", "pnpm", "npx"]
            ),
            JunkCategory(
                id: "next_cache",
                name: "Next.js / Nuxt / Vite Build Output",
                icon: "bolt.fill",
                description: ".next, .nuxt, and dist build output — recreated by next build",
                strategy: .pattern(nameMatch: ".next", maxDepth: 5),
                riskLevel: .safe,
                isCache: false
            ),
            JunkCategory(
                id: "webpack_cache",
                name: "Webpack / Turbopack Build Cache",
                icon: "arrow.triangle.merge",
                description: "Persistent build caches — recreated on next build",
                strategy: .patternWithMarker(nameMatch: ".cache", markerChild: "webpack", maxDepth: 5),
                riskLevel: .safe,
                isCache: false
            ),
            JunkCategory(
                id: "bun_cache",
                name: "Bun Cache",
                icon: "hare.fill",
                description: "Bun package manager and runtime cache",
                strategy: .fixedPaths([
                    "\(home)/.bun/install/cache",
                    "\(home)/Library/Caches/bun",
                ]),
                riskLevel: .safe,
                activeProcessNames: ["bun"]
            ),
            JunkCategory(
                id: "deno_cache",
                name: "Deno Cache",
                icon: "cube",
                description: "Deno downloaded dependencies and compiled modules",
                strategy: .fixedPaths([
                    "\(home)/Library/Caches/deno",
                    "\(home)/.deno",
                ]),
                riskLevel: .safe,
                activeProcessNames: ["deno"]
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Rust
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "rust_target",
                name: "Rust Build Dirs (target/)",
                icon: "gearshape.2.fill",
                description: "Compiled Rust build artifacts — recreated by cargo build",
                strategy: .patternWithMarker(nameMatch: "target", markerChild: ".rustc_info.json", maxDepth: 5),
                riskLevel: .safe,
                staleDays: 14,
                isCache: false
            ),
            JunkCategory(
                id: "cargo_cache",
                name: "Cargo Registry Cache",
                icon: "gearshape.fill",
                description: "Downloaded crate sources, git checkouts, build cache",
                strategy: .fixedPaths([
                    "\(home)/.cargo/registry",
                    "\(home)/.cargo/git",
                ]),
                riskLevel: .safe,
                activeProcessNames: ["cargo", "rustc"]
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Python
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "python_venv",
                name: "Python Virtual Envs",
                icon: "terminal.fill",
                description: ".venv directories — recreated by pip install -r requirements.txt",
                strategy: .pattern(nameMatch: ".venv", maxDepth: 4),
                riskLevel: .safe,
                staleDays: 30,
                isCache: false
            ),
            JunkCategory(
                id: "pip_cache",
                name: "pip Cache",
                icon: "terminal",
                description: "Cached Python package wheels and downloads",
                strategy: .fixedPaths([
                    "\(home)/.cache/pip",
                    "\(home)/Library/Caches/pip",
                ]),
                riskLevel: .safe,
                activeProcessNames: ["pip", "pip3", "python", "python3"]
            ),
            JunkCategory(
                id: "conda",
                name: "Conda Environments",
                icon: "leaf.fill",
                description: "Conda/Miniconda/Anaconda packages — recreated by conda install",
                strategy: .fixedPaths([
                    "\(home)/miniconda3/pkgs",
                    "\(home)/anaconda3/pkgs",
                    "\(home)/.conda/pkgs",
                    "\(home)/miniconda3/envs",
                    "\(home)/anaconda3/envs",
                    "\(home)/miniforge3/pkgs",
                    "\(home)/mambaforge/pkgs",
                ]),
                riskLevel: .safe,
                isCache: false
            ),
            JunkCategory(
                id: "pycache",
                name: "Python __pycache__",
                icon: "doc.zipper",
                description: "Compiled .pyc bytecode files — regenerated on next import",
                strategy: .pattern(nameMatch: "__pycache__", maxDepth: 10),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "poetry_cache",
                name: "Poetry Cache",
                icon: "book.fill",
                description: "Poetry virtual environments and downloaded packages",
                strategy: .fixedPaths([
                    "\(home)/Library/Caches/pypoetry",
                    "\(home)/.cache/pypoetry",
                ]),
                riskLevel: .safe
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Go
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "go_cache",
                name: "Go Module & Build Cache",
                icon: "arrow.triangle.branch",
                description: "Go module downloads, build artifacts, and test cache",
                strategy: .fixedPaths([
                    "\(home)/go/pkg/mod",
                    "\(home)/Library/Caches/go-build",
                    "\(home)/.cache/go-build",
                ]),
                riskLevel: .safe,
                activeProcessNames: ["go", "gopls"]
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Java / Android / JVM
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "gradle_cache",
                name: "Gradle Build Cache",
                icon: "square.stack.3d.up.fill",
                description: "Build artifacts and wrapper distributions — recreated by gradle build",
                strategy: .fixedPaths([
                    "\(home)/.gradle/caches",
                    "\(home)/.gradle/wrapper/dists",
                    "\(home)/.gradle/daemon",
                ]),
                riskLevel: .safe,
                isCache: false,
                activeProcessNames: ["gradle", "gradlew", "java"]
            ),
            JunkCategory(
                id: "maven_cache",
                name: "Maven Repository",
                icon: "square.stack.3d.up",
                description: "Local Maven dependency cache (.m2)",
                strategy: .fixedPaths(["\(home)/.m2/repository"]),
                riskLevel: .safe,
                activeProcessNames: ["mvn", "java"]
            ),
            JunkCategory(
                id: "android_avd",
                name: "Android Emulators",
                icon: "apps.iphone",
                description: "Android Virtual Device disk images and snapshots — must be recreated manually",
                strategy: .fixedPaths(["\(home)/.android/avd"]),
                riskLevel: .caution,
                isCache: false
            ),
            JunkCategory(
                id: "android_sdk_cache",
                name: "Android SDK Cache",
                icon: "sdcard.fill",
                description: "Android SDK system images, build tools, and cached downloads",
                strategy: .fixedPaths([
                    "\(home)/Library/Android/sdk/system-images",
                    "\(home)/.android/cache",
                ]),
                riskLevel: .safe
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: C/C++ & Systems
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "cmake_build",
                name: "CMake Build Dirs",
                icon: "wrench.and.screwdriver.fill",
                description: "CMake build output — recreated by cmake and make/ninja",
                strategy: .patternWithMarker(nameMatch: "build", markerChild: "CMakeCache.txt", maxDepth: 4),
                riskLevel: .safe,
                isCache: false
            ),
            JunkCategory(
                id: "ccache",
                name: "ccache / sccache",
                icon: "memorychip.fill",
                description: "Compiler cache for C/C++/Rust — regenerated on rebuild",
                strategy: .fixedPaths([
                    "\(home)/.ccache",
                    "\(home)/Library/Caches/Mozilla.sccache",
                    "\(home)/.cache/sccache",
                ]),
                riskLevel: .safe
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Ruby & PHP
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "ruby_gems",
                name: "Ruby Gems Cache",
                icon: "diamond.fill",
                description: "Cached gem downloads and bundled vendor directories",
                strategy: .fixedPaths([
                    "\(home)/.gem",
                    "\(home)/.bundle/cache",
                    "\(home)/Library/Caches/Bundler",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "composer_cache",
                name: "Composer (PHP) Cache",
                icon: "music.note",
                description: "PHP Composer downloaded packages and metadata",
                strategy: .fixedPaths([
                    "\(home)/.composer/cache",
                    "\(home)/Library/Caches/composer",
                ]),
                riskLevel: .safe
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Package Managers & Build Tools
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "homebrew_cache",
                name: "Homebrew Cache",
                icon: "mug.fill",
                description: "Downloaded formula tarballs and bottle archives",
                strategy: .fixedPaths([
                    "\(home)/Library/Caches/Homebrew",
                ]),
                riskLevel: .safe,
                activeProcessNames: ["brew"]
            ),
            JunkCategory(
                id: "cocoapods_cache",
                name: "CocoaPods Cache",
                icon: "shippingbox.fill",
                description: "Cached pod spec repos and downloaded pods",
                strategy: .fixedPaths([
                    "\(home)/Library/Caches/CocoaPods",
                    "\(home)/.cocoapods",
                ]),
                riskLevel: .safe,
                activeProcessNames: ["pod"]
            ),
            JunkCategory(
                id: "carthage",
                name: "Carthage Build Artifacts",
                icon: "cart.fill",
                description: "Carthage build output — recreated by carthage bootstrap",
                strategy: .pattern(nameMatch: "Carthage", maxDepth: 3),
                riskLevel: .safe,
                isCache: false
            ),
            JunkCategory(
                id: "bazel_cache",
                name: "Bazel Cache",
                icon: "building.columns.fill",
                description: "Bazel build outputs and remote cache",
                strategy: .fixedPaths([
                    "\(home)/.cache/bazel",
                    "\(home)/.cache/bazelisk",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "nix_cache",
                name: "Nix Store GC Roots",
                icon: "snowflake",
                description: "Nix package manager old generations and cached downloads",
                strategy: .fixedPaths([
                    "\(home)/.cache/nix",
                    "/nix/var/nix/gcroots",
                ]),
                riskLevel: .safe
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Containers & VMs
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "docker",
                name: "Docker Data",
                icon: "shippingbox.and.arrow.backward.fill",
                description: "Docker images, containers, volumes — must be rebuilt/pulled manually",
                strategy: .fixedPaths([
                    "\(home)/Library/Containers/com.docker.docker/Data",
                    "\(home)/.docker/buildx",
                ]),
                riskLevel: .caution,
                staleDays: 60,
                isCache: false,
                activeProcessNames: ["Docker", "docker", "com.docker.backend"]
            ),
            JunkCategory(
                id: "colima",
                name: "Colima / Lima VMs",
                icon: "server.rack",
                description: "Container runtime disk images — must be recreated manually",
                strategy: .fixedPaths([
                    "\(home)/.colima",
                    "\(home)/.lima",
                ]),
                riskLevel: .caution,
                isCache: false
            ),
            JunkCategory(
                id: "vm_images",
                name: "Virtual Machines",
                icon: "desktopcomputer",
                description: "Parallels, UTM, and VMware VM disk images",
                strategy: .fixedPaths([
                    "\(home)/Parallels",
                    "\(home)/Library/Containers/com.utmapp.UTM/Data/Documents",
                    "\(home)/Virtual Machines.localized",
                ]),
                riskLevel: .caution,
                isCache: false
            ),
            JunkCategory(
                id: "podman",
                name: "Podman Machine",
                icon: "cube.box.fill",
                description: "Podman machine images and container storage — must be recreated manually",
                strategy: .fixedPaths([
                    "\(home)/.local/share/containers",
                    "\(home)/.config/containers",
                ]),
                riskLevel: .caution,
                isCache: false
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: IDEs & Editors
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "vscode_cache",
                name: "VS Code Cache",
                icon: "chevron.left.forwardslash.chevron.right",
                description: "Extension cache, workspace storage, and crash backups",
                strategy: .fixedPaths([
                    "\(home)/Library/Application Support/Code/CachedExtensionVSIXs",
                    "\(home)/Library/Application Support/Code/Cache",
                    "\(home)/Library/Application Support/Code/CachedData",
                    "\(home)/Library/Application Support/Code/Backups",
                    "\(home)/Library/Application Support/Code/User/workspaceStorage",
                    "\(home)/Library/Application Support/Code - Insiders/Cache",
                    "\(home)/Library/Application Support/Code - Insiders/CachedData",
                    "\(home)/Library/Application Support/Cursor/Cache",
                    "\(home)/Library/Application Support/Cursor/CachedData",
                    "\(home)/Library/Application Support/Cursor/CachedExtensionVSIXs",
                ]),
                riskLevel: .safe,
                activeProcessNames: ["Electron", "Code Helper", "Cursor Helper"]
            ),
            JunkCategory(
                id: "jetbrains_cache",
                name: "JetBrains Caches",
                icon: "rectangle.grid.2x2.fill",
                description: "IntelliJ, PyCharm, WebStorm, CLion caches and logs",
                strategy: .fixedPaths([
                    "\(home)/Library/Caches/JetBrains",
                    "\(home)/Library/Logs/JetBrains",
                ]),
                riskLevel: .safe,
                activeProcessNames: ["idea", "pycharm", "webstorm", "clion", "goland", "rubymine", "rider"]
            ),
            JunkCategory(
                id: "sublime_cache",
                name: "Sublime Text Cache",
                icon: "text.cursor",
                description: "Sublime Text index, cache, and session backup",
                strategy: .fixedPaths([
                    "\(home)/Library/Caches/com.sublimetext.4",
                    "\(home)/Library/Application Support/Sublime Text/Cache",
                    "\(home)/Library/Application Support/Sublime Text/Index",
                ]),
                riskLevel: .safe
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Browsers
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "browser_cache",
                name: "Browser Caches",
                icon: "globe",
                description: "Chrome, Safari, Firefox, Arc, Edge, Brave, and Opera disk caches",
                strategy: .fixedPaths([
                    "\(home)/Library/Caches/Google/Chrome",
                    "\(home)/Library/Caches/com.apple.Safari",
                    "\(home)/Library/Caches/Firefox/Profiles",
                    "\(home)/Library/Caches/com.microsoft.edgemac",
                    "\(home)/Library/Caches/company.thebrowser.Browser",
                    "\(home)/Library/Caches/BraveSoftware/Brave-Browser",
                    "\(home)/Library/Caches/com.operasoftware.Opera",
                    "\(home)/Library/Caches/org.chromium.Chromium",
                    "\(home)/Library/Caches/com.vivaldi.Vivaldi",
                ]),
                riskLevel: .safe,
                activeProcessNames: ["Google Chrome", "Safari", "firefox", "Arc", "Microsoft Edge", "Brave Browser", "Opera", "Vivaldi"]
            ),
            JunkCategory(
                id: "browser_profiles_cache",
                name: "Browser Profile Data Caches",
                icon: "globe.badge.chevron.backward",
                description: "Service workers, GPU cache, and code caches inside browser profiles",
                strategy: .fixedPaths([
                    "\(home)/Library/Application Support/Google/Chrome/Default/Service Worker/CacheStorage",
                    "\(home)/Library/Application Support/Google/Chrome/Default/GPUCache",
                    "\(home)/Library/Application Support/Firefox/Profiles",
                    "\(home)/Library/Application Support/Arc/User Data/Default/Service Worker",
                ]),
                riskLevel: .safe
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Electron App Caches
            // Every Electron app ships its own Chromium, each with its own cache
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "electron_caches",
                name: "Electron App Caches",
                icon: "app.badge.fill",
                description: "GPU, code, and network caches from Electron-based apps (Notion, Linear, Figma, 1Password, etc.)",
                strategy: .fixedPaths([
                    // Notion
                    "\(home)/Library/Application Support/Notion/Cache",
                    "\(home)/Library/Application Support/Notion/GPUCache",
                    "\(home)/Library/Application Support/Notion/Code Cache",
                    "\(home)/Library/Caches/notion.id",
                    // Linear
                    "\(home)/Library/Application Support/Linear/Cache",
                    "\(home)/Library/Application Support/Linear/GPUCache",
                    "\(home)/Library/Caches/com.linear",
                    // Obsidian
                    "\(home)/Library/Application Support/obsidian/Cache",
                    "\(home)/Library/Application Support/obsidian/GPUCache",
                    "\(home)/Library/Caches/md.obsidian",
                    // Spotify
                    "\(home)/Library/Application Support/Spotify/PersistentCache",
                    "\(home)/Library/Caches/com.spotify.client",
                    // 1Password
                    "\(home)/Library/Caches/com.1password.1password",
                    // Postman
                    "\(home)/Library/Application Support/Postman/Cache",
                    "\(home)/Library/Caches/com.postmanlabs.mac",
                    // MongoDB Compass
                    "\(home)/Library/Application Support/mongodb-compass/Cache",
                    // Insomnia
                    "\(home)/Library/Application Support/Insomnia/Cache",
                    // Signal
                    "\(home)/Library/Application Support/Signal/Cache",
                    "\(home)/Library/Caches/org.whispersystems.signal-desktop",
                    // WhatsApp
                    "\(home)/Library/Application Support/WhatsApp/Cache",
                    "\(home)/Library/Caches/net.whatsapp.WhatsApp",
                    // Todoist
                    "\(home)/Library/Application Support/Todoist/Cache",
                    // Bitwarden
                    "\(home)/Library/Application Support/Bitwarden/Cache",
                ]),
                riskLevel: .safe
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Creative & Media Apps
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "adobe_cache",
                name: "Adobe Caches",
                icon: "paintbrush.fill",
                description: "Photoshop, Premiere, After Effects scratch disks and media cache",
                strategy: .fixedPaths([
                    "\(home)/Library/Caches/Adobe",
                    "\(home)/Library/Application Support/Adobe/Common/Media Cache Files",
                    "\(home)/Library/Application Support/Adobe/Common/Media Cache",
                    "\(home)/Library/Application Support/Adobe/Common/GPU Cache",
                    "\(home)/Library/Application Support/Adobe/CRLogs",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "sketch_figma",
                name: "Sketch & Figma Cache",
                icon: "pencil.and.ruler.fill",
                description: "Preview renders, plugin caches, and local file copies",
                strategy: .fixedPaths([
                    "\(home)/Library/Caches/com.bohemiancoding.sketch3",
                    "\(home)/Library/Caches/com.figma.agent",
                    "\(home)/Library/Application Support/Figma/Cache",
                    "\(home)/Library/Application Support/Figma/Service Worker",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "garageband_loops",
                name: "GarageBand / Logic Loops",
                icon: "music.note.list",
                description: "Apple Loops and sound libraries — must be re-downloaded from within the app",
                strategy: .fixedPaths([
                    "/Library/Audio/Apple Loops",
                    "\(home)/Library/Audio/Apple Loops",
                    "/Library/Application Support/GarageBand",
                    "/Library/Application Support/Logic",
                ]),
                riskLevel: .caution,
                isCache: false
            ),
            JunkCategory(
                id: "final_cut",
                name: "Final Cut Pro Render Files",
                icon: "film.fill",
                description: "Render cache, optimized media, and proxy files — regenerable",
                strategy: .fixedPaths([
                    "\(home)/Movies/Final Cut Backups",
                    "\(home)/Library/Caches/com.apple.FinalCut",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "blender_cache",
                name: "Blender Cache",
                icon: "cube.transparent.fill",
                description: "Blender script cache, thumbnails, and autosave files",
                strategy: .fixedPaths([
                    "\(home)/Library/Application Support/Blender",
                    "\(home)/Library/Caches/Blender",
                ]),
                riskLevel: .safe
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Communication & Productivity Apps
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "slack_cache",
                name: "Slack Cache",
                icon: "number",
                description: "Cached messages, images, files, and service worker data",
                strategy: .fixedPaths([
                    "\(home)/Library/Application Support/Slack/Cache",
                    "\(home)/Library/Application Support/Slack/Service Worker/CacheStorage",
                    "\(home)/Library/Caches/com.tinyspeck.slackmacgap",
                    "\(home)/Library/Containers/com.tinyspeck.slackmacgap/Data/Library/Caches",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "discord_cache",
                name: "Discord Cache",
                icon: "message.fill",
                description: "Cached messages, attachments, and code caches",
                strategy: .fixedPaths([
                    "\(home)/Library/Application Support/discord/Cache",
                    "\(home)/Library/Application Support/discord/Code Cache",
                    "\(home)/Library/Caches/com.hnc.Discord",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "teams_cache",
                name: "Microsoft Teams Cache",
                icon: "video.fill",
                description: "Meeting recordings, cached conversations, and blobs",
                strategy: .fixedPaths([
                    "\(home)/Library/Application Support/Microsoft/Teams/Cache",
                    "\(home)/Library/Application Support/Microsoft/Teams/blob_storage",
                    "\(home)/Library/Application Support/Microsoft/Teams/databases",
                    "\(home)/Library/Caches/com.microsoft.teams2",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "zoom_recordings",
                name: "Zoom Recordings & Cache",
                icon: "video.badge.waveform.fill",
                description: "Local meeting recordings and cached data",
                strategy: .fixedPaths([
                    "\(home)/Library/Application Support/zoom.us/data",
                    "\(home)/Documents/Zoom",
                ]),
                riskLevel: .caution,
                isCache: false
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Gaming
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "steam_games",
                name: "Steam Games & Workshop",
                icon: "gamecontroller.fill",
                description: "Downloaded game files and Steam Workshop content",
                strategy: .fixedPaths([
                    "\(home)/Library/Application Support/Steam/steamapps",
                ]),
                riskLevel: .caution,
                isCache: false
            ),
            JunkCategory(
                id: "unity_cache",
                name: "Unity Cache",
                icon: "cube.transparent.fill",
                description: "Unity Hub downloads, shader cache, and asset imports",
                strategy: .fixedPaths([
                    "\(home)/Library/Unity/cache",
                    "\(home)/Library/Caches/com.unity3d.unityhub",
                    "\(home)/Library/Unity/Asset Store-5.x",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "epic_games",
                name: "Epic Games Vault Cache",
                icon: "gamecontroller",
                description: "Unreal Engine marketplace vault — purchased assets must be re-downloaded",
                strategy: .fixedPaths([
                    "\(home)/Library/Application Support/Epic/UnrealEngineLauncher",
                    "\(home)/Library/Caches/com.epicgames.EpicGamesLauncher",
                ]),
                riskLevel: .caution,
                isCache: false
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: AI / ML
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "huggingface_cache",
                name: "Hugging Face Models",
                icon: "brain",
                description: "Downloaded transformer models, tokenizers, and datasets",
                strategy: .fixedPaths([
                    "\(home)/.cache/huggingface",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "ollama_models",
                name: "Ollama Models",
                icon: "brain.head.profile.fill",
                description: "Downloaded LLM models for local inference",
                strategy: .fixedPaths([
                    "\(home)/.ollama/models",
                ]),
                riskLevel: .safe,
                activeProcessNames: ["ollama"]
            ),
            JunkCategory(
                id: "torch_cache",
                name: "PyTorch / TensorFlow Cache",
                icon: "cpu.fill",
                description: "Cached model weights, datasets, and compiled kernels",
                strategy: .fixedPaths([
                    "\(home)/.cache/torch",
                    "\(home)/.keras",
                    "\(home)/tensorflow_datasets",
                    "\(home)/.cache/torch/hub",
                    "\(home)/.cache/kaggle",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "lm_studio",
                name: "LM Studio Models",
                icon: "brain.fill",
                description: "Downloaded language models for LM Studio local inference",
                strategy: .fixedPaths([
                    "\(home)/.cache/lm-studio",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "stable_diffusion",
                name: "Stable Diffusion Models",
                icon: "photo.artframe",
                description: "Image generation models, LoRAs, and VAEs",
                strategy: .fixedPaths([
                    "\(home)/.cache/stable-diffusion",
                    "\(home)/Library/Application Support/DiffusionBee",
                ]),
                riskLevel: .safe
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Downloads & Installers
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "old_installers",
                name: "Old Installers & Disk Images",
                icon: "arrow.down.circle.fill",
                description: "DMG, PKG, and ISO files in Downloads older than 30 days",
                strategy: .staleDownloads(
                    directories: [
                        "\(home)/Downloads",
                        "\(home)/Desktop",
                    ],
                    extensions: ["dmg", "pkg", "iso", "app"],
                    olderThanDays: 30
                ),
                riskLevel: .safe,
                isCache: false
            ),
            JunkCategory(
                id: "old_archives",
                name: "Old Archives in Downloads",
                icon: "doc.zipper",
                description: "ZIP, TAR, and RAR archives in Downloads older than 60 days",
                strategy: .staleDownloads(
                    directories: [
                        "\(home)/Downloads",
                    ],
                    extensions: ["zip", "tar", "gz", "tgz", "bz2", "rar", "7z", "xz"],
                    olderThanDays: 60
                ),
                riskLevel: .safe,
                isCache: false
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Orphaned App Data
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "orphaned_app_data",
                name: "Orphaned App Data",
                icon: "questionmark.folder.fill",
                description: "Library data for apps that are no longer installed in /Applications",
                strategy: .orphanedAppData,
                riskLevel: .caution,
                isCache: false
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: System & macOS
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "system_logs",
                name: "Logs & Crash Reports",
                icon: "doc.text.fill",
                description: "Console logs, crash reports, spin dumps, and diagnostic reports",
                strategy: .fixedPaths([
                    "\(home)/Library/Logs",
                    "/Library/Logs",
                    "/private/var/log",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "mail_downloads",
                name: "Mail Downloads",
                icon: "envelope.fill",
                description: "Cached email attachments that have been opened",
                strategy: .fixedPaths([
                    "\(home)/Library/Containers/com.apple.mail/Data/Library/Mail Downloads",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "icloud_cache",
                name: "iCloud Sync Cache",
                icon: "icloud.fill",
                description: "Local copies of iCloud Drive files and CloudKit caches",
                strategy: .fixedPaths([
                    "\(home)/Library/Caches/CloudKit",
                    "\(home)/Library/Caches/com.apple.cloudd",
                    "\(home)/Library/Caches/com.apple.bird",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "spotlight_index",
                name: "Spotlight Index",
                icon: "magnifyingglass",
                description: "Spotlight search index — will be rebuilt automatically",
                strategy: .fixedPaths(["/.Spotlight-V100"]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "old_ios_backups",
                name: "iOS Backups",
                icon: "iphone.gen3",
                description: "iPhone and iPad backups stored locally by Finder/iTunes",
                strategy: .fixedPaths([
                    "\(home)/Library/Application Support/MobileSync/Backup",
                ]),
                riskLevel: .caution,
                isCache: false
            ),
            JunkCategory(
                id: "quicklook_cache",
                name: "QuickLook Thumbnails",
                icon: "eye.fill",
                description: "Cached preview thumbnails — regenerated when needed",
                strategy: .fixedPaths([
                    "\(home)/Library/Caches/com.apple.QuickLook.thumbnailcache",
                    "/private/var/folders",  // contains QL tmp data
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "font_caches",
                name: "Font Caches",
                icon: "textformat",
                description: "System and user font caches — rebuilt on restart",
                strategy: .fixedPaths([
                    "\(home)/Library/Caches/com.apple.FontRegistry",
                    "/System/Library/Caches/com.apple.coreservices.useractivityd",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "softwareupdate_cache",
                name: "Software Update Downloads",
                icon: "arrow.down.app.fill",
                description: "Cached macOS/app updates that have already been installed",
                strategy: .fixedPaths([
                    "/Library/Updates",
                    "\(home)/Library/Caches/com.apple.appstore",
                    "\(home)/Library/Caches/com.apple.appstored",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "cups_jobs",
                name: "Print Job Spool",
                icon: "printer.fill",
                description: "Completed print jobs still sitting in the CUPS spool",
                strategy: .fixedPaths(["/private/var/spool/cups"]),
                riskLevel: .safe,
                isCache: false
            ),
            JunkCategory(
                id: "time_machine_local",
                name: "Time Machine Local Snapshots",
                icon: "clock.arrow.circlepath",
                description: "Local APFS snapshots — space reclaimed automatically under pressure",
                strategy: .fixedPaths(["/.MobileBackups.trash"]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "system_caches_broad",
                name: "User Library Caches",
                icon: "internaldrive.fill",
                description: "All ~/Library/Caches — safe to clear, apps will rebuild",
                strategy: .fixedPaths(["\(home)/Library/Caches"]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "trash",
                name: "Trash",
                icon: "trash.fill",
                description: "Files waiting to be permanently deleted",
                strategy: .fixedPaths(["\(home)/.Trash"]),
                riskLevel: .safe,
                isCache: false
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Large File Patterns (extension-based)
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "large_videos",
                name: "Large Video Files",
                icon: "film.stack.fill",
                description: "Video files over 500MB — screen recordings, exports, raw footage",
                strategy: .extensionMatch(
                    extensions: ["mp4", "mov", "avi", "mkv", "wmv", "m4v", "webm"],
                    minSize: 524_288_000,
                    olderThanDays: nil
                ),
                riskLevel: .caution,
                isCache: false
            ),
            JunkCategory(
                id: "core_dumps",
                name: "Core Dumps",
                icon: "xmark.octagon.fill",
                description: "Process crash core dumps — only useful for active debugging",
                strategy: .extensionMatch(
                    extensions: ["core"],
                    minSize: 1_048_576,
                    olderThanDays: nil
                ),
                riskLevel: .safe,
                isCache: false
            ),
        ]
    }
}
