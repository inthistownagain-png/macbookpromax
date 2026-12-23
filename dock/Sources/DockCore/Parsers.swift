import Foundation

/// Readers for the output of command-line tools that ship with macOS or that the user installed.
public struct BatteryStatus: Equatable, Sendable {
    public var percent: Int
    public var charging: Bool
    public var pluggedIn: Bool
    public var remaining: String?
    /// From `pmset -g batt`. nil on a Mac without a battery.
    public static func parse(_ out: String) -> BatteryStatus? {
        guard let line = out.split(separator: "\n").first(where: { $0.contains("InternalBattery") }),
              let r = line.range(of: #"\d+%"#, options: .regularExpression), let pct = Int(line[r].dropLast()) else { return nil }
        let time = line.range(of: #"\d+:\d\d(?= remaining)"#, options: .regularExpression).map { String(line[$0]) }
        return BatteryStatus(percent: pct, charging: line.contains("; charging"), pluggedIn: out.contains("'AC Power'"), remaining: time == "0:00" ? nil : time)
    }
}

public struct GitStatus: Equatable, Sendable {
    public var branch = "", ahead = 0, behind = 0, changed = 0, untracked = 0
    public init() {}
    /// From `git status --porcelain=v2 --branch`.
    public static func parse(_ out: String) -> GitStatus? {
        var s = GitStatus()
        for line in out.split(separator: "\n") {
            if line.hasPrefix("# branch.head ") { s.branch = String(line.dropFirst(14)) }
            else if line.hasPrefix("# branch.ab ") {
                let p = line.split(separator: " ")
                if p.count == 4 { s.ahead = abs(Int(p[2]) ?? 0); s.behind = abs(Int(p[3]) ?? 0) }
            }
            else if line.hasPrefix("1 ") || line.hasPrefix("2 ") || line.hasPrefix("u ") { s.changed += 1 }
            else if line.hasPrefix("? ") { s.untracked += 1 }
        }
        return s.branch.isEmpty ? nil : s
    }
}

public struct DevServer: Equatable, Hashable, Sendable {
    public var process: String
    public var port: Int
    public init(process: String, port: Int) { self.process = process; self.port = port }
    static let runtimes = ["node", "bun", "deno", "python", "ruby", "php", "java", "go", "nginx", "caddy", "postgres", "mysqld", "redis", "mongod", "vite", "next", "beam", "cargo", "dotnet", "docker"]
    /// From `lsof -nP -iTCP -sTCP:LISTEN -F cn`. Leaves out ordinary apps that happen to listen.
    public static func parse(_ out: String) -> [DevServer] {
        var name = "", found = Set<DevServer>()
        for line in out.split(separator: "\n") {
            if line.hasPrefix("c") { name = String(line.dropFirst()) }
            else if line.hasPrefix("n"), let port = line.split(separator: ":").last.flatMap({ Int($0) }),
                    runtimes.contains(where: { name.lowercased().hasPrefix($0) || name.lowercased().hasPrefix("com.\($0)") }) {
                found.insert(DevServer(process: name, port: port))
            }
        }
        return found.sorted { $0.port < $1.port }
    }
}

public struct Track: Equatable, Sendable {
    public var app: String, title: String, artist: String, playing: Bool
    /// From our AppleScript, which prints app, state, title and artist on separate lines.
    public static func parse(_ out: String) -> Track? {
        let l = out.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard l.count >= 4, !l[2].isEmpty else { return nil }
        return Track(app: l[0], title: l[2], artist: l[3], playing: l[1] == "playing")
    }
}

public enum GPULoad {
    /// From `ioreg -r -c IOAccelerator -d 1`.
    public static func parse(_ out: String) -> Int? {
        guard let r = out.range(of: #""Device Utilization %"=\d+"#, options: .regularExpression) else { return nil }
        return Int(out[r].split(separator: "=").last ?? "")
    }
}

public struct SimulatorDevice: Equatable, Identifiable, Sendable {
    public var id: String, name: String, booted: Bool
    /// From `xcrun simctl list devices available -j`. Running ones come first.
    public static func parse(_ json: Data) -> [SimulatorDevice] {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let byRuntime = root["devices"] as? [String: [[String: Any]]] else { return [] }
        return byRuntime.values.flatMap { $0 }.compactMap { d in
            guard let id = d["udid"] as? String, let name = d["name"] as? String else { return nil }
            return SimulatorDevice(id: id, name: name, booted: d["state"] as? String == "Booted")
        }.sorted { ($0.booted ? 0 : 1, $0.name) < ($1.booted ? 0 : 1, $1.name) }
    }
}

public enum ByteText {
    public static func short(_ b: Double) -> String {
        var v = max(0, b), i = 0
        let u = ["B", "KB", "MB", "GB", "TB"]
        while v >= 1000, i < u.count - 1 { v /= 1000; i += 1 }
        return String(format: i == 0 || v >= 100 ? "%.0f " : "%.1f ", v) + u[i]
    }
}
