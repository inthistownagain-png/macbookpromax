import Foundation

/// A brief message that appears beside the notch when something changes.
public enum SignKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case volume, brightness, capsLock, microphone, camera, connection, screenRecording, focus

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .volume: return "Volume"
        case .brightness: return "Brightness"
        case .capsLock: return "Caps Lock"
        case .microphone: return "Microphone in use"
        case .camera: return "Camera in use"
        case .connection: return "Connection"
        case .screenRecording: return "Screen recording"
        case .focus: return "Focus"
        }
    }
}

public struct Sign: Equatable, Sendable {
    public var kind: SignKind
    public var symbol: String
    public var text: String
    /// 0...1 when the sign shows a level bar.
    public var level: Double?

    public init(kind: SignKind, symbol: String, text: String, level: Double? = nil) {
        self.kind = kind
        self.symbol = symbol
        self.text = text
        self.level = level.map { min(max($0, 0), 1) }
    }

    public static func volume(_ level: Double, muted: Bool) -> Sign {
        let silent = muted || level <= 0
        let symbol = silent ? "speaker.slash.fill"
            : level < 0.34 ? "speaker.wave.1.fill"
            : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        return Sign(kind: .volume, symbol: symbol, text: muted ? "Muted" : Format.percent(level), level: muted ? 0 : level)
    }

    public static func brightness(_ level: Double) -> Sign {
        Sign(kind: .brightness, symbol: level < 0.5 ? "sun.min.fill" : "sun.max.fill",
             text: Format.percent(level), level: level)
    }

    public static func toggle(_ kind: SignKind, on: Bool) -> Sign {
        switch kind {
        case .capsLock:
            return Sign(kind: kind, symbol: on ? "capslock.fill" : "capslock", text: on ? "Caps On" : "Caps Off")
        case .microphone:
            return Sign(kind: kind, symbol: on ? "mic.fill" : "mic.slash", text: on ? "Mic in use" : "Mic off")
        case .camera:
            return Sign(kind: kind, symbol: on ? "video.fill" : "video.slash", text: on ? "Camera on" : "Camera off")
        case .connection:
            return Sign(kind: kind, symbol: on ? "wifi" : "wifi.slash", text: on ? "Online" : "Offline")
        case .screenRecording:
            return Sign(kind: kind, symbol: on ? "record.circle.fill" : "record.circle", text: on ? "Recording" : "Stopped")
        case .focus:
            return Sign(kind: kind, symbol: on ? "moon.fill" : "moon", text: on ? "Focus On" : "Focus Off")
        case .volume: return .volume(on ? 1 : 0, muted: !on)
        case .brightness: return .brightness(on ? 1 : 0)
        }
    }
}

/// Reports a value only when it differs from the last one. The first reading is
/// remembered silently, so launching the app does not flash a sign.
public struct ChangeDetector<Value: Equatable> {
    private var last: Value?
    public init() {}
    public mutating func changed(_ value: Value) -> Bool {
        defer { last = value }
        guard let last else { return false }
        return last != value
    }
}
