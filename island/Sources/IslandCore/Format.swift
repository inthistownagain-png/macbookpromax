import Foundation

public enum Format {
    /// 65 -> "1:05", 3661 -> "1:01:01"
    public static func clock(_ seconds: TimeInterval) -> String {
        let s = seconds.isFinite ? max(0, Int(seconds)) : 0
        let (h, m, sec) = (s / 3600, s / 60 % 60, s % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    public static func percent(_ fraction: Double) -> String {
        "\(Int((min(max(fraction, 0), 1) * 100).rounded()))%"
    }

    /// Decimal units, as Finder shows them.
    public static func bytes(_ count: Double) -> String {
        var value = max(0, count)
        let units = ["B", "KB", "MB", "GB", "TB"]
        var i = 0
        while value >= 999.5, i < units.count - 1 { value /= 1000; i += 1 }
        return i == 0 || value >= 99.95
            ? String(format: "%.0f %@", value, units[i])
            : String(format: "%.1f %@", value, units[i])
    }

    /// 1234 -> "1.2K"
    public static func count(_ n: Int) -> String {
        switch abs(n) {
        case ..<1000: return "\(n)"
        case ..<999_950: return String(format: "%.1fK", Double(n) / 1e3)
        case ..<999_950_000: return String(format: "%.1fM", Double(n) / 1e6)
        default: return String(format: "%.1fB", Double(n) / 1e9)
        }
    }

    public static func minutes(_ m: Int) -> String {
        m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
    }
}
