import Foundation

/// Stored as an end date while running, so it stays right across sleep and relaunch.
public struct CountdownTimer: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var label: String
    public private(set) var duration: TimeInterval
    public private(set) var endDate: Date?
    private var pausedRemaining: TimeInterval
    public private(set) var hasRung = false

    public init(id: UUID = UUID(), label: String = "", duration: TimeInterval, now: Date) {
        self.id = id
        self.label = label
        self.duration = duration
        self.pausedRemaining = duration
        self.endDate = now.addingTimeInterval(duration)
    }

    public var isRunning: Bool { endDate != nil }

    public func remaining(at now: Date) -> TimeInterval {
        max(0, endDate?.timeIntervalSince(now) ?? pausedRemaining)
    }
    public func progress(at now: Date) -> Double {
        duration > 0 ? 1 - remaining(at: now) / duration : 1
    }
    public mutating func pause(at now: Date) {
        guard isRunning else { return }
        pausedRemaining = remaining(at: now)
        endDate = nil
    }
    public mutating func resume(at now: Date) {
        guard !isRunning, pausedRemaining > 0 else { return }
        endDate = now.addingTimeInterval(pausedRemaining)
    }
    public mutating func add(_ seconds: TimeInterval, at now: Date) {
        let left = max(1, remaining(at: now) + seconds)
        duration = max(left, duration + seconds)
        if isRunning { endDate = now.addingTimeInterval(left) } else { pausedRemaining = left }
        hasRung = false
    }
    /// True exactly once, the first time it is asked after the end.
    public mutating func ringIfNeeded(at now: Date) -> Bool {
        guard !hasRung, isRunning, remaining(at: now) <= 0 else { return false }
        hasRung = true
        endDate = nil
        pausedRemaining = 0
        return true
    }
}
