import Foundation

public struct DownloadItem: Equatable, Identifiable, Sendable {
    public var path: String
    public var name: String
    public var bytes: Int64
    public var total: Int64?
    public var date: Date
    public var inProgress: Bool
    public var id: String { path }
    public var progress: Double? {
        guard inProgress, let total, total > 0 else { return nil }
        return min(1, Double(bytes) / Double(total))
    }
    public init(path: String, name: String, bytes: Int64, total: Int64? = nil, date: Date, inProgress: Bool) {
        self.path = path; self.name = name; self.bytes = bytes; self.total = total; self.date = date; self.inProgress = inProgress
    }
}

public enum DownloadRules {
    /// Endings browsers give unfinished files: Safari, Chromium, Firefox.
    static let partial = ["download", "crdownload", "part"]

    public static func finalName(ofPartial file: String) -> String? {
        let ns = file as NSString
        guard partial.contains(ns.pathExtension.lowercased()) else { return nil }
        let base = ns.deletingPathExtension
        return base.hasPrefix("Unconfirmed ") ? "Download" : base
    }

    /// Safari keeps an Info.plist with both sizes inside its .download folder.
    public static func safariProgress(_ plist: Data) -> (done: Int64, total: Int64?)? {
        guard let root = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any],
              let done = (root["DownloadEntryProgressBytesSoFar"] as? NSNumber)?.int64Value else { return nil }
        let total = (root["DownloadEntryProgressTotalToLoad"] as? NSNumber)?.int64Value
        return (done, total.flatMap { $0 > 0 ? $0 : nil })
    }
}
