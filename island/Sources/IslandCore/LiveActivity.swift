import Foundation

public enum ActivityKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case timer, meeting, download, charging, headphones, playback
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .timer: return "Timers"
        case .meeting: return "Next meeting"
        case .download: return "Downloads"
        case .charging: return "Charging"
        case .headphones: return "Headphones"
        case .playback: return "Playback"
        }
    }
    public var tab: IslandTab {
        switch self {
        case .timer: return .timer
        case .meeting: return .upNext
        case .download: return .downloads
        case .charging: return .battery
        case .headphones: return .devices
        case .playback: return .nowPlaying
        }
    }
}

public struct LiveActivity: Equatable, Sendable {
    public var kind: ActivityKind
    public var symbol: String
    public var text: String
    public var progress: Double?
    /// Short-lived activities (charger plugged in, headphones connected) set this.
    public var expires: Date?

    public init(kind: ActivityKind, symbol: String, text: String, progress: Double? = nil, expires: Date? = nil) {
        self.kind = kind
        self.symbol = symbol
        self.text = text
        self.progress = progress
        self.expires = expires
    }
}

public enum ActivityArbiter {
    /// Short-lived news wins, then the fixed order of `ActivityKind`.
    public static func pick(from activities: [LiveActivity], enabled: Set<ActivityKind>, now: Date) -> LiveActivity? {
        let order = ActivityKind.allCases
        func rank(_ a: LiveActivity) -> (Int, Int) {
            (a.expires == nil ? 1 : 0, order.firstIndex(of: a.kind) ?? order.count)
        }
        return activities
            .filter { enabled.contains($0.kind) && ($0.expires.map { $0 > now } ?? true) }
            .min { rank($0) < rank($1) }
    }
}
