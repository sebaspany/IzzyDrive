import Foundation

enum Formatting {
    static let metersPerSecondToMph = 2.23694
    static let metersPerSecondToKmh = 3.6

    static func duration(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%02d:%02d", minutes, seconds)
    }

    /// Speed value without unit, or "--" when unknown.
    static func speed(_ metersPerSecond: Double?, metric: Bool) -> String {
        guard let metersPerSecond else { return "--" }
        let value = metersPerSecond * (metric ? metersPerSecondToKmh : metersPerSecondToMph)
        return String(format: "%.0f", value)
    }

    /// "3 s" or "2.5 s".
    static func seconds(_ value: TimeInterval) -> String {
        value.rounded() == value ? String(format: "%.0f s", value) : String(format: "%.1f s", value)
    }

    static func speedUnit(metric: Bool) -> String { metric ? "km/h" : "mph" }

    /// Converts an mph threshold for display in the chosen unit.
    static func threshold(_ mph: Double, metric: Bool) -> String {
        let value = metric ? mph / metersPerSecondToMph * metersPerSecondToKmh : mph
        return String(format: "%.0f %@", value, speedUnit(metric: metric))
    }
}
