import Foundation

public struct LyricLine: Equatable, Sendable {
    public var time: TimeInterval
    public var text: String
    public init(time: TimeInterval, text: String) { self.time = time; self.text = text }
}

public enum LRC {
    /// Parses "[01:02.50] words". One line may carry several times. Tags such as [ar:...] are skipped,
    /// except [offset:ms], where a positive value makes the words appear sooner.
    public static func parse(_ source: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        var offset: TimeInterval = 0
        for raw in source.split(whereSeparator: \.isNewline) {
            var rest = raw.trimmingCharacters(in: .whitespaces)[...]
            var times: [TimeInterval] = []
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let t = time(tag) {
                    times.append(t)
                } else if tag.lowercased().hasPrefix("offset:"),
                          let ms = Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces)) {
                    offset = ms / 1000
                } else if times.isEmpty, !tag.contains(":") {
                    break
                }
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            lines += times.map { LyricLine(time: $0, text: text) }
        }
        return lines.map { LyricLine(time: max(0, $0.time - offset), text: $0.text) }.sorted { $0.time < $1.time }
    }

    private static func time(_ tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let m = Int(parts[0]), let s = Double(parts[1]), m >= 0, s >= 0, s < 60 else { return nil }
        return Double(m) * 60 + s
    }

    /// The last line whose time has passed.
    public static func currentIndex(in lines: [LyricLine], at position: TimeInterval) -> Int? {
        var (lo, hi) = (0, lines.count)
        while lo < hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= position { lo = mid + 1 } else { hi = mid }
        }
        return lo == 0 ? nil : lo - 1
    }
}

public struct LyricsResponse: Decodable, Equatable, Sendable {
    public var instrumental: Bool?
    public var plainLyrics: String?
    public var syncedLyrics: String?
}

public enum LRCLIB {
    /// Sends title, artist and length, and nothing else.
    public static func url(for track: Track) -> URL? {
        guard !track.title.isEmpty, !track.artist.isEmpty else { return nil }
        var c = URLComponents(string: "https://lrclib.net/api/get")!
        c.queryItems = [URLQueryItem(name: "track_name", value: track.title),
                        URLQueryItem(name: "artist_name", value: track.artist)]
        if track.duration > 0 {
            c.queryItems?.append(URLQueryItem(name: "duration", value: String(Int(track.duration.rounded()))))
        }
        // URLComponents leaves "+" alone, and servers read it as a space.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url
    }
}
