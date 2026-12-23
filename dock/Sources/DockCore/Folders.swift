import Foundation

public struct FolderEntry: Equatable, Identifiable, Sendable {
    public var url: URL
    public var date: Date
    public var isDirectory: Bool
    public var id: String { url.path }
    public var name: String { url.lastPathComponent }
    public init(url: URL, date: Date, isDirectory: Bool) { self.url = url; self.date = date; self.isDirectory = isDirectory }
}

public struct FolderDay: Equatable, Identifiable, Sendable {
    public var day: Date
    public var entries: [FolderEntry]
    public var id: Date { day }
}

public struct ActiveDownload: Equatable, Sendable {
    public var name: String
    /// nil when the browser doesn't record a total.
    public var fraction: Double?
}

public enum FolderListing {
    static let partial: Set<String> = ["download", "crdownload", "part", "opdownload"]

    /// Newest first, hidden files left out.
    public static func read(_ folder: URL) -> [FolderEntry] {
        let keys: Set<URLResourceKey> = [.addedToDirectoryDateKey, .contentModificationDateKey, .isDirectoryKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])) ?? []
        return urls.map { url in
            let v = try? url.resourceValues(forKeys: keys)
            return FolderEntry(url: url, date: v?.addedToDirectoryDate ?? v?.contentModificationDate ?? .distantPast, isDirectory: v?.isDirectory ?? false)
        }.sorted { $0.date > $1.date }
    }

    public static func byDay(_ entries: [FolderEntry], matching query: String = "", calendar: Calendar = .current) -> [FolderDay] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let found = q.isEmpty ? entries : entries.filter { $0.name.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        return Dictionary(grouping: found) { calendar.startOfDay(for: $0.date) }
            .map { FolderDay(day: $0.key, entries: $0.value.sorted { $0.date > $1.date }) }
            .sorted { $0.day > $1.day }
    }

    public static func downloads(in entries: [FolderEntry]) -> [ActiveDownload] {
        entries.filter { partial.contains($0.url.pathExtension.lowercased()) }.map { e in
            ActiveDownload(name: e.url.deletingPathExtension().lastPathComponent, fraction: safariFraction(e.url))
        }
    }

    /// Safari keeps its byte counts inside the `.download` package.
    static func safariFraction(_ url: URL) -> Double? {
        guard let data = try? Data(contentsOf: url.appendingPathComponent("Info.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let done = (plist["DownloadEntryProgressBytesSoFar"] as? NSNumber)?.doubleValue,
              let total = (plist["DownloadEntryProgressTotalToLoad"] as? NSNumber)?.doubleValue, total > 0 else { return nil }
        return min(1, max(0, done / total))
    }
}
