import AppKit
import Combine
import IslandCore

/// Follows Music and Spotify through Apple events. macOS 15.4 closed the private route to other apps' playback.
@MainActor
final class NowPlayingService: NSObject, ObservableObject {
    @Published private(set) var playback: Playback?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var isDenied = false
    private var isRefreshing = false
    private var needsRefresh = false

    func start() {
        for player in Player.allCases {
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(playerChanged), name: Notification.Name(player.notification), object: nil,
                suspensionBehavior: .deliverImmediately)
        }
        every(5) { [weak self] in self?.refresh() }
        refresh()
    }

    @objc private func playerChanged() { refresh() }

    func refresh() {
        guard !isRefreshing else { needsRefresh = true; return }
        // Asking a closed player would launch it.
        let running = Player.allCases.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.rawValue).isEmpty }
        guard !running.isEmpty else {
            if playback != nil { playback = nil; artwork = nil }
            return
        }
        isRefreshing = true
        Task {
            var found: [Playback] = []
            var denied = false
            for player in running {
                let result = await runTool("/usr/bin/osascript", ["-e", PlayerScript.status(player)])
                if result.errors.contains("-1743") { denied = true }
                if let p = PlayerScript.parse(String(decoding: result.output, as: UTF8.self), player: player, now: Date()) { found.append(p) }
            }
            let next = found.first(where: \.isPlaying) ?? found.first
            let isNewTrack = next?.track != playback?.track
            isDenied = denied && next == nil
            playback = next
            isRefreshing = false
            if isNewTrack {
                artwork = nil
                if let next, next.player == .music { await loadArtwork(for: next.track) }
            }
            if needsRefresh { needsRefresh = false; refresh() }
        }
    }

    func send(_ command: PlayerScript.Command) {
        guard let player = playback?.player else { return }
        Task {
            _ = await runTool("/usr/bin/osascript", ["-e", PlayerScript.command(command, player: player)])
            refresh()
        }
    }

    /// Only Music hands over artwork locally; Spotify gives a web address, which would mean another internet request.
    private func loadArtwork(for track: Track) async {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(appName)-artwork")
        try? FileManager.default.removeItem(at: file)
        let script = """
        tell application id "com.apple.Music" to set d to raw data of artwork 1 of current track
        set f to open for access POSIX file "\(file.path)" with write permission
        write d to f
        close access f
        """
        _ = await runTool("/usr/bin/osascript", ["-e", script])
        if playback?.track == track, let data = try? Data(contentsOf: file) { artwork = NSImage(data: data) }
    }
}

@MainActor
final class LyricsService: ObservableObject {
    enum State: Equatable { case idle, loading, synced([LyricLine]), plain(String), none, failed }
    @Published private(set) var state: State = .idle
    private var current: Track?

    /// Called only while the Lyrics page is showing.
    func load(_ track: Track?, retry: Bool = false) {
        guard retry || track != current else { return }
        current = track
        guard let track, let url = LRCLIB.url(for: track) else { state = track == nil ? .idle : .none; return }
        state = .loading
        Task {
            var request = URLRequest(url: url, timeoutInterval: 15)
            request.setValue("\(appName)/0.1", forHTTPHeaderField: "User-Agent")
            let result = await Self.fetch(request)
            if current == track { state = result }
        }
    }

    private static func fetch(_ request: URLRequest) async -> State {
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return .failed }
        if status == 404 { return .none }
        guard status == 200, let reply = try? JSONDecoder().decode(LyricsResponse.self, from: data) else { return .failed }
        if let synced = reply.syncedLyrics, case let lines = LRC.parse(synced), !lines.isEmpty { return .synced(lines) }
        if let plain = reply.plainLyrics, !plain.isEmpty { return .plain(plain) }
        return .none
    }
}
