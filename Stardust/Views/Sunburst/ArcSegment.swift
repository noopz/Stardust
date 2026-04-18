import SwiftUI

/// Represents a single drawable arc segment in the sunburst chart.
struct ArcSegment: Identifiable {
    let id: Int          // node index in the FileTree
    let ring: Int        // depth level (0 = innermost)
    let startAngle: Double   // radians
    let endAngle: Double     // radians
    let innerRadius: CGFloat
    let outerRadius: CGFloat
    let color: Color
    let name: String
    let size: UInt64

    var sweepAngle: Double { endAngle - startAngle }
    var midAngle: Double { (startAngle + endAngle) / 2 }
}
