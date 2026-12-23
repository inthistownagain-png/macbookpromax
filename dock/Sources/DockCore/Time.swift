import Foundation

/// A stopwatch that survives quitting, because it stores times instead of ticks.
public struct RunningClock: Codable, Equatable, Sendable {
    public var startedAt: Date?
    public var banked: Double = 0
    public init() {}
    public var isRunning: Bool { startedAt != nil }
    public func elapsed(at now: Date) -> Double { banked + (startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0) }
    public mutating func toggle(at now: Date) {
        if startedAt != nil { banked = elapsed(at: now); startedAt = nil } else { startedAt = now }
    }
}

public enum PomodoroPhase: String, Sendable { case focus = "Focus", rest = "Break", longRest = "Long break" }

public enum TimeLogic {
    public static func clockText(_ seconds: Double) -> String {
        let s = Int(max(0, seconds).rounded(.down))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Four 25-minute focus blocks with 5-minute breaks, the last break being 15 minutes.
    public static func pomodoro(elapsed: Double) -> (phase: PomodoroPhase, remaining: Double, fraction: Double, round: Int) {
        let blocks: [(PomodoroPhase, Double)] = [(.focus, 25), (.rest, 5), (.focus, 25), (.rest, 5), (.focus, 25), (.rest, 5), (.focus, 25), (.longRest, 15)]
        let cycle = blocks.reduce(0) { $0 + $1.1 * 60 }
        var t = max(0, elapsed).truncatingRemainder(dividingBy: cycle)
        for (i, b) in blocks.enumerated() {
            let length = b.1 * 60
            if t < length { return (b.0, length - t, t / length, i / 2 + 1) }
            t -= length
        }
        return (.focus, 25 * 60, 0, 1)
    }

    public static func daysUntil(_ date: Date, from now: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }

    public static func fraction(of unit: Calendar.Component, at now: Date, calendar: Calendar = .current) -> Double {
        guard let i = calendar.dateInterval(of: unit, for: now), i.duration > 0 else { return 0 }
        return now.timeIntervalSince(i.start) / i.duration
    }

    /// 0 is a new moon, 0.5 a full moon. Uses the mean lunar month, so it can be off by several hours.
    public static func moonPhase(at date: Date) -> Double {
        let knownNewMoon = 947_182_440.0 // 2000-01-06 18:14 UTC
        let month = 29.530588853 * 86_400
        let p = ((date.timeIntervalSince1970 - knownNewMoon) / month).truncatingRemainder(dividingBy: 1)
        return p < 0 ? p + 1 : p
    }

    public static func moon(at date: Date) -> (name: String, symbol: String, lit: Double) {
        let p = moonPhase(at: date)
        let names = ["New Moon", "Waxing Crescent", "First Quarter", "Waxing Gibbous", "Full Moon", "Waning Gibbous", "Last Quarter", "Waning Crescent"]
        let symbols = ["moonphase.new.moon", "moonphase.waxing.crescent", "moonphase.first.quarter", "moonphase.waxing.gibbous",
                       "moonphase.full.moon", "moonphase.waning.gibbous", "moonphase.last.quarter", "moonphase.waning.crescent"]
        let i = Int((p * 8).rounded()) % 8
        return (names[i], symbols[i], (1 - cos(2 * .pi * p)) / 2)
    }

    /// Four seconds in, four held, six out.
    public static func breath(elapsed: Double) -> (word: String, fullness: Double) {
        let t = max(0, elapsed).truncatingRemainder(dividingBy: 14)
        if t < 4 { return ("Breathe in", t / 4) }
        if t < 8 { return ("Hold", 1) }
        return ("Breathe out", 1 - (t - 8) / 6)
    }

    /// Reads Unix seconds, Unix milliseconds, or an ISO 8601 date.
    public static func parseTimestamp(_ text: String) -> Date? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let n = Double(t), n.isFinite { return Date(timeIntervalSince1970: abs(n) >= 100_000_000_000 ? n / 1000 : n) }
        let f = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds], [.withFullDate]] {
            f.formatOptions = options
            if let d = f.date(from: t) { return d }
        }
        return nil
    }
}
