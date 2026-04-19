import SwiftUI

struct CleanupSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            // Header
            VStack(spacing: 8) {
                Image(systemName: "trash.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(Theme.dangerRed)

                Text("Move to Trash?")
                    .font(.title2.bold())
                    .foregroundStyle(Theme.textPrimary)

                Text("\(appState.selectedIndices.count) items · \(ByteFormatter.format(appState.selectedSize))")
                    .font(.callout)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.top, 24)
            .padding(.bottom, 16)

            // File list
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(appState.selectedIndices).sorted(by: {
                        appState.tree.nodes[$0].size > appState.tree.nodes[$1].size
                    }), id: \.self) { index in
                        let node = appState.tree.nodes[index]
                        HStack(spacing: 8) {
                            Image(systemName: node.isDirectory ? "folder.fill" : "doc.fill")
                                .foregroundStyle(Theme.textTertiary)
                                .frame(width: 16)
                            Text(node.name)
                                .font(.callout)
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            Text(ByteFormatter.format(node.size))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                    }
                }
            }
            .frame(maxHeight: 250)
            .background(Theme.bgDeepest)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 20)

            // Warning
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                    .foregroundStyle(Theme.textTertiary)
                Text("Items will be moved to the macOS Trash. You can restore them from there.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)

            // Buttons
            HStack(spacing: 12) {
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button {
                    appState.trashSelected()
                    if appState.trashErrors.isEmpty {
                        dismiss()
                    }
                } label: {
                    Text("Move to Trash")
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                        .background(Theme.dangerRed, in: RoundedRectangle(cornerRadius: 8))
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.plain)
            }
            .padding(.top, 16)
            .padding(.bottom, 20)

            // Show errors from failed trash operations
            if !appState.trashErrors.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("\(appState.trashErrors.count) item\(appState.trashErrors.count == 1 ? "" : "s") could not be moved to Trash")
                            .font(.callout.bold())
                            .foregroundStyle(Theme.textPrimary)
                    }

                    ForEach(appState.trashErrors.prefix(5), id: \.name) { err in
                        HStack(spacing: 4) {
                            Text(err.name)
                                .font(.caption.bold())
                                .foregroundStyle(Theme.textSecondary)
                            Text("— \(err.error)")
                                .font(.caption)
                                .foregroundStyle(Theme.textTertiary)
                        }
                        .lineLimit(1)
                    }

                    if appState.trashErrors.count > 5 {
                        Text("and \(appState.trashErrors.count - 5) more...")
                            .font(.caption)
                            .foregroundStyle(Theme.textTertiary)
                    }

                    Button("Dismiss") {
                        appState.trashErrors = []
                        dismiss()
                    }
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, 4)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.1)))
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
        }
        .frame(width: 420)
        .background(Theme.bgElevated)
        .preferredColorScheme(.dark)
    }
}
