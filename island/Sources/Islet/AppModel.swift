import AppKit
import Combine
import IslandCore

/// Owns every service and decides what the island shows.
@MainActor
final class AppModel: ObservableObject {
    @Published var isOpen = false
    @Published var tab: IslandTab = .home
    @Published private(set) var sign: Sign?
    @Published private(set) var activity: LiveActivity?
    @Published var geometry: NotchGeometry

    let settings = Settings()
    let store: JSONStore
    let nowPlaying = NowPlayingService()
    let lyrics = LyricsService()
    let timers: TimerService
    let battery = BatteryService()
    let calendar = CalendarService()
    let shelf: ShelfService
    let clipboard: ClipboardService
    let notes: NotesService
    let terminal = TerminalService()
    let usage = UsageService()
    let colors: ColorService
    let awake = KeepAwakeService()
    let mirror = MirrorService()
    let downloads = DownloadsService()
    let devices = DevicesService()
    let stats = StatsService()
    private let signs = SignMonitor()
    private var signTask: Task<Void, Never>?

    init(geometry: NotchGeometry) {
        self.geometry = geometry
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        store = JSONStore(folder: support.appendingPathComponent(appName, isDirectory: true))
        timers = TimerService(store: store)
        shelf = ShelfService(store: store)
        clipboard = ClipboardService(store: store)
        notes = NotesService(store: store)
        colors = ColorService(store: store)
    }

    func start() {
        nowPlaying.start()
        devices.start()
        signs.start(enabled: { [weak self] in self?.settings.values.signs ?? [] },
                    isMirrorOn: { [weak self] in self?.mirror.isRunning ?? false },
                    show: { [weak self] in self?.show($0) })
        every(1) { [weak self] in self?.tick() }
        every(2) { [weak self] in self?.battery.refresh() }
        every(0.6) { [weak self] in
            guard let self else { return }
            self.clipboard.poll(enabled: self.settings.values.clipboardHistory)
        }
        every(3) { [weak self] in
            guard let self, self.settings.values.watchDownloads else { return }
            self.downloads.refresh()
        }
        every(60) { [weak self] in self?.calendar.refresh() }
        battery.refresh()
        calendar.refresh()
    }

    func open(_ tab: IslandTab? = nil) {
        if let tab, settings.visibleTabs.contains(tab) { self.tab = tab }
        if !settings.visibleTabs.contains(self.tab) { self.tab = .home }
        sign = nil
        isOpen = true
    }

    var shape: NotchGeometry.Shape {
        isOpen ? .open : (sign != nil || activity != nil) ? .activity : .closed
    }

    private func show(_ sign: Sign) {
        guard !isOpen else { return }
        self.sign = sign
        signTask?.cancel()
        signTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { self?.sign = nil }
        }
    }

    private func tick() {
        let now = Date()
        timers.tick(now)
        awake.tick(now)
        var all: [LiveActivity] = [timers.activity(now), battery.news, devices.news, downloads.activity].compactMap { $0 }
        if let event = Agenda.imminent(calendar.events, now: now) {
            all.append(LiveActivity(kind: .meeting, symbol: "calendar", text: Agenda.countdown(to: event.start, now: now)))
        }
        if let p = nowPlaying.playback, p.isPlaying {
            all.append(LiveActivity(kind: .playback, symbol: "music.note", text: p.track.title,
                                    progress: p.track.duration > 0 ? p.position(at: now) / p.track.duration : nil))
        }
        let next = ActivityArbiter.pick(from: all, enabled: settings.values.activities, now: now)
        if next != activity { activity = next }
    }
}
