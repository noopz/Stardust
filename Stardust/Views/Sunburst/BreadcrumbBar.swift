import SwiftUI

struct BreadcrumbBar: View {
    let breadcrumbs: [(index: Int, name: String)]
    let onNavigate: (Int) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Array(breadcrumbs.enumerated()), id: \.offset) { idx, crumb in
                    if idx > 0 {
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(Theme.textTertiary)
                    }
                    Button {
                        onNavigate(crumb.index)
                    } label: {
                        Text(crumb.name)
                            .font(.callout)
                            .foregroundStyle(
                                idx == breadcrumbs.count - 1
                                    ? Theme.textPrimary
                                    : Theme.accentBlue
                            )
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bgElevated)
        .overlay(alignment: .bottom) {
            Theme.borderSubtle.frame(height: 1)
        }
    }
}
