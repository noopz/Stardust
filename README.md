# Stardust

A fast, native macOS disk space analyzer and cleanup tool. Scans your entire drive in seconds, visualizes space usage with an interactive sunburst chart, and surfaces dev machine junk for one-click cleanup.

![Stardust — Scanning](screenshots/scanning.png)

## Features

**Blazing fast scanning** — Parallel filesystem traversal using Swift concurrency. Scans 1M+ files in under 4 seconds on NVMe drives. Progressive results appear within 100ms.

**Interactive sunburst chart** — Concentric ring visualization with drill-down navigation, glow effects, and smooth spring animations. Click any segment to explore deeper. Hover for details.

![Stardust — Biggest Files](screenshots/biggest.png)

**Smart junk detection** — Automatically identifies 60+ categories of reclaimable space: Xcode DerivedData, node_modules, Docker images, browser caches, old installers, orphaned app data, and more. Each item shows confidence level, staleness, and a clear reason why it's safe to delete.

**Process-aware safety** — Checks running processes before recommending deletion. If npm is running, its cache entries are flagged with a warning instead of being recommended for cleanup. Prevents trashing files actively in use.

**Batch cleanup** — Select multiple items across categories, review them in a confirmation sheet, and move to Trash in one action. Failed operations are reported in-app instead of triggering scary OS dialogs.

![Stardust — Space Reclaimers](screenshots/reclaimers.png)

## Requirements

- macOS 15.0+
- Xcode 16+
- Full Disk Access (for scanning system directories)

## Building

```bash
git clone https://github.com/yourusername/Stardust.git
cd Stardust
open Stardust.xcodeproj
```

Build and run from Xcode (`Cmd+R`). Grant Full Disk Access in System Settings > Privacy & Security when prompted.

## Screenshot Mode

To take screenshots with fake data (no personal info leaked):

```bash
# From Xcode: Edit Scheme > Run > Arguments > Add "--demo"
# Or from terminal:
open Stardust.app --args --demo
```

This populates the app with a realistic but entirely fictional filesystem.

## Architecture

```
Stardust/
├── StardustApp.swift              App entry point
├── AppState.swift                 @Observable root state
├── Scanner/
│   └── ScanEngine.swift           Parallel scan via TaskGroup + AsyncStream
├── Model/
│   ├── FileNode.swift             Flat-array tree node (80 bytes, no ARC)
│   ├── FileTree.swift             CoW tree with O(1) path resolution
│   ├── TopKHeap.swift             Min-heap for biggest files
│   └── JunkCategory.swift         60+ junk category definitions
├── Views/
│   ├── Sunburst/                  Canvas ring chart with 4-pass rendering
│   ├── ContentArea/               Folders, Biggest Files, Reclaimers tabs
│   ├── Sidebar/                   Volume list, quick access
│   └── Cleanup/                   Batch trash confirmation
├── Services/
│   ├── JunkDetector.swift         Tree-walk detection engine
│   └── VolumeService.swift        Mounted volumes + free space
└── Utilities/
    ├── ScanMetrics.swift          Actor-based performance counters
    ├── DemoData.swift             Fake data for screenshots
    └── Log.swift                  os.Logger categories
```

### Key design decisions

- **Flat-array tree** — 2M nodes in contiguous memory (~160MB). Cache-friendly, zero ARC overhead, free CoW snapshots for SwiftUI.
- **No mocking** — JunkDetector runs against the real tree structure even in demo mode. Same code paths, fake data.
- **Process detection via sysctl** — No shelling out to `ps`. Reads the kernel process table directly for CLI processes, NSWorkspace for GUI apps.
- **Depth-gated parallelism** — TaskGroup scans top 2 directory levels concurrently, sequential below that. Avoids thread explosion on deep trees.

## Keyboard Shortcuts

| Shortcut | Action |
|----------|--------|
| `Cmd+Delete` | Move selected items to Trash |
| `Escape` | Navigate up in sunburst |
| `Cmd+Escape` | Clear selection |
| `Cmd+Shift+D` | Toggle performance metrics overlay |

## License

MIT
