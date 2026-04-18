import Foundation

struct JunkCategory: Identifiable {
    let id: String
    let name: String
    let icon: String
    let description: String
    let paths: [String]
    var detectedSize: UInt64 = 0
    var exists: Bool = false

    var safeToDelete: Bool {
        // Some categories need a warning
        switch id {
        case "docker", "simulators": return false
        default: return true
        }
    }

    var warningMessage: String? {
        switch id {
        case "docker": return "This will remove all Docker images and containers"
        case "simulators": return "This will remove all iOS Simulator data"
        default: return nil
        }
    }
}

enum JunkCategories {
    static func all() -> [JunkCategory] {
        let home = NSHomeDirectory()
        return [
            JunkCategory(
                id: "derived_data",
                name: "Xcode Derived Data",
                icon: "hammer.fill",
                description: "Build artifacts from Xcode projects",
                paths: ["\(home)/Library/Developer/Xcode/DerivedData"]
            ),
            JunkCategory(
                id: "xcode_archives",
                name: "Xcode Archives",
                icon: "archivebox.fill",
                description: "Old archived builds",
                paths: ["\(home)/Library/Developer/Xcode/Archives"]
            ),
            JunkCategory(
                id: "ios_device_support",
                name: "iOS Device Support",
                icon: "iphone",
                description: "Debug symbols for connected iOS devices",
                paths: [
                    "\(home)/Library/Developer/Xcode/iOS DeviceSupport",
                    "\(home)/Library/Developer/Xcode/watchOS DeviceSupport",
                ]
            ),
            JunkCategory(
                id: "simulators",
                name: "iOS Simulators",
                icon: "ipad.landscape",
                description: "Simulator runtimes and data",
                paths: ["\(home)/Library/Developer/CoreSimulator"]
            ),
            JunkCategory(
                id: "xcode_caches",
                name: "Xcode Caches",
                icon: "xmark.bin.fill",
                description: "Xcode build and index caches",
                paths: ["\(home)/Library/Caches/com.apple.dt.Xcode"]
            ),
            JunkCategory(
                id: "homebrew_cache",
                name: "Homebrew Cache",
                icon: "mug.fill",
                description: "Downloaded package archives",
                paths: ["\(home)/Library/Caches/Homebrew"]
            ),
            JunkCategory(
                id: "cocoapods_cache",
                name: "CocoaPods Cache",
                icon: "shippingbox.fill",
                description: "Cached CocoaPods downloads",
                paths: ["\(home)/Library/Caches/CocoaPods"]
            ),
            JunkCategory(
                id: "npm_cache",
                name: "npm / Yarn Cache",
                icon: "shippingbox",
                description: "Cached npm and Yarn packages",
                paths: [
                    "\(home)/.npm/_cacache",
                    "\(home)/Library/Caches/Yarn",
                ]
            ),
            JunkCategory(
                id: "cargo_cache",
                name: "Cargo / Rust Cache",
                icon: "gearshape.2.fill",
                description: "Rust package registry cache",
                paths: ["\(home)/.cargo/registry"]
            ),
            JunkCategory(
                id: "pip_cache",
                name: "pip Cache",
                icon: "terminal.fill",
                description: "Cached Python packages",
                paths: ["\(home)/.cache/pip", "\(home)/Library/Caches/pip"]
            ),
            JunkCategory(
                id: "gradle_cache",
                name: "Gradle Cache",
                icon: "square.stack.3d.up.fill",
                description: "Cached Gradle build artifacts",
                paths: ["\(home)/.gradle/caches"]
            ),
            JunkCategory(
                id: "docker",
                name: "Docker Data",
                icon: "shippingbox.and.arrow.backward.fill",
                description: "Docker images, containers, and volumes",
                paths: ["\(home)/Library/Containers/com.docker.docker/Data"]
            ),
            JunkCategory(
                id: "vscode_cache",
                name: "VS Code Cache",
                icon: "chevron.left.forwardslash.chevron.right",
                description: "Cached extensions and data",
                paths: [
                    "\(home)/Library/Application Support/Code/CachedExtensionVSIXs",
                    "\(home)/Library/Application Support/Code/Cache",
                ]
            ),
            JunkCategory(
                id: "trash",
                name: "Trash",
                icon: "trash.fill",
                description: "Items in the Trash",
                paths: ["\(home)/.Trash"]
            ),
        ]
    }
}
