import Foundation

public enum Player: String, CaseIterable, Codable, Sendable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"

    public var name: String { self == .music ? "Music" : "Spotify" }
    /// Posted by the player to every app when playback changes.
    public var notification: String {
        self == .music ? "com.apple.Music.playerInfo" : "com.spotify.client.PlaybackStateChanged"
    }
}

public struct Track: Equatable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    public var duration: TimeInterval
    public init(title: String, artist: String, album: String = "", duration: TimeInterval = 0) {
        self.title = title; self.artist = artist; self.album = album; self.duration = duration
    }
}

public struct Playback: Equatable, Sendable {
    public var player: Player
    public var track: Track
    public var isPlaying: Bool
    private var position: TimeInterval
    private var readAt: Date

    public init(player: Player, track: Track, isPlaying: Bool, position: TimeInterval, readAt: Date) {
        self.player = player; self.track = track; self.isPlaying = isPlaying
        self.position = position; self.readAt = readAt
    }

    /// Moves forward on its own between readings.
    public func position(at now: Date) -> TimeInterval {
        let p = isPlaying ? position + now.timeIntervalSince(readAt) : position
        return min(max(0, p), track.duration > 0 ? track.duration : .infinity)
    }
}

public enum PlayerScript {
    private static let separator = "\u{1F}"

    public static func status(_ player: Player) -> String {
        """
        tell application id "\(player.rawValue)"
        if player state is stopped then return ""
        set s to character id 31
        set t to current track
        return (name of t) & s & (artist of t) & s & (album of t) & s & (duration of t as text) & s & (player position as text) & s & (player state as text)
        end tell
        """
    }

    public static func parse(_ output: String, player: Player, now: Date) -> Playback? {
        let f = output.trimmingCharacters(in: .newlines).components(separatedBy: separator)
        guard f.count == 6, !f[0].isEmpty else { return nil }
        // AppleScript writes numbers with the user's decimal separator.
        func number(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        let length = number(f[3])
        let track = Track(title: f[0], artist: f[1], album: f[2],
                          duration: player == .spotify ? length / 1000 : length) // Spotify reports milliseconds
        return Playback(player: player, track: track, isPlaying: f[5] == "playing", position: number(f[4]), readAt: now)
    }

    public enum Command: Equatable, Sendable { case playPause, next, previous, seek(TimeInterval) }

    public static func command(_ command: Command, player: Player) -> String {
        let action: String
        switch command {
        case .playPause: action = "playpause"
        case .next: action = "next track"
        case .previous: action = "previous track"
        case .seek(let t): action = "set player position to \(max(0, Int(t)))"
        }
        return "tell application id \"\(player.rawValue)\" to \(action)"
    }
}
