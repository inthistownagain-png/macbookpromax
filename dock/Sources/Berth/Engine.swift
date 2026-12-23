import AppKit
import SwiftUI
import EventKit
import DockCore

/// What a widget shows on its tile.
struct TileFace: Equatable {
    var symbol: String
    var text: String?
    var caption: String?
    var fraction: Double?
}

struct UpcomingEvent: Equatable { var title: String; var start: Date }

/// Readings that aren't saved.
struct Live {
    var battery: BatteryStatus?
    var volume: Int?
    var muted = false
    var cores: [Double] = []
    var memory = 0.0
    var gpu: Int?
    var down = 0.0, up = 0.0
    var free = 0.0, capacity = 0.0
    var track: Track?
    var servers: [DevServer] = []
    var git: [UUID: GitStatus] = [:]
    var containers: [String]?
    var simulators: [SimulatorDevice] = []
    var reviews: [String]?
    var endpoints: [String: Bool] = [:]
    var usage: [TokenUsage] = []
    var clips: [String] = []
    var event: UpcomingEvent?
    var calendarAllowed = false
    var shortcuts: [String] = []
    var cpu: Double { cores.isEmpty ? 0 : cores.reduce(0, +) / Double(cores.count) }
}

/// Reads whatever the placed widgets need, and nothing else.
@MainActor final class Engine: ObservableObject {
    @Published var live = Live()
    @Published var now = Date()
    @Published var awake = false
    /// Called when a timer ends, so the Dock can bounce the tile.
    var rang: (UUID) -> Void = { _ in }
    /// The widget whose card is open. Its readings refresh more often.
    var openKind: WidgetKind?

    private let store: Store
    private let counters = SystemCounters()
    private let calendar = EKEventStore()
    private var awakeProcess: Process?
    private var due: [WidgetKind: Date] = [:]
    private var busy: Set<WidgetKind> = []
    private var clipCount = NSPasteboard.general.changeCount
    private var clock: Ticker?

    init(store: Store) {
        self.store = store
        clock = Ticker(1) { [weak self] in self?.tick() }
        tick()
    }

    func tick() {
        now = Date()
        for w in store.state.widgets where w.kind == .timer { checkTimer(w) }
        for kind in Set(store.state.widgets.map(\.kind)) where (due[kind] ?? .distantPast) <= now {
            due[kind] = now.addingTimeInterval(interval(kind))
            refresh(kind)
        }
    }

    private func interval(_ k: WidgetKind) -> Double {
        switch k {
        case .clipboard: return 1
        case .activity, .network: return 2
        case .nowPlaying: return openKind == k ? 1 : 3
        case .sound: return openKind == k ? 2 : 10
        case .devServers, .git, .containers, .simulators: return openKind == k ? 5 : 30
        case .battery, .upNext: return 30
        case .endpoints, .storage: return 60
        case .aiUsage, .github: return 300
        default: return 3600
        }
    }
    func refreshNow(_ k: WidgetKind) { due[k] = .distantPast; tick() }

    /// Runs a tool for one widget, skipping if the last run hasn't finished.
    private func read(_ k: WidgetKind, _ tool: String, _ args: [String], _ done: @escaping @MainActor (Shell.Result) -> Void) {
        guard busy.insert(k).inserted else { return }
        Shell.run(tool, args) { [weak self] r in self?.busy.remove(k); done(r) }
    }

