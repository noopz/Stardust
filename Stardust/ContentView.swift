import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var appState

    private var windowTitle: String {
        switch appState.scanStatus {
        case .idle:
            return "Stardust"
        case .scanning(let count, _, _):
            return "Stardust — Scanning (\(count.formatted()) files)"
        case .completed:
            if let root = appState.tree.root {
                let name = appState.currentScanRoot?.lastPathComponent ?? root.name
                return "Stardust — \(name) (\(ByteFormatter.format(root.size)))"
            }
            return "Stardust"
        }
    }

    var body: some View {
        MainWindow()
            .navigationTitle(windowTitle)
    }
}

// MARK: - Color Hex Extension

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: opacity
        )
    }
}

#Preview {
    ContentView()
        .environment(AppState())
        .preferredColorScheme(.dark)
}
