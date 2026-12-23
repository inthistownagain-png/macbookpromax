import Foundation

public enum Calculator {
    /// Evaluates + - * / % ^ and parentheses. Returns nil for anything it can't read.
    public static func evaluate(_ text: String) -> Double? {
        let cleaned = text.replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: ",", with: "")
        var p = Parser(chars: Array(cleaned.filter { !$0.isWhitespace }))
        guard let v = p.sum(), p.i == p.chars.count, v.isFinite else { return nil }
        return v
    }
    public static func format(_ v: Double) -> String {
        if v == v.rounded(), abs(v) < 1e15 { return String(format: "%.0f", v == 0 ? 0 : v) }
        return String(format: "%.10g", v)
    }

    private struct Parser {
        let chars: [Character]
        var i = 0
        var depth = 0
        init(chars: [Character]) { self.chars = chars }
        var peek: Character? { i < chars.count ? chars[i] : nil }
        mutating func eat(_ c: Character) -> Bool { if peek == c { i += 1; return true }; return false }
        mutating func sum() -> Double? {
            guard var v = product() else { return nil }
            while true {
                if eat("+") { guard let r = product() else { return nil }; v += r }
                else if eat("-") { guard let r = product() else { return nil }; v -= r }
                else { return v }
            }
        }
        mutating func product() -> Double? {
            guard var v = unary() else { return nil }
            while true {
                if eat("*") { guard let r = unary() else { return nil }; v *= r }
                else if eat("/") { guard let r = unary(), r != 0 else { return nil }; v /= r }
                else if eat("%") { guard let r = unary(), r != 0 else { return nil }; v = v.truncatingRemainder(dividingBy: r) }
                else { return v }
            }
        }
        // Binds looser than ^, so -2^2 is -4.
        mutating func unary() -> Double? {
            depth += 1; defer { depth -= 1 }
            guard depth < 200 else { return nil }
            if eat("-") { return unary().map { -$0 } }
            if eat("+") { return unary() }
            guard let b = atom() else { return nil }
            if eat("^") { guard let e = unary() else { return nil }; return pow(b, e) }
            return b
        }
        mutating func atom() -> Double? {
            if eat("(") { guard let v = sum(), eat(")") else { return nil }; return v }
            let start = i
            while let c = peek, c.isASCII, c.isNumber || c == "." { i += 1 }
            return i > start ? Double(String(chars[start..<i])) : nil
        }
    }
}

public struct UnitFamily: Sendable {
    public var name: String
    public var units: [String]
    let dimensions: [Dimension]
    public func convert(_ v: Double, from: Int, to: Int) -> Double {
        Measurement(value: v, unit: dimensions[from]).converted(to: dimensions[to]).value
    }
    nonisolated(unsafe) public static let all: [UnitFamily] = [
        .init(name: "Length", units: ["mm", "cm", "m", "km", "in", "ft", "yd", "mi"],
              dimensions: [UnitLength.millimeters, UnitLength.centimeters, UnitLength.meters, UnitLength.kilometers, UnitLength.inches, UnitLength.feet, UnitLength.yards, UnitLength.miles]),
        .init(name: "Weight", units: ["g", "kg", "oz", "lb"], dimensions: [UnitMass.grams, UnitMass.kilograms, UnitMass.ounces, UnitMass.pounds]),
        .init(name: "Temperature", units: ["°C", "°F", "K"], dimensions: [UnitTemperature.celsius, UnitTemperature.fahrenheit, UnitTemperature.kelvin]),
        .init(name: "Volume", units: ["ml", "L", "cup", "fl oz", "gal"], dimensions: [UnitVolume.milliliters, UnitVolume.liters, UnitVolume.cups, UnitVolume.fluidOunces, UnitVolume.gallons]),
        .init(name: "Speed", units: ["km/h", "mph", "m/s"], dimensions: [UnitSpeed.kilometersPerHour, UnitSpeed.milesPerHour, UnitSpeed.metersPerSecond]),
    ]
}

public enum Generator {
    /// Uses the system's secure random source and always includes each character type.
    public static func password(length: Int = 20) -> String {
        let sets = ["abcdefghijkmnopqrstuvwxyz", "ABCDEFGHJKLMNPQRSTUVWXYZ", "23456789", "!@#$%&*-_=+?"].map(Array.init)
        var rng = SystemRandomNumberGenerator()
        let n = max(length, sets.count)
        var out = sets.map { $0.randomElement(using: &rng)! }
        let all = sets.flatMap { $0 }
        while out.count < n { out.append(all.randomElement(using: &rng)!) }
        out.shuffle(using: &rng)
        return String(out)
    }
}

public enum TextTool: String, CaseIterable, Sendable {
    case upper = "UPPERCASE", lower = "lowercase", title = "Title Case", trim = "Trim lines", sort = "Sort lines"
    case unique = "Remove duplicates", json = "Format JSON", encode = "URL encode", decode = "URL decode"
    case base64 = "Base64 encode", unbase64 = "Base64 decode"

    /// nil when the text isn't valid input for the tool.
    public func apply(_ s: String) -> String? {
        let lines = s.components(separatedBy: "\n")
        switch self {
        case .upper: return s.uppercased()
        case .lower: return s.lowercased()
        case .title: return s.capitalized
        case .trim: return lines.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
        case .sort: return lines.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.joined(separator: "\n")
        case .unique: var seen = Set<String>(); return lines.filter { seen.insert($0).inserted }.joined(separator: "\n")
        case .json:
            guard let o = try? JSONSerialization.jsonObject(with: Data(s.utf8)),
                  let d = try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return nil }
            return String(decoding: d, as: UTF8.self)
        case .encode:
            return s.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"))
        case .decode: return s.removingPercentEncoding
        case .base64: return Data(s.utf8).base64EncodedString()
        case .unbase64:
            return Data(base64Encoded: s.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { String(data: $0, encoding: .utf8) }
        }
    }
    public static func counts(_ s: String) -> (characters: Int, words: Int, lines: Int) {
        (s.count, s.split(whereSeparator: \.isWhitespace).count, s.isEmpty ? 0 : s.components(separatedBy: "\n").count)
    }
}
