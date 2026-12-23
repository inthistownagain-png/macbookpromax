import AppKit
import Combine
import IslandCore

/// Points at files where they are; nothing is copied or moved.
@MainActor
final class ShelfService: ObservableObject {
    struct Item: Codable, Identifiable, Equatable {
        var id = UUID()
        var bookmark: Data
        /// Follows the file when it is renamed or moved.
        var url: URL? {
            var stale = false
            return try? URL(resolvingBookmarkData: bookmark, options: .withoutUI, relativeTo: nil, bookmarkDataIsStale: &stale)
        }
    }
    @Published private(set) var items: [Item] { didSet { try? store.save(items, "shelf") } }
    private let store: JSONStore

    init(store: JSONStore) {
        self.store = store
        items = store.load([Item].self, "shelf") ?? []
    }
    func add(_ urls: [URL]) {
        let known = Set(items.compactMap { $0.url?.standardizedFileURL })
        items += urls.filter { $0.isFileURL && !known.contains($0.standardizedFileURL) }
            .compactMap { try? $0.bookmarkData() }.map { Item(bookmark: $0) }
    }
    func remove(_ id: UUID) { items.removeAll { $0.id == id } }
    func clear() { items = [] }
    func airDrop() {
        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: items.compactMap(\.url))
    }
}

@MainActor
final class ClipboardService: ObservableObject {
    @Published private(set) var history: ClipboardHistory
    private let store: JSONStore
    private var changeCount = NSPasteboard.general.changeCount

    init(store: JSONStore) {
        self.store = store
        history = ClipboardHistory(pinned: store.load([Clip].self, "pins") ?? [])
    }

    /// macOS sends no notice when something is copied, so the change counter is checked instead.
    func poll(enabled: Bool) {
        let board = NSPasteboard.general
        guard board.changeCount != changeCount else { return }
        changeCount = board.changeCount
        guard enabled, !ClipboardHistory.isPrivate(types: (board.types ?? []).map(\.rawValue)),
              let text = board.string(forType: .string) else { return }
        history.add(text, at: Date())
    }
    func copy(_ clip: Clip) { copyToPasteboard(clip.text) }
    func togglePin(_ id: UUID) { history.togglePin(id); savePins() }
    func remove(_ id: UUID) { history.remove(id); savePins() }
    func clear() { history.clearUnpinned() }

    /// Only pins reach the disk. The rest is forgotten on quit.
    private func savePins() { try? store.save(history.clips.filter(\.pinned), "pins") }
}

@MainActor
final class DownloadsService: ObservableObject {
    @Published private(set) var items: [DownloadItem] = []
    @Published private(set) var isDenied = false
    private var isRefreshing = false
    private var finished: LiveActivity?

    var activity: LiveActivity? {
        if let item = items.first(where: \.inProgress) {
            return LiveActivity(kind: .download, symbol: "arrow.down.circle",
                                text: item.progress.map(Format.percent) ?? Format.bytes(Double(item.bytes)), progress: item.progress)
        }
        return finished
    }

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        Task {
            let found = await Task.detached(priority: .utility) { Self.scan() }.value
            isRefreshing = false
            isDenied = found == nil
            guard let found, found != items else { return }
            let partial = Set(items.filter(\.inProgress).map(\.name))
            if found.contains(where: { !$0.inProgress && partial.contains($0.name) }) {
                finished = LiveActivity(kind: .download, symbol: "checkmark.circle.fill", text: "Saved", expires: Date() + 5)
            }
            items = found
        }
    }

    /// The 30 newest files, or nil when the folder may not be read.
    nonisolated private static func scan() -> [DownloadItem]? {
        let keys: Set<URLResourceKey> = [.addedToDirectoryDateKey, .contentModificationDateKey, .fileSizeKey, .isDirectoryKey]
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys),
                                                                      options: .skipsHiddenFiles) else { return nil }
        let items = urls.compactMap { url -> DownloadItem? in
            guard let v = try? url.resourceValues(forKeys: keys) else { return nil }
            let date = v.addedToDirectoryDate ?? v.contentModificationDate ?? .distantPast
            var bytes = Int64(v.fileSize ?? 0)
            var total: Int64?
            let name = DownloadRules.finalName(ofPartial: url.lastPathComponent)
            if name != nil, v.isDirectory == true,
               let plist = try? Data(contentsOf: url.appendingPathComponent("Info.plist")),
               let p = DownloadRules.safariProgress(plist) {
                bytes = p.done
                total = p.total
            }
            // A part file untouched for an hour was abandoned.
            let active = name != nil && (v.contentModificationDate ?? date).timeIntervalSinceNow > -3600
            return DownloadItem(path: url.path, name: name ?? url.lastPathComponent, bytes: bytes, total: total, date: date, inProgress: active)
        }
        return Array(items.sorted { $0.date > $1.date }.prefix(30))
    }
}

@MainActor
final class UsageService: ObservableObject {
    @Published private(set) var totals: [AITool: UsageTotals] = [:]
    @Published private(set) var isLoading = false
    private struct Cached: Sendable { var modified: Date; var entries: [UsageEntry] }
    private var cache: [String: Cached] = [:]

    func refresh() {
        guard !isLoading else { return }
        isLoading = true
        let old = cache
        Task {
            let (fresh, result) = await Task.detached(priority: .utility) {
                let files = Self.read(old)
                return (files, TokenUsage.totals(files.values.flatMap(\.entries), now: Date()))
            }.value
            cache = fresh
            totals = result
            isLoading = false
        }
    }

    nonisolated private static func read(_ old: [String: Cached]) -> [String: Cached] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let folders: [(AITool, URL)] = [(.claudeCode, home.appendingPathComponent(".claude/projects")),
                                        (.codex, home.appendingPathComponent(".codex/sessions"))]
        let weekAgo = Date() - 7 * 86400
        var result: [String: Cached] = [:]
        for (tool, folder) in folders {
            let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
            while let url = files?.nextObject() as? URL {
                guard url.pathExtension == "jsonl",
                      let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                      modified > weekAgo else { continue }
                if let hit = old[url.path], hit.modified == modified { result[url.path] = hit; continue }
                guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { continue }
                let entries = data.split(separator: UInt8(ascii: "\n")).compactMap { line in
                    autoreleasepool { TokenUsage.parse(line: String(decoding: line, as: UTF8.self), tool: tool) }
                }
                result[url.path] = Cached(modified: modified, entries: entries)
            }
        }
        return result
    }
}
