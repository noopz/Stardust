import SwiftUI

@main
struct StardustApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1200, height: 800)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Toggle Metrics Overlay") {
                    appState.toggleMetricsOverlay()
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            }
        }
    }
}
