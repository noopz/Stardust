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

            CommandGroup(after: .pasteboard) {
                Button("Move to Trash") {
                    if !appState.selectedIndices.isEmpty {
                        appState.showTrashConfirmation = true
                    }
                }
                .keyboardShortcut(.delete, modifiers: .command)

                Button("Go Back") {
                    withAnimation(.spring(duration: 0.3)) {
                        appState.drillUp()
                    }
                }
                .keyboardShortcut(.escape, modifiers: [])

                Button("Clear Selection") {
                    appState.clearSelection()
                }
                .keyboardShortcut(.escape, modifiers: .command)
            }
        }
    }
}
