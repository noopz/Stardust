import SwiftUI

struct SunburstView: View {
    let tree: FileTree
    let focusedIndex: Int
    let onDrillDown: (Int) -> Void
    let onDrillUp: () -> Void

    @State private var hoveredSegment: ArcSegment?
    @State private var segments: [ArcSegment] = []

    var body: some View {
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let maxRadius = min(geo.size.width, geo.size.height) / 2 - 20
            let ringWidth = max(20, (maxRadius - 60) / 5)

            ZStack {
                // Sunburst rings
                Canvas { context, size in
                    let c = CGPoint(x: size.width / 2, y: size.height / 2)
                    drawSegments(context: context, center: c, segments: segments)
                }

                // Center label
                centerLabel

                // Hover tooltip
                if let hovered = hoveredSegment {
                    hoverTooltip(for: hovered, center: center)
                }
            }
            .gesture(
                SpatialTapGesture()
                    .onEnded { value in
                        if let seg = SunburstLayout.hitTest(
                            point: value.location,
                            center: center,
                            segments: segments
                        ) {
                            // Guard against "Other" bucket (negative ID) and non-directories
                            if seg.id >= 0, seg.id < tree.nodeCount, tree.nodes[seg.id].isDirectory {
                                onDrillDown(seg.id)
                            }
                        } else {
                            // Tapped center — drill up
                            let node = tree.nodes[focusedIndex]
                            if node.parentIndex >= 0 {
                                onDrillUp()
                            }
                        }
                    }
            )
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    hoveredSegment = SunburstLayout.hitTest(
                        point: location,
                        center: center,
                        segments: segments
                    )
                case .ended:
                    hoveredSegment = nil
                @unknown default:
                    break
                }
            }
            .onChange(of: focusedIndex) {
                recomputeLayout(ringWidth: ringWidth)
            }
            .onChange(of: tree.nodeCount) {
                recomputeLayout(ringWidth: ringWidth)
            }
            .onAppear {
                recomputeLayout(ringWidth: ringWidth)
            }
        }
    }

    private func recomputeLayout(ringWidth: CGFloat) {
        guard tree.nodeCount > 0, focusedIndex < tree.nodeCount else {
            segments = []
            return
        }
        segments = SunburstLayout.compute(
            tree: tree,
            rootIndex: focusedIndex,
            maxDepth: 5,
            centerRadius: 60,
            ringWidth: ringWidth
        )
    }

    private var centerLabel: some View {
        VStack(spacing: 6) {
            if tree.nodeCount > 0, focusedIndex < tree.nodeCount {
                let node = tree.nodes[focusedIndex]

                if node.parentIndex >= 0 {
                    Button {
                        onDrillUp()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "chevron.left")
                                .font(.caption.bold())
                            Text("Back")
                                .font(.caption.bold())
                        }
                        .foregroundStyle(Theme.accentBlue)
                    }
                    .buttonStyle(.plain)
                }

                Text(node.name)
                    .font(.system(.body, design: .rounded, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Text(ByteFormatter.format(node.size))
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .foregroundStyle(Theme.accentBlue)
            }
        }
        .frame(width: 110)
    }

    private func hoverTooltip(for segment: ArcSegment, center: CGPoint) -> some View {
        let angle = segment.midAngle - .pi / 2
        let r = (segment.innerRadius + segment.outerRadius) / 2
        let x = center.x + cos(angle) * r
        let y = center.y + sin(angle) * r

        return VStack(alignment: .leading, spacing: 2) {
            Text(segment.name)
                .font(.caption.bold())
                .foregroundStyle(Theme.textPrimary)
            Text(ByteFormatter.format(segment.size))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Theme.bgSurface, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.borderSubtle))
        .position(x: x, y: y)
        .allowsHitTesting(false)
    }

    private func drawSegments(context: GraphicsContext, center: CGPoint, segments: [ArcSegment]) {
        for segment in segments {
            let isHovered = hoveredSegment?.id == segment.id

            // 1. Outer glow
            if isHovered {
                var glowContext = context
                glowContext.addFilter(.blur(radius: 12))
                glowContext.fill(
                    arcPath(segment: segment, center: center, inflate: 2),
                    with: .color(segment.color.opacity(0.5))
                )
            }

            // 2. Gradient fill
            let innerColor = segment.color
            let outerColor = Color(
                hue: 0, saturation: 0, brightness: 0,
                opacity: 0.3
            )

            // Draw the filled arc
            let path = arcPath(segment: segment, center: center)
            context.fill(path, with: .color(isHovered ? segment.color.opacity(0.9) : segment.color))

            // 3. Darken outer edge for depth effect
            var darkContext = context
            darkContext.opacity = 0.25
            let darkPath = arcPath(segment: segment, center: center)
            darkContext.fill(darkPath, with: .linearGradient(
                Gradient(colors: [.clear, .black]),
                startPoint: center,
                endPoint: CGPoint(
                    x: center.x + cos(segment.midAngle - .pi / 2) * segment.outerRadius,
                    y: center.y + sin(segment.midAngle - .pi / 2) * segment.outerRadius
                )
            ))

            // 4. Inner edge highlight
            let innerArcPath = innerEdgePath(segment: segment, center: center)
            context.stroke(innerArcPath, with: .color(.white.opacity(isHovered ? 0.35 : 0.15)), lineWidth: 1)

            // Gap between segments — draw thin dark border
            context.stroke(path, with: .color(Theme.bgDeepest), lineWidth: 1)
        }
    }

    private func arcPath(segment: ArcSegment, center: CGPoint, inflate: CGFloat = 0) -> Path {
        Path { path in
            let innerR = segment.innerRadius - inflate
            let outerR = segment.outerRadius + inflate
            let start = segment.startAngle - .pi / 2  // rotate so 0 is top
            let end = segment.endAngle - .pi / 2

            // Outer arc
            path.addArc(center: center, radius: outerR, startAngle: .radians(start), endAngle: .radians(end), clockwise: false)
            // Inner arc (reverse direction)
            path.addArc(center: center, radius: innerR, startAngle: .radians(end), endAngle: .radians(start), clockwise: true)
            path.closeSubpath()
        }
    }

    private func innerEdgePath(segment: ArcSegment, center: CGPoint) -> Path {
        Path { path in
            let start = segment.startAngle - .pi / 2
            let end = segment.endAngle - .pi / 2
            path.addArc(center: center, radius: segment.innerRadius, startAngle: .radians(start), endAngle: .radians(end), clockwise: false)
        }
    }
}
