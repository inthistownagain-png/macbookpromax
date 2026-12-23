import Foundation

/// Adds up token counts from the session logs that coding tools leave on this Mac.
/// Only the numbers and timestamps are kept. Prompts and code are never stored.
public struct TokenUsage: Equatable, Identifiable, Sendable {
    public var tool: String
    public var input = 0
    public var output = 0
    public var total: Int { input + output }
    public var id: String { tool }
    public init(tool: String) { self.tool = tool }
}

public enum AIUsage {
    /// Claude Code: one JSON object per line, with `message.usage`. The same message can be logged
    /// more than once as it streams, so the last copy of each id wins.
    public static func claude(lines: [Substring], since: Date) -> TokenUsage {
        var byMessage: [String: (Int, Int)] = [:]
        for line in lines where line.contains("\"usage\"") {
            guard let o = object(line), let d = date(o["timestamp"]), d >= since,
                  let m = o["message"] as? [String: Any], let u = m["usage"] as? [String: Any] else { continue }
            let input = int(u["input_tokens"]) + int(u["cache_creation_input_tokens"]) + int(u["cache_read_input_tokens"])
            byMessage[m["id"] as? String ?? UUID().uuidString] = (input, int(u["output_tokens"]))
        }
        var t = TokenUsage(tool: "Claude Code")
        for (i, o) in byMessage.values { t.input += i; t.output += o }
        return t
    }

    /// Codex: `token_count` events, where `last_token_usage` is the cost of one turn.
    public static func codex(lines: [Substring], since: Date) -> TokenUsage {
        var t = TokenUsage(tool: "Codex")
        for line in lines where line.contains("token_count") {
            guard let o = object(line), let d = date(o["timestamp"]), d >= since,
                  let p = o["payload"] as? [String: Any], p["type"] as? String == "token_count",
                  let info = p["info"] as? [String: Any], let u = info["last_token_usage"] as? [String: Any] else { continue }
            t.input += int(u["input_tokens"]); t.output += int(u["output_tokens"])
        }
        return t
    }

    /// Reads logs changed since `since` under the given home folder.
    public static func scan(home: URL, since: Date) -> [TokenUsage] {
        let sources: [(String, ([Substring], Date) -> TokenUsage)] = [(".claude/projects", claude), (".codex/sessions", codex)]
        return sources.compactMap { path, parse in
            let root = home.appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: root.path) else { return nil }
            var sum: TokenUsage?
            let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey])
            while let url = files?.nextObject() as? URL {
                guard url.pathExtension == "jsonl",
                      let m = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, m >= since,
                      let data = try? Data(contentsOf: url) else { continue }
                let part = parse(String(decoding: data, as: UTF8.self).split(separator: "\n"), since)
                if sum == nil { sum = part } else { sum!.input += part.input; sum!.output += part.output }
            }
            return sum ?? parse([], since)
        }
    }

    public static func short(_ n: Int) -> String {
        n >= 1_000_000 ? String(format: "%.1fM", Double(n) / 1e6) : n >= 1000 ? String(format: "%.0fK", Double(n) / 1000) : "\(n)"
    }
    private static func object(_ s: Substring) -> [String: Any]? { try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] }
    private static func int(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? 0 }
    private static func date(_ v: Any?) -> Date? { (v as? String).flatMap(TimeLogic.parseTimestamp) }
}
