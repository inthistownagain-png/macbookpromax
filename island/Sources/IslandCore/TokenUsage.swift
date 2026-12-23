import Foundation

public enum AITool: String, CaseIterable, Sendable {
    case claudeCode = "Claude Code"
    case codex = "Codex"
}

public struct UsageEntry: Equatable, Sendable {
    public var tool: AITool
    public var date: Date
    public var input: Int
    public var output: Int
    public var cached: Int
    /// The same reply can be logged several times; entries with one key count once.
    public var key: String?
    public var total: Int { input + output + cached }
}

public struct UsageTotals: Equatable, Sendable {
    public var today = 0
    public var week = 0
    public init() {}
}

/// Reads token counts from the logs these tools keep on this Mac. Message text is never kept.
public enum TokenUsage {
    public static func parse(line: String, tool: AITool, fallbackKey: String? = nil) -> UsageEntry? {
        // Cheap test first: most log lines carry no counts.
        guard line.contains(tool == .claudeCode ? "\"usage\"" : "\"token_count\""),
              let root = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
              let stamp = root["timestamp"] as? String, let date = parseDate(stamp) else { return nil }
        func int(_ d: [String: Any], _ k: String) -> Int { (d[k] as? NSNumber)?.intValue ?? 0 }

        switch tool {
        case .claudeCode:
            guard let message = root["message"] as? [String: Any], let usage = message["usage"] as? [String: Any] else { return nil }
            let key = (message["id"] as? String).map { $0 + "|" + (root["requestId"] as? String ?? "") }
            return UsageEntry(tool: tool, date: date, input: int(usage, "input_tokens"), output: int(usage, "output_tokens"),
                              cached: int(usage, "cache_creation_input_tokens") + int(usage, "cache_read_input_tokens"),
                              key: key ?? fallbackKey)
        case .codex:
            guard let payload = root["payload"] as? [String: Any], payload["type"] as? String == "token_count",
                  let info = payload["info"] as? [String: Any], let last = info["last_token_usage"] as? [String: Any] else { return nil }
            // Codex counts cached tokens inside input_tokens.
            let cached = int(last, "cached_input_tokens")
            return UsageEntry(tool: tool, date: date, input: max(0, int(last, "input_tokens") - cached),
                              output: int(last, "output_tokens"), cached: cached, key: fallbackKey)
        }
    }

    static func parseDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    /// "Week" is the last seven days, today included.
    public static func totals(_ entries: [UsageEntry], now: Date, calendar: Calendar = .current) -> [AITool: UsageTotals] {
        let today = calendar.startOfDay(for: now)
        let weekStart = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        var byKey: [String: UsageEntry] = [:]
        var unique: [UsageEntry] = []
        for e in entries {
            guard let key = e.key else { unique.append(e); continue }
            // While a reply streams, later log lines carry larger counts.
            if let old = byKey[key], old.total >= e.total { continue }
            byKey[key] = e
        }
        unique += byKey.values
        var result: [AITool: UsageTotals] = [:]
        for e in unique where e.date >= weekStart && e.date <= now {
            result[e.tool, default: UsageTotals()].week += e.total
            if e.date >= today { result[e.tool, default: UsageTotals()].today += e.total }
        }
        return result
    }
}
