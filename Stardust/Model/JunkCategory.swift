import Foundation

/// How a junk category is detected in the scanned tree.
enum DetectionStrategy: Sendable {
    /// Match against known absolute paths (expanded from ~).
    case fixedPaths([String])
    /// Walk the scanned tree for directories matching a name.
    case pattern(nameMatch: String, maxDepth: Int)
    /// Walk the tree for directories matching name + containing a marker child.
    case patternWithMarker(nameMatch: String, markerChild: String, maxDepth: Int)
}

/// A single detected instance of reclaimable space.
struct DetectedJunk: Identifiable, Sendable {
    let id: Int              // node index in tree
    let name: String         // context name (project name, app name, etc.)
    let size: UInt64
    let path: String         // full filesystem path
    let modDate: Date?       // last modification (for staleness)

    /// How long ago this was last modified.
    var staleness: String? {
        guard let date = modDate else { return nil }
        let days = Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
        if days < 1 { return "today" }
        if days < 7 { return "\(days)d ago" }
        if days < 30 { return "\(days / 7)w ago" }
        if days < 365 { return "\(days / 30)mo ago" }
        return "\(days / 365)y ago"
    }

    var isStale: Bool {
        guard let date = modDate else { return false }
        let days = Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
        return days > 90
    }
}

struct JunkCategory: Identifiable, Sendable {
    let id: String
    let name: String
    let icon: String
    let description: String
    let strategy: DetectionStrategy
    let riskLevel: RiskLevel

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
            // MARK: Xcode & Apple Development
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "derived_data",
                name: "Xcode Derived Data",
                icon: "hammer.fill",
                description: "Build artifacts, indexes, and logs from Xcode projects",
                strategy: .fixedPaths(["\(home)/Library/Developer/Xcode/DerivedData"]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "xcode_archives",
                name: "Xcode Archives",
                icon: "archivebox.fill",
                description: "Old archived builds (.xcarchive) — keep only recent releases",
                strategy: .fixedPaths(["\(home)/Library/Developer/Xcode/Archives"]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "ios_device_support",
                name: "iOS Device Support",
                icon: "iphone",
                description: "Debug symbols for previously-connected iOS/watchOS devices",
                strategy: .fixedPaths([
                    "\(home)/Library/Developer/Xcode/iOS DeviceSupport",
                    "\(home)/Library/Developer/Xcode/watchOS DeviceSupport",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "simulators",
                name: "iOS Simulators",
                icon: "ipad.landscape",
                description: "Simulator runtimes, app data, and caches",
                strategy: .fixedPaths(["\(home)/Library/Developer/CoreSimulator"]),
                riskLevel: .caution
            ),
            JunkCategory(
                id: "xcode_caches",
                name: "Xcode Caches",
                icon: "xmark.bin.fill",
                description: "Build caches, precompiled headers, index stores",
                strategy: .fixedPaths([
                    "\(home)/Library/Caches/com.apple.dt.Xcode",
                    "\(home)/Library/Developer/Xcode/Products",
                ]),
                riskLevel: .safe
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

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: JavaScript / Web
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "node_modules",
                name: "node_modules",
                icon: "cube.fill",
                description: "npm/yarn/pnpm dependency folders scattered across projects",
                strategy: .pattern(nameMatch: "node_modules", maxDepth: 6),
                riskLevel: .safe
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
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "next_cache",
                name: "Next.js / Nuxt Caches",
                icon: "bolt.fill",
                description: ".next and .nuxt build output directories in projects",
                strategy: .pattern(nameMatch: ".next", maxDepth: 5),
                riskLevel: .safe
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Rust
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "rust_target",
                name: "Rust Build Dirs (target/)",
                icon: "gearshape.2.fill",
                description: "Compiled Rust build artifacts in project directories",
                strategy: .patternWithMarker(nameMatch: "target", markerChild: ".rustc_info.json", maxDepth: 5),
                riskLevel: .safe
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
                riskLevel: .safe
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Python
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "python_venv",
                name: "Python Virtual Envs",
                icon: "terminal.fill",
                description: ".venv directories in Python projects — recreate with pip install",
                strategy: .pattern(nameMatch: ".venv", maxDepth: 4),
                riskLevel: .safe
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
                riskLevel: .safe
            ),
            JunkCategory(
                id: "conda",
                name: "Conda Environments",
                icon: "leaf.fill",
                description: "Conda/Miniconda/Anaconda packages and environments",
                strategy: .fixedPaths([
                    "\(home)/miniconda3/pkgs",
                    "\(home)/anaconda3/pkgs",
                    "\(home)/.conda/pkgs",
                    "\(home)/miniconda3/envs",
                    "\(home)/anaconda3/envs",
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
                riskLevel: .safe
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Java / Android / JVM
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "gradle_cache",
                name: "Gradle Cache",
                icon: "square.stack.3d.up.fill",
                description: "Cached build artifacts, wrapper distributions, and daemon logs",
                strategy: .fixedPaths([
                    "\(home)/.gradle/caches",
                    "\(home)/.gradle/wrapper/dists",
                    "\(home)/.gradle/daemon",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "maven_cache",
                name: "Maven Repository",
                icon: "square.stack.3d.up",
                description: "Local Maven dependency cache (.m2)",
                strategy: .fixedPaths(["\(home)/.m2/repository"]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "android_avd",
                name: "Android Emulators",
                icon: "apps.iphone",
                description: "Android Virtual Device disk images and snapshots",
                strategy: .fixedPaths(["\(home)/.android/avd"]),
                riskLevel: .caution
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Package Managers & Build Tools
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "homebrew_cache",
                name: "Homebrew Cache",
                icon: "mug.fill",
                description: "Downloaded formula tarballs and bottle archives",
                strategy: .fixedPaths(["\(home)/Library/Caches/Homebrew"]),
                riskLevel: .safe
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
                riskLevel: .safe
            ),
            JunkCategory(
                id: "carthage",
                name: "Carthage Build Artifacts",
                icon: "cart.fill",
                description: "Carthage build output and source checkouts in projects",
                strategy: .pattern(nameMatch: "Carthage", maxDepth: 3),
                riskLevel: .safe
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

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Containers & VMs
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "docker",
                name: "Docker Data",
                icon: "shippingbox.and.arrow.backward.fill",
                description: "Docker images, containers, volumes, and build cache",
                strategy: .fixedPaths(["\(home)/Library/Containers/com.docker.docker/Data"]),
                riskLevel: .caution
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
                riskLevel: .caution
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
                ]),
                riskLevel: .safe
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
                riskLevel: .safe
            ),

            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
            // MARK: Browsers
            // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

            JunkCategory(
                id: "browser_cache",
                name: "Browser Caches",
                icon: "globe",
                description: "Chrome, Safari, Firefox, Arc, Edge, and Brave disk caches",
                strategy: .fixedPaths([
                    "\(home)/Library/Caches/Google/Chrome",
                    "\(home)/Library/Caches/com.apple.Safari",
                    "\(home)/Library/Caches/Firefox/Profiles",
                    "\(home)/Library/Caches/com.microsoft.edgemac",
                    "\(home)/Library/Caches/company.thebrowser.Browser",
                    "\(home)/Library/Caches/BraveSoftware/Brave-Browser",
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
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "sketch_cache",
                name: "Sketch & Figma Cache",
                icon: "pencil.and.ruler.fill",
                description: "Preview renders, plugin caches, and local file copies",
                strategy: .fixedPaths([
                    "\(home)/Library/Caches/com.bohemiancoding.sketch3",
                    "\(home)/Library/Caches/com.figma.agent",
                    "\(home)/Library/Application Support/Figma/Cache",
                ]),
                riskLevel: .safe
            ),
            JunkCategory(
                id: "garageband_loops",
                name: "GarageBand / Logic Loops",
                icon: "music.note.list",
                description: "Apple Loops, sound libraries, and instrument samples",
                strategy: .fixedPaths([
                    "/Library/Audio/Apple Loops",
                    "\(home)/Library/Audio/Apple Loops",
                    "/Library/Application Support/GarageBand",
                    "/Library/Application Support/Logic",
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
                id: "zoom_cache",
                name: "Zoom Cache & Recordings",
                icon: "video.badge.waveform.fill",
                description: "Local meeting recordings and cached data",
                strategy: .fixedPaths([
                    "\(home)/Library/Application Support/zoom.us/data",
                    "\(home)/Documents/Zoom",
                ]),
                riskLevel: .safe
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
                riskLevel: .caution
            ),
            JunkCategory(
                id: "unity_cache",
                name: "Unity Cache",
                icon: "cube.transparent.fill",
                description: "Unity Hub downloads, shader cache, and asset imports",
                strategy: .fixedPaths([
                    "\(home)/Library/Unity/cache",
                    "\(home)/Library/Caches/com.unity3d.unityhub",
                ]),
                riskLevel: .safe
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
                riskLevel: .safe
            ),
            JunkCategory(
                id: "torch_cache",
                name: "PyTorch / TF Cache",
                icon: "cpu.fill",
                description: "Cached model weights, datasets, and compiled kernels",
                strategy: .fixedPaths([
                    "\(home)/.cache/torch",
                    "\(home)/.keras",
                    "\(home)/tensorflow_datasets",
                ]),
                riskLevel: .safe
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
                    "\(home)/Library/Logs/DiagnosticReports",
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
                riskLevel: .caution
            ),
            JunkCategory(
                id: "trash",
                name: "Trash",
                icon: "trash.fill",
                description: "Files waiting to be permanently deleted",
                strategy: .fixedPaths(["\(home)/.Trash"]),
                riskLevel: .safe
            ),
        ]
    }
}
