import Foundation

enum ByteFormatter {
    private static let units: [(String, UInt64)] = [
        ("TB", 1_099_511_627_776),
        ("GB", 1_073_741_824),
        ("MB", 1_048_576),
        ("KB", 1_024),
    ]

    static func format(_ bytes: UInt64) -> String {
        if bytes == 0 { return "0 KB" }
        for (unit, threshold) in units {
            if bytes >= threshold {
                let value = Double(bytes) / Double(threshold)
                if value >= 100 {
                    return String(format: "%.0f %@", value, unit)
                } else if value >= 10 {
                    return String(format: "%.1f %@", value, unit)
                } else {
                    return String(format: "%.2f %@", value, unit)
                }
            }
        }
        return "\(bytes) B"
    }
}
