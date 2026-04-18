import SwiftUI

/// Computes the geometry for the sunburst chart from a FileTree.
enum SunburstLayout {
    /// Maximum children shown per ring before folding into "Other"
    static let maxSegmentsPerRing = 20

    static func compute(
        tree: FileTree,
        rootIndex: Int,
        maxDepth: Int = 5,
        centerRadius: CGFloat = 60,
        ringWidth: CGFloat = 45
    ) -> [ArcSegment] {
        guard tree.nodeCount > 0 else { return [] }

        let rootNode = tree.nodes[rootIndex]
        guard rootNode.size > 0 else { return [] }

        var segments: [ArcSegment] = []
        segments.reserveCapacity(500)

        buildSegments(
            tree: tree,
            nodeIndex: rootIndex,
            depth: 0,
            startAngle: 0,
            endAngle: 2 * .pi,
            maxDepth: maxDepth,
            centerRadius: centerRadius,
            ringWidth: ringWidth,
            segments: &segments
        )

        return segments
    }

    private static func buildSegments(
        tree: FileTree,
        nodeIndex: Int,
        depth: Int,
        startAngle: Double,
        endAngle: Double,
        maxDepth: Int,
        centerRadius: CGFloat,
        ringWidth: CGFloat,
        segments: inout [ArcSegment]
    ) {
        guard depth < maxDepth else { return }

        let sortedChildren = tree.sortedChildren(of: nodeIndex)
        guard !sortedChildren.isEmpty else { return }

        let totalSize = tree.nodes[nodeIndex].size
        guard totalSize > 0 else { return }

        let availableSweep = endAngle - startAngle
        let innerR = centerRadius + CGFloat(depth) * ringWidth
        let outerR = innerR + ringWidth

        // Progressive min angle: outer rings require larger angles to be visible
        let depthMinAngle = Theme.minSegmentAngle * pow(1.5, Double(depth))

        // Separate visible children from "other" bucket
        var visibleChildren: [(index: Int, sweep: Double)] = []
        var otherSize: UInt64 = 0
        var otherCount = 0

        for (rank, childIdx) in sortedChildren.enumerated() {
            let child = tree.nodes[childIdx]
            guard child.size > 0 else { continue }

            let fraction = Double(child.size) / Double(totalSize)
            let sweep = availableSweep * fraction

            // Fold into "Other" if: too small, or exceeds max segments per ring
            if sweep < depthMinAngle || rank >= maxSegmentsPerRing {
                otherSize += child.size
                otherCount += 1
            } else {
                visibleChildren.append((childIdx, sweep))
            }
        }

        var currentAngle = startAngle
        let parentHue = startAngle / (2 * .pi)

        for (rank, (childIdx, sweep)) in visibleChildren.enumerated() {
            let child = tree.nodes[childIdx]
            let childStart = currentAngle
            let childEnd = currentAngle + sweep

            let color = Theme.segmentColor(rank: rank, parentHue: parentHue, depth: depth)

            let segment = ArcSegment(
                id: childIdx,
                ring: depth,
                startAngle: childStart,
                endAngle: childEnd,
                innerRadius: innerR,
                outerRadius: outerR,
                color: color,
                name: child.name,
                size: child.size
            )
            segments.append(segment)

            // Recurse into directory children
            if child.isDirectory {
                buildSegments(
                    tree: tree,
                    nodeIndex: childIdx,
                    depth: depth + 1,
                    startAngle: childStart,
                    endAngle: childEnd,
                    maxDepth: maxDepth,
                    centerRadius: centerRadius,
                    ringWidth: ringWidth,
                    segments: &segments
                )
            }

            currentAngle = childEnd
        }

        // Add "Other" bucket segment
        if otherSize > 0 {
            let otherFraction = Double(otherSize) / Double(totalSize)
            let otherSweep = availableSweep * otherFraction
            if otherSweep >= Theme.minSegmentAngle {
                let segment = ArcSegment(
                    id: -(nodeIndex + 1), // negative sentinel — not drillable
                    ring: depth,
                    startAngle: currentAngle,
                    endAngle: currentAngle + otherSweep,
                    innerRadius: innerR,
                    outerRadius: outerR,
                    color: Theme.bgHighlight.opacity(0.6),
                    name: "\(otherCount) other items",
                    size: otherSize
                )
                segments.append(segment)
            }
        }
    }

    /// Hit test: given a point relative to the sunburst center, find which segment contains it.
    static func hitTest(
        point: CGPoint,
        center: CGPoint,
        segments: [ArcSegment]
    ) -> ArcSegment? {
        let dx = point.x - center.x
        let dy = point.y - center.y
        let distance = sqrt(dx * dx + dy * dy)

        var angle = atan2(dy, dx)
        angle = angle + .pi / 2
        if angle < 0 { angle += 2 * .pi }
        if angle >= 2 * .pi { angle -= 2 * .pi }

        for segment in segments {
            guard distance >= segment.innerRadius && distance <= segment.outerRadius else { continue }

            var segStart = segment.startAngle.truncatingRemainder(dividingBy: 2 * .pi)
            if segStart < 0 { segStart += 2 * .pi }
            let segEnd = segStart + segment.sweepAngle

            if segEnd > 2 * .pi {
                if angle >= segStart || angle <= segEnd - 2 * .pi {
                    return segment
                }
            } else {
                if angle >= segStart && angle <= segEnd {
                    return segment
                }
            }
        }
        return nil
    }
}
