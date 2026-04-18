import SwiftUI

/// Stardust design tokens — five-layer dark theme.
enum Theme {
    // MARK: - Backgrounds (layered depth)
    static let bgDeepest  = Color(hex: 0x121217)
    static let bgBase     = Color(hex: 0x1A1A22)
    static let bgElevated = Color(hex: 0x22222C)
    static let bgSurface  = Color(hex: 0x2B2B36)
    static let bgHighlight = Color(hex: 0x353542)

    // MARK: - Borders
    static let borderSubtle = Color.white.opacity(0.06)

    // MARK: - Text
    static let textPrimary   = Color.white.opacity(0.90)
    static let textSecondary = Color.white.opacity(0.55)
    static let textTertiary  = Color.white.opacity(0.35)

    // MARK: - Accents
    static let accentBlue  = Color(hex: 0x4A9EFF)
    static let accentGreen = Color(hex: 0x34D058)
    static let dangerRed   = Color(hex: 0xFF6B6B)

    // MARK: - Sunburst
    /// Brightness multiplier per depth level (deeper = darker)
    static let depthBrightnessFalloff: Double = 0.78
    /// Minimum angle in radians to render a segment
    static let minSegmentAngle: Double = 0.008 // ~0.5 degrees

    // MARK: - Layout
    static let sidebarWidth: CGFloat = 220
    static let bottomBarHeight: CGFloat = 56
    static let windowDefaultWidth: CGFloat = 1200
    static let windowDefaultHeight: CGFloat = 800

    // MARK: - Animation
    static let hoverDuration: Double = 0.15
    static let drillDownDuration: Double = 0.4

    /// Generate a hue for a sunburst segment using golden-ratio spacing for maximum
    /// visual distinction between siblings, with parent hue as the base offset.
    static func segmentColor(rank: Int, parentHue: Double, depth: Int) -> Color {
        let goldenRatio = 0.618033988749895
        let hue = (parentHue + Double(rank) * goldenRatio).truncatingRemainder(dividingBy: 1.0)
        let brightness = pow(depthBrightnessFalloff, Double(depth))
        return Color(
            hue: hue,
            saturation: 0.75,
            brightness: 0.92 * brightness
        )
    }
}
