import Foundation

/// The macOS Dock settings we change, saved so they can be put back exactly.
/// `nil` means the key was not set, and restoring deletes it again.
public struct SystemDockSnapshot: Codable, Equatable, Sendable {
    public var autohide: Bool?
    public var autohideDelay: Double?
    public var autohideTime: Double?
    public var minimizeEffect: String?
    public init(autohide: Bool? = nil, autohideDelay: Double? = nil, autohideTime: Double? = nil, minimizeEffect: String? = nil) {
        self.autohide = autohide; self.autohideDelay = autohideDelay
        self.autohideTime = autohideTime; self.minimizeEffect = minimizeEffect
    }
    /// A delay this long means the pointer never brings the macOS Dock back.
    public static let hiddenDelay = 100_000.0
    public static func hidden(effect: MinimizeEffect) -> SystemDockSnapshot {
        SystemDockSnapshot(autohide: true, autohideDelay: hiddenDelay, autohideTime: 0, minimizeEffect: effect.rawValue)
    }
    /// True when this is our own hidden state. That must never be saved as the user's original.
    public var isOurs: Bool { autohideDelay == Self.hiddenDelay }
}

/// Reads the `persistent-apps` and `persistent-others` lists from the macOS Dock's preferences.
public enum SystemDockImport {
    public static func paths(_ tiles: [[String: Any]]) -> [String] {
        tiles.compactMap { tile in
            guard let data = tile["tile-data"] as? [String: Any],
                  let file = data["file-data"] as? [String: Any],
                  let string = file["_CFURLString"] as? String else { return nil }
            let path = string.hasPrefix("file://") ? URL(string: string)?.path ?? "" : string
            guard !path.isEmpty else { return nil }
            return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        }
    }
}
