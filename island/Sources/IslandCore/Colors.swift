import Foundation

public struct PickedColor: Codable, Equatable, Hashable, Sendable {
    public var red: Double, green: Double, blue: Double
    public init(red: Double, green: Double, blue: Double) {
        func clamp(_ v: Double) -> Double { min(max(v, 0), 1) }
        self.red = clamp(red); self.green = clamp(green); self.blue = clamp(blue)
    }
    private var bytes: (Int, Int, Int) {
        (Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
    }
    public var hex: String { let b = bytes; return String(format: "#%02X%02X%02X", b.0, b.1, b.2) }
    public var rgb: String { let b = bytes; return "rgb(\(b.0), \(b.1), \(b.2))" }
    public var hsl: String {
        let hi = max(red, green, blue), lo = min(red, green, blue), d = hi - lo, l = (hi + lo) / 2
        var h = 0.0
        if d > 0 {
            if hi == red { h = ((green - blue) / d).truncatingRemainder(dividingBy: 6) }
            else if hi == green { h = (blue - red) / d + 2 }
            else { h = (red - green) / d + 4 }
            h *= 60
            if h < 0 { h += 360 }
        }
        let s = d == 0 ? 0 : d / (1 - abs(2 * l - 1))
        return "hsl(\(Int(h.rounded()) % 360), \(Int((s * 100).rounded()))%, \(Int((l * 100).rounded()))%)"
    }
    public static func remember(_ color: PickedColor, in recent: [PickedColor], limit: Int = 12) -> [PickedColor] {
        Array(([color] + recent.filter { $0.hex != color.hex }).prefix(limit))
    }
}
