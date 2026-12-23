import Foundation

public struct CPUTicks: Equatable, Sendable {
    public var busy: UInt64
    public var idle: UInt64
    public init(busy: UInt64, idle: UInt64) { self.busy = busy; self.idle = idle }

    /// Share of time spent busy since an earlier reading.
    public func load(since old: CPUTicks) -> Double {
        guard busy >= old.busy, idle >= old.idle else { return 0 } // counters wrapped
        let b = Double(busy - old.busy), i = Double(idle - old.idle)
        return b + i > 0 ? b / (b + i) : 0
    }
}

public struct ByteRate: Sendable {
    private var last: (bytes: UInt64, at: Date)?
    public init() {}
    /// Bytes per second since the previous reading.
    public mutating func update(_ bytes: UInt64, at now: Date) -> Double {
        defer { last = (bytes, now) }
        guard let last, bytes >= last.bytes else { return 0 }
        let dt = now.timeIntervalSince(last.at)
        return dt > 0 ? Double(bytes - last.bytes) / dt : 0
    }
}