    private func refresh(_ k: WidgetKind) {
        switch k {
        case .battery: read(k, "pmset", ["-g", "batt"]) { [weak self] r in self?.live.battery = BatteryStatus.parse(r.output) }
        case .sound:
            read(k, "osascript", ["-e", "set v to get volume settings", "-e", "(output volume of v as text) & \" \" & (output muted of v as text)"]) { [weak self] r in
                let p = r.output.split(whereSeparator: \.isWhitespace)
                self?.live.volume = p.first.flatMap { Int($0) }
                self?.live.muted = p.last == "true"
            }
        case .activity:
            live.cores = counters.cores(); live.memory = counters.memory()
            if openKind == k { read(k, "ioreg", ["-r", "-c", "IOAccelerator", "-d", "1"]) { [weak self] r in self?.live.gpu = GPULoad.parse(r.output) } }
        case .network: let n = counters.network(); live.down = n.down; live.up = n.up
        case .storage:
            let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
            live.free = Double(v?.volumeAvailableCapacityForImportantUsage ?? 0); live.capacity = Double(v?.volumeTotalCapacity ?? 0)
        case .nowPlaying: refreshTrack()
        case .devServers: read(k, "lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-F", "cn"]) { [weak self] r in self?.live.servers = DevServer.parse(r.output) }
        case .git:
            for w in store.state.widgets where w.kind == .git {
                guard let path = w.data.path else { continue }
                Shell.run("git", ["-C", path, "status", "--porcelain=v2", "--branch"]) { [weak self] r in self?.live.git[w.id] = GitStatus.parse(r.output) }
            }
        case .containers:
            read(k, "docker", ["ps", "--format", "{{.Names}}\t{{.Status}}"]) { [weak self] r in
                self?.live.containers = r.ok ? r.output.split(separator: "\n").map(String.init) : nil
            }
        case .simulators: read(k, "xcrun", ["simctl", "list", "devices", "available", "-j"]) { [weak self] r in self?.live.simulators = SimulatorDevice.parse(Data(r.output.utf8)) }
        case .github:
            read(k, "gh", ["search", "prs", "--review-requested=@me", "--state=open", "--json", "title,url", "--template", "{{range .}}{{.url}} {{.title}}{{\"\\n\"}}{{end}}"]) { [weak self] r in
                self?.live.reviews = r.ok ? r.output.split(separator: "\n").map(String.init) : nil
            }
        case .endpoints:
            for address in Set(store.state.widgets.filter { $0.kind == .endpoints }.flatMap { $0.data.items ?? [] }) { check(address) }
        case .aiUsage:
            guard busy.insert(k).inserted else { return }
            let home = FileManager.default.homeDirectoryForCurrentUser, since = Calendar.current.startOfDay(for: now)
            DispatchQueue.global(qos: .utility).async {
                let usage = AIUsage.scan(home: home, since: since)
                onMain { [weak self] in self?.busy.remove(k); self?.live.usage = usage }
            }
        case .clipboard: readClipboard()
        case .upNext: readCalendar()
        case .shortcuts: read(k, "shortcuts", ["list"]) { [weak self] r in self?.live.shortcuts = r.output.split(separator: "\n").map(String.init) }
        default: break
        }
    }

    // MARK: Readings that need more than one command

    private static let players = [("com.spotify.client", "Spotify"), ("com.apple.Music", "Music")]
    private var runningPlayers: [String] {
        let open = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        return Self.players.filter { open.contains($0.0) }.map(\.1)
    }
    private func refreshTrack() {
        let names = runningPlayers
        guard !names.isEmpty else { live.track = nil; return }
        guard busy.insert(.nowPlaying).inserted else { return }
        // Asks only players that are already open, because asking would otherwise open them.
        DispatchQueue.global(qos: .utility).async {
            let tracks = names.compactMap { name -> Track? in
                let script = "tell application \"\(name)\" to return \"\(name)\" & linefeed & (player state as text) & linefeed & (name of current track) & linefeed & (artist of current track)"
                return Track.parse(Shell.wait("osascript", ["-e", script], timeout: 5).output)
            }
            onMain { [weak self] in
                self?.busy.remove(.nowPlaying)
                self?.live.track = tracks.first(where: \.playing) ?? tracks.first
            }
        }
    }
    func player(_ command: String) {
        guard let app = live.track?.app ?? runningPlayers.first else {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Music") { NSWorkspace.shared.open(url) }
            return
        }
        Shell.run("osascript", ["-e", "tell application \"\(app)\" to \(command)"]) { [weak self] _ in self?.refreshNow(.nowPlaying) }
    }

    private func check(_ address: String) {
        guard let url = URL(string: address), url.scheme == "http" || url.scheme == "https" else { live.endpoints[address] = false; return }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        r.httpMethod = "HEAD"
        URLSession.shared.dataTask(with: r) { _, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            onMain { [weak self] in self?.live.endpoints[address] = (200..<500).contains(code) }
        }.resume()
    }

    /// Keeps the last 20 text copies in memory only, and skips anything marked private by a password manager.
    private func readClipboard() {
        let board = NSPasteboard.general
        guard board.changeCount != clipCount else { return }
        clipCount = board.changeCount
        let types = (board.types ?? []).map(\.rawValue)
        guard !types.contains("org.nspasteboard.ConcealedType"), !types.contains("org.nspasteboard.TransientType"),
              let text = board.string(forType: .string), !text.isEmpty, text.count < 100_000 else { return }
        live.clips.removeAll { $0 == text }
        live.clips.insert(text, at: 0)
        if live.clips.count > 20 { live.clips.removeLast() }
    }

    private func readCalendar() {
        live.calendarAllowed = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        guard live.calendarAllowed else { live.event = nil; return }
        let p = calendar.predicateForEvents(withStart: now, end: now.addingTimeInterval(86_400), calendars: nil)
        let next = calendar.events(matching: p).filter { !$0.isAllDay && $0.startDate > now }.min { $0.startDate < $1.startDate }
        live.event = next.map { UpcomingEvent(title: $0.title ?? "Event", start: $0.startDate) }
    }
    func askForCalendar() {
        calendar.requestFullAccessToEvents { _, _ in onMain { [weak self] in self?.refreshNow(.upNext) } }
    }

    // MARK: Timers and keep awake

    private func checkTimer(_ w: WidgetInstance) {
        guard let c = w.data.clock, c.isRunning, c.elapsed(at: now) >= w.data.duration ?? 300 else { return }
        store.update(w.id) { $0.clock = nil }
        NSSound(named: "Glass")?.play()
        rang(w.id)
    }

    func setAwake(_ on: Bool) {
        awakeProcess?.terminate(); awakeProcess = nil
        if on {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
            // -w ends it with us, even after a crash.
            p.arguments = ["-di", "-w", String(ProcessInfo.processInfo.processIdentifier)]
            if (try? p.run()) != nil { awakeProcess = p }
        }
        awake = awakeProcess != nil
    }

    // MARK: Clicks

    /// Runs the quick action. Returns false when the widget has none, so the card should open instead.
    func quickAction(_ w: WidgetInstance) -> Bool {
        switch w.kind {
        case .timer, .stopwatch, .pomodoro, .breathe:
            store.update(w.id) { var c = $0.clock ?? RunningClock(); c.toggle(at: Date()); $0.clock = c }
        case .counter: store.update(w.id) { $0.count = ($0.count ?? 0) + 1 }
        case .nowPlaying: player("playpause")
        case .sound:
            let mute = !live.muted
            live.muted = mute
            Shell.run("osascript", ["-e", "set volume output muted \(mute)"])
        case .keepAwake: setAwake(!awake)
        case .sleep: Shell.run("pmset", ["displaysleepnow"])
        case .desktopIcons: toggleDesktopIcons()
        case .appearance:
            Shell.run("osascript", ["-e", "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"])
        case .colorPicker: pickColor(w.id)
        case .generator: copy(Generator.password())
        case .timestamp: copy(String(Int(Date().timeIntervalSince1970)))
        case .git: guard let p = w.data.path else { return false }; NSWorkspace.shared.open(URL(fileURLWithPath: p))
        default: return false
        }
        return true
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    func pickColor(_ id: UUID) {
        NSColorSampler().show { color in
            guard let c = color?.usingColorSpace(.sRGB) else { return }
            let hex = String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
            onMain { [weak self] in
                self?.copy(hex)
                self?.store.update(id) { d in d.items = Array(([hex] + (d.items ?? []).filter { $0 != hex }).prefix(8)) }
            }
        }
    }
    private func toggleDesktopIcons() {
        let domain = "com.apple.finder" as CFString, key = "CreateDesktop" as CFString
        let shown = CFPreferencesCopyAppValue(key, domain) as? Bool ?? true
        CFPreferencesSetAppValue(key, !shown as CFBoolean, domain)
        CFPreferencesAppSynchronize(domain)
        Shell.run("killall", ["Finder"])
    }
    func setVolume(_ v: Double) {
        live.volume = Int(v)
        Shell.run("osascript", ["-e", "set volume output volume \(Int(v))"])
    }

    // MARK: Tiles

    func face(_ w: WidgetInstance) -> TileFace {
        var f = TileFace(symbol: w.kind.symbol)
        let d = w.data, elapsed = d.clock?.elapsed(at: now) ?? 0
        switch w.kind {
        case .clock:
            f.text = now.formatted(date: .omitted, time: .shortened)
            f.caption = now.formatted(.dateTime.weekday(.abbreviated).day())
        case .upNext:
            f.text = live.event.map { $0.start.formatted(date: .omitted, time: .shortened) } ?? (live.calendarAllowed ? "Free" : "Calendar")
            f.caption = live.event?.title
        case .countdown:
            f.text = d.date.map { "\(TimeLogic.daysUntil($0, from: now))d" } ?? "Set date"
            f.caption = d.text
        case .progress:
            let v = TimeLogic.fraction(of: .year, at: now)
            f.text = "\(Int(v * 100))%"; f.caption = "of the year"; f.fraction = v
        case .moon: let m = TimeLogic.moon(at: now); f.symbol = m.symbol; f.text = "\(Int((m.lit * 100).rounded()))%"; f.caption = m.name
        case .timer:
            let total = d.duration ?? 300
            f.text = TimeLogic.clockText((total - elapsed).rounded(.up)); f.fraction = d.clock == nil ? nil : min(1, elapsed / total)
        case .stopwatch: f.text = TimeLogic.clockText(elapsed)
        case .pomodoro:
            let p = TimeLogic.pomodoro(elapsed: elapsed)
            f.text = TimeLogic.clockText(p.remaining); f.caption = p.phase.rawValue; f.fraction = d.clock == nil ? nil : p.fraction
        case .todo: let left = (d.todos ?? []).filter { !$0.done }; f.text = "\(left.count) left"; f.caption = left.first?.text
        case .counter: f.text = "\(d.count ?? 0)"; f.caption = d.text
        case .breathe: if d.clock?.isRunning == true { f.fraction = TimeLogic.breath(elapsed: elapsed).fullness }
        case .nowPlaying: f.symbol = live.track?.playing == true ? "pause.fill" : "play.fill"; f.text = live.track?.title ?? "Not playing"; f.caption = live.track?.artist
        case .battery:
            f.text = live.battery.map { "\($0.percent)%" } ?? "AC"
            f.fraction = live.battery.map { Double($0.percent) / 100 }
            if live.battery?.charging == true { f.symbol = "battery.100.bolt" }
            f.caption = live.battery?.remaining
        case .sound: f.symbol = live.muted ? "speaker.slash.fill" : w.kind.symbol; f.text = live.volume.map { "\($0)%" } ?? "–"
        case .keepAwake: f.text = awake ? "On" : "Off"
        case .activity: f.text = "\(Int(live.cpu * 100))%"; f.caption = "Memory \(Int(live.memory * 100))%"; f.fraction = live.cpu
        case .network: f.text = "↓ " + ByteText.short(live.down); f.caption = "↑ " + ByteText.short(live.up)
        case .storage: f.text = ByteText.short(live.free); f.caption = "free"; f.fraction = live.capacity > 0 ? 1 - live.free / live.capacity : nil
        case .devServers: f.text = "\(live.servers.count)"; f.caption = live.servers.first.map { ":\($0.port)" } ?? "servers"
        case .git:
            let g = live.git[w.id]
            f.text = g?.branch ?? "Choose"; f.caption = g.map { "\($0.changed + $0.untracked) changed" }
        case .github: f.text = live.reviews.map { "\($0.count)" } ?? "–"; f.caption = "to review"
        case .containers: f.text = live.containers.map { "\($0.count)" } ?? "Off"; f.caption = "running"
        case .simulators: f.text = "\(live.simulators.filter(\.booted).count)"; f.caption = "running"
        case .endpoints:
            let all = d.items ?? [], down = all.filter { live.endpoints[$0] == false }.count
            f.text = all.isEmpty ? "Add" : down == 0 ? "All up" : "\(down) down"
        case .timestamp: f.text = "\(Int(now.timeIntervalSince1970))"
        case .aiUsage: f.text = AIUsage.short(live.usage.reduce(0) { $0 + $1.total }); f.caption = "tokens today"
        case .note: f.text = d.text?.split(separator: "\n").first.map(String.init) ?? "Note"
        case .clipboard: f.text = live.clips.first?.split(separator: "\n").first.map(String.init) ?? "Empty"; f.caption = "\(live.clips.count) copies"
        case .shelf: f.text = "\((d.items ?? []).count)"; f.caption = "files"
        default: break
        }
        return f
    }
}
