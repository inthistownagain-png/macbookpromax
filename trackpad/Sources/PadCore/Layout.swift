import Foundation

public enum SystemAction: String, Codable, CaseIterable, Sendable {
    case playPause, nextTrack, previousTrack, mute
    case missionControl, showDesktop, lockScreen, screenshotArea

    public var title: String {
        switch self {
        case .playPause: return "Play or pause"
        case .nextTrack: return "Next track"
        case .previousTrack: return "Previous track"
        case .mute: return "Mute"
        case .missionControl: return "Mission Control"
        case .showDesktop: return "Show desktop"
        case .lockScreen: return "Lock screen"
        case .screenshotArea: return "Screenshot an area"
        }
    }
}

public enum PadAction: Hashable, Sendable {
    case none
    case keys(KeyStroke)
    case system(SystemAction)
    case openApp(String)
    case openURL(String)
    case shortcut(String)
    case text(String)
}

/// Stored as {"type": "keys", "value": "cmd+z"}.
extension PadAction: Codable {
    private enum Key: String, CodingKey { case type, value }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        let type = try container.decode(String.self, forKey: .type)
        func string() throws -> String { try container.decode(String.self, forKey: .value) }
        switch type {
        case "none": self = .none
        case "keys": self = .keys(try container.decode(KeyStroke.self, forKey: .value))
        case "system": self = .system(try container.decode(SystemAction.self, forKey: .value))
        case "openApp": self = .openApp(try string())
        case "openURL": self = .openURL(try string())
        case "shortcut": self = .shortcut(try string())
        case "text": self = .text(try string())
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: container,
                                                   debugDescription: "Unknown action \"\(type)\"")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        func put(_ type: String, _ value: String?) throws {
            try container.encode(type, forKey: .type)
            try container.encodeIfPresent(value, forKey: .value)
        }
        switch self {
        case .none: try put("none", nil)
        case .keys(let stroke): try put("keys", stroke.text)
        case .system(let action): try put("system", action.rawValue)
        case .openApp(let id): try put("openApp", id)
        case .openURL(let url): try put("openURL", url)
        case .shortcut(let name): try put("shortcut", name)
        case .text(let text): try put("text", text)
        }
    }
}

public enum SliderTarget: Codable, Hashable, Sendable {
    case volume, brightness
    case zoom, undoRedo, trackPosition
    case keys(decrease: KeyStroke, increase: KeyStroke)

    /// Travel per step, as a share of the edge. Nil means the value follows the finger continuously.
    public var stepSize: Double? {
        switch self {
        case .volume, .brightness: return nil
        case .trackPosition: return 0.05
        case .zoom, .undoRedo: return 0.08
        case .keys: return 0.06
        }
    }

    public var title: String {
        switch self {
        case .volume: return "Volume"
        case .brightness: return "Brightness"
        case .zoom: return "Zoom"
        case .undoRedo: return "Undo and redo"
        case .trackPosition: return "Track position"
        case .keys(let decrease, let increase): return "\(decrease.symbols)  \(increase.symbols)"
        }
    }
}

public struct SliderBinding: Codable, Hashable, Sendable {
    public var target: SliderTarget
    public var sensitivity: Double
    public var inverted: Bool

    public init(_ target: SliderTarget, sensitivity: Double = 1, inverted: Bool = false) {
        self.target = target
        self.sensitivity = sensitivity
        self.inverted = inverted
    }
}

public struct PadButton: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var label: String
    public var action: PadAction

    public init(_ label: String, _ action: PadAction, id: UUID = UUID()) {
        self.id = id
        self.label = label
        self.action = action
    }
}

public struct ShapeGesture: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var samples: [[PadPoint]]
    public var action: PadAction

    public init(name: String, samples: [[PadPoint]], action: PadAction, id: UUID = UUID()) {
        self.id = id
        self.name = name
        self.samples = samples
        self.action = action
    }
}

public struct PadLayout: Codable, Equatable, Identifiable, Sendable {
    public static let maxButtons = 8

    public var id: UUID
    public var name: String
    public var left: SliderBinding?
    public var right: SliderBinding?
    public var bottom: SliderBinding?
    public var buttons: [PadButton]
    public var gestures: [ShapeGesture]

    public init(name: String, left: SliderBinding? = nil, right: SliderBinding? = nil,
                bottom: SliderBinding? = nil, buttons: [PadButton] = [],
                gestures: [ShapeGesture] = [], id: UUID = UUID()) {
        self.id = id
        self.name = name
        self.left = left
        self.right = right
        self.bottom = bottom
        self.buttons = buttons
        self.gestures = gestures
    }

    public subscript(edge: PadEdge) -> SliderBinding? {
        get {
            switch edge {
            case .left: return left
            case .right: return right
            case .bottom: return bottom
            }
        }
        set {
            switch edge {
            case .left: left = newValue
            case .right: right = newValue
            case .bottom: bottom = newValue
            }
        }
    }

    /// Actions that reach beyond a key press, shown before an imported layout is accepted.
    public var actionsToReview: [PadAction] {
        (buttons.map(\.action) + gestures.map(\.action)).filter {
            switch $0 {
            case .openApp, .openURL, .shortcut, .text: return true
            case .none, .keys, .system: return false
            }
        }
    }
}
