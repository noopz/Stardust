import SwiftUI

struct CleanupBar: View {
    @Environment(AppState.self) private var appState
    @State private var showConfirmation = false

    var body: some View {
        if !appState.selectedIndices.isEmpty {
            HStack(spacing: 16) {
                // Selection info
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Theme.accentBlue)
                    Text("\(appState.selectedIndices.count) items")
                        .font(.callout.bold())
                        .foregroundStyle(Theme.textPrimary)
                    Text("·")
                        .foregroundStyle(Theme.textTertiary)
                    Text(ByteFormatter.format(appState.selectedSize))
                        .font(.callout.bold().monospacedDigit())
                        .foregroundStyle(Theme.accentBlue)
                }

                Spacer()

                // Clear selection
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        appState.clearSelection()
                    }
                } label: {
                    Text("Clear")
                        .font(.callout)
                        .foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.plain)

                // Move to Trash
                Button {
                    showConfirmation = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "trash")
                        Text("Move to Trash")
                    }
                    .font(.callout.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(
                                LinearGradient(
                                    colors: [Theme.dangerRed, Theme.dangerRed.opacity(0.8)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .frame(height: Theme.bottomBarHeight)
            .background(Theme.bgBase)
            .overlay(alignment: .top) {
                Theme.borderSubtle.frame(height: 1)
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .sheet(isPresented: $showConfirmation) {
                CleanupSheet()
            }
        }
    }
}
