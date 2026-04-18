import SwiftUI

struct VolumeRow: View {
    let volume: VolumeInfo
    let isSelected: Bool
    let isScanning: Bool
    let onTap: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                // Volume icon
                Image(nsImage: volume.icon)
                    .resizable()
                    .frame(width: 24, height: 24)

                VStack(alignment: .leading, spacing: 3) {
                    Text(volume.name)
                        .font(.callout.bold())
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)

                    // Usage bar
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Theme.bgHighlight)

                            RoundedRectangle(cornerRadius: 2)
                                .fill(usageColor)
                                .frame(width: geo.size.width * volume.usedFraction)
                        }
                    }
                    .frame(height: 4)

                    Text("\(ByteFormatter.format(volume.freeSize)) free of \(ByteFormatter.format(volume.totalSize))")
                        .font(.caption2)
                        .foregroundStyle(Theme.textTertiary)
                }

                if isScanning {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? Theme.bgHighlight : (isHovered ? Theme.bgSurface : .clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }

    private var usageColor: Color {
        if volume.usedFraction > 0.9 { return Theme.dangerRed }
        if volume.usedFraction > 0.7 { return .orange }
        return Theme.accentBlue
    }
}
