import AppKit
import SwiftUI
import UniformTypeIdentifiers
import CoreImage.CIFilterBuiltins
import CoreServices
import DockCore

private final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }

/// Shows one card at a time beside the Dock, and closes it on a click elsewhere or Escape.
@MainActor final class CardPresenter {
    private let store: Store, engine: Engine
    private var panel: NSPanel?
    private var shown: String?
    private var monitors: [Any] = []
    private var position = DockPosition.bottom
    private var anchor = NSRect.zero
    private var closedAt: (id: String, at: Date)?
    var isOpen: Bool { panel != nil }

    init(store: Store, engine: Engine) { self.store = store; self.engine = engine }

    func toggleWidget(_ w: WidgetInstance, at r: NSRect, position: DockPosition) {
        toggle(w.id.uuidString, at: r, position: position, size: CardView.size(w.kind)) { AnyView(CardView(id: w.id, kind: w.kind, store: self.store, engine: self.engine)) }
        if isOpen { engine.openKind = w.kind; engine.refreshNow(w.kind) }
    }
    func toggleFolder(_ path: String, at r: NSRect, position: DockPosition) {
        toggle(path, at: r, position: position, size: NSSize(width: 340, height: 440)) { AnyView(FolderCard(folder: URL(fileURLWithPath: path))) }
    }
    func toggleStack(_ widgets: [WidgetInstance], at r: NSRect, position: DockPosition) {
        let rows = Double((widgets.count + 1) / 2)
        toggle("stack", at: r, position: position, size: NSSize(width: 340, height: min(480, rows * 62 + 32))) {
            AnyView(StackCard(widgets: widgets, engine: self.engine) { [weak self] w in self?.toggleWidget(w, at: r, position: position) })
        }
    }

    private func toggle(_ id: String, at r: NSRect, position: DockPosition, size: NSSize, content: () -> AnyView) {
        // The mouse-down that starts a second click on the same tile has already closed the card.
        if shown == id || (closedAt.map { $0.id == id && Date().timeIntervalSince($0.at) < 0.6 } ?? false) { close(); closedAt = nil; return }
        close()
        var o = NSPoint(x: r.midX - size.width / 2, y: r.maxY + 14)
        if position == .left { o = NSPoint(x: r.maxX + 14, y: r.midY - size.height / 2) }
        if position == .right { o = NSPoint(x: r.minX - 14 - size.width, y: r.midY - size.height / 2) }
        if let v = NSScreen.screens.first?.visibleFrame {
            o.x = min(max(v.minX + 8, o.x), v.maxX - size.width - 8)
            o.y = min(max(v.minY + 8, o.y), v.maxY - size.height - 8)
        }
        let p = KeyPanel(contentRect: NSRect(origin: o, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .popUpMenu
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        let box = NSView(frame: NSRect(origin: .zero, size: size))
        let glass = DockController.makeGlass(cornerRadius: 22), host = NSHostingView(rootView: content())
        for v in [glass, host] as [NSView] { v.frame = box.bounds; v.autoresizingMask = [.width, .height]; box.addSubview(v) }
        p.contentView = box
        p.makeKeyAndOrderFront(nil)
        panel = p; shown = id
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in MainActor.assumeIsolated { self?.close() } }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown], handler: { [weak self] e in
            let window = e.window, escape = e.type == .keyDown && e.keyCode == 53, key = e.type == .keyDown
            let swallow = MainActor.assumeIsolated { () -> Bool in
                guard let self else { return false }
                if escape { self.close(); return true }
                // Menus opened from the card have their own windows, at a higher level.
                if !key, window !== self.panel, (window?.level.rawValue ?? 0) <= NSWindow.Level.popUpMenu.rawValue { self.close() }
                return false
            }
            return swallow ? nil : e
        }) { monitors.append(m) }
    }

    func close() {
        monitors.forEach(NSEvent.removeMonitor); monitors = []
        if let s = shown { closedAt = (s, Date()) }
        panel?.orderOut(nil); panel = nil; shown = nil
        engine.openKind = nil
    }
}

// MARK: Folder and stack

struct FolderCard: View {
    let folder: URL
    @State private var entries: [FolderEntry] = []
    @State private var query = ""
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(FileManager.default.displayName(atPath: folder.path)).font(.headline)
                Spacer()
                Button("Open in Finder") { NSWorkspace.shared.open(folder) }.controlSize(.small)
            }
            TextField("Search", text: $query).textFieldStyle(.roundedBorder)
            let downloads = FolderListing.downloads(in: entries)
            ForEach(downloads, id: \.name) { d in
                HStack {
                    Text(d.name).lineLimit(1).font(.callout)
                    Spacer()
                    if let f = d.fraction { ProgressView(value: f).frame(width: 90) } else { ProgressView().controlSize(.small) }
                }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(FolderListing.byDay(entries, matching: query)) { day in
                        Text(Self.title(day.day)).font(.caption).foregroundStyle(.secondary).padding(.top, 6)
                        ForEach(day.entries.prefix(200)) { e in row(e) }
                    }
                }
            }
            if entries.isEmpty { Text("Nothing here, or macOS hasn't given access to this folder.").font(.caption).foregroundStyle(.secondary) }
        }
        .padding(16)
        .onAppear(perform: load)
        .onReceive(timer) { _ in load() }
    }
    private func row(_ e: FolderEntry) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: e.url.path)).resizable().frame(width: 24, height: 24)
            Text(e.name).lineLimit(1).truncationMode(.middle)
            Spacer()
            Text(e.date.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture { NSWorkspace.shared.open(e.url) }
        .onDrag { NSItemProvider(contentsOf: e.url) ?? NSItemProvider() }
        .contextMenu { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([e.url]) } }
    }
    private func load() {
        let folder = folder
        DispatchQueue.global(qos: .userInitiated).async {
            let found = FolderListing.read(folder)
            onMain { if found != entries { entries = found } }
        }
    }
    static func title(_ day: Date) -> String {
        let c = Calendar.current
        if c.isDateInToday(day) { return "Today" }
        if c.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(date: .complete, time: .omitted)
    }
}

struct StackCard: View {
    let widgets: [WidgetInstance]
    @ObservedObject var engine: Engine
    let open: (WidgetInstance) -> Void
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(widgets) { w in
                    let f = engine.face(w)
                    Button { open(w) } label: {
                        HStack {
                            Image(systemName: f.symbol).frame(width: 24)
                            VStack(alignment: .leading) {
                                Text(f.text ?? w.kind.title).fontWeight(.semibold).lineLimit(1)
                                Text(f.text == nil ? "" : w.kind.title).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(8).frame(height: 54).background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain)
                }
            }.padding(16)
        }
    }
}

// MARK: Widget cards

struct CardView: View {
    let id: UUID
    let kind: WidgetKind
    @ObservedObject var store: Store
    @ObservedObject var engine: Engine
    @State private var input = ""
    @State private var output = ""
    @State private var family = 0
    @State private var from = 0
    @State private var to = 1

    static func size(_ k: WidgetKind) -> NSSize {
        switch k {
        case .todo, .note, .clipboard, .textTools, .shelf, .emoji, .dictionary, .shortcuts, .simulators, .endpoints, .github: return NSSize(width: 320, height: 380)
        case .qrCode, .photoFrame, .activity, .breathe, .aiUsage, .containers, .devServers, .pomodoro, .timer, .countdown: return NSSize(width: 300, height: 320)
        default: return NSSize(width: 300, height: 230)
        }
    }

    private var data: Binding<WidgetData> { store.data(id) }
    private var d: WidgetData { data.wrappedValue }
    private func text(_ key: WritableKeyPath<WidgetData, String?>) -> Binding<String> {
        Binding(get: { d[keyPath: key] ?? "" }, set: { v in store.update(id) { $0[keyPath: key] = v.isEmpty ? nil : v } })
    }
    private func act() { if let w = store.widget(id) { _ = engine.quickAction(w) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(kind.title, systemImage: kind.symbol).font(.headline)
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(18)
    }

    // Split by group so the compiler can check each part quickly.
    @ViewBuilder private var content: some View {
        switch kind.group {
        case .time: time
        case .focus: focus
        case .media: media
        case .mac: mac
        case .developer: developer
        case .tools: tools
        }
    }
    private func big(_ s: String) -> some View { Text(s).font(.system(size: 40, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.4) }
    private func note(_ s: String) -> some View { Text(s).font(.callout).foregroundStyle(.secondary) }
    private func meter(_ name: String, _ v: Double, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack { Text(name); Spacer(); Text(detail).foregroundStyle(.secondary).monospacedDigit() }.font(.callout)
            ProgressView(value: min(1, max(0, v)))
        }
    }

    @ViewBuilder private var time: some View {
        switch kind {
        case .clock:
            VStack(alignment: .leading, spacing: 6) {
                big(engine.now.formatted(date: .omitted, time: .standard))
                note(engine.now.formatted(date: .complete, time: .omitted))
            }
        case .upNext:
            VStack(alignment: .leading, spacing: 10) {
                if let e = engine.live.event {
                    Text(e.title).font(.title2).lineLimit(2)
                    note("Starts at " + e.start.formatted(date: .omitted, time: .shortened))
                } else if engine.live.calendarAllowed { note("Nothing else in the next 24 hours.") }
                else { note("Allow calendar access to see your next event."); Button("Connect Calendar") { engine.askForCalendar() } }
                Button("Open Calendar") { if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") { NSWorkspace.shared.open(u) } }
            }
        case .countdown:
            VStack(alignment: .leading, spacing: 10) {
                big(d.date.map { "\(TimeLogic.daysUntil($0, from: engine.now)) days" } ?? "–")
                TextField("What for?", text: text(\.text)).textFieldStyle(.roundedBorder)
                DatePicker("Date", selection: Binding(get: { d.date ?? Date() }, set: { v in store.update(id) { $0.date = v } }), displayedComponents: .date)
            }
        case .progress:
            VStack(spacing: 10) {
                ForEach([("Day", Calendar.Component.day), ("Week", .weekOfYear), ("Month", .month), ("Year", .year)], id: \.0) { name, unit in
                    let v = TimeLogic.fraction(of: unit, at: engine.now)
                    meter(name, v, "\(Int(v * 100))%")
                }
            }
        default:
            let m = TimeLogic.moon(at: engine.now)
            HStack(spacing: 16) {
                Image(systemName: m.symbol).font(.system(size: 64))
                VStack(alignment: .leading) { Text(m.name).font(.title3); note("\(Int((m.lit * 100).rounded()))% lit") }
            }
        }
    }

    private var elapsed: Double { d.clock?.elapsed(at: engine.now) ?? 0 }
    private var startStop: some View {
        HStack {
            Button(d.clock?.isRunning == true ? "Pause" : "Start") { act() }.buttonStyle(.borderedProminent)
            Button("Reset") { store.update(id) { $0.clock = nil } }.disabled(d.clock == nil)
        }
    }
    @ViewBuilder private var focus: some View {
        switch kind {
        case .timer:
            let total = d.duration ?? 300
            VStack(alignment: .leading, spacing: 12) {
                big(TimeLogic.clockText((total - elapsed).rounded(.up)))
                ProgressView(value: min(1, elapsed / total))
                HStack { ForEach([1, 5, 10, 25, 60], id: \.self) { m in Button("\(m)m") { store.update(id) { $0.duration = Double(m * 60); $0.clock = nil } }.controlSize(.small) } }
                Stepper("\(Int(total / 60)) minutes", value: Binding(get: { max(1, Int(total / 60)) }, set: { v in store.update(id) { $0.duration = Double(v * 60); $0.clock = nil } }), in: 1...600)
                startStop
            }
        case .stopwatch: VStack(alignment: .leading, spacing: 12) { big(TimeLogic.clockText(elapsed)); startStop }
        case .pomodoro:
            let p = TimeLogic.pomodoro(elapsed: elapsed)
            VStack(alignment: .leading, spacing: 12) {
                Text("\(p.phase.rawValue), round \(p.round) of 4").font(.title3)
                big(TimeLogic.clockText(p.remaining)); ProgressView(value: p.fraction)
                startStop
                note("25 minutes of focus, 5 of rest, and a longer break after four rounds.")
            }
        case .todo: todoList
        case .counter:
            VStack(alignment: .leading, spacing: 12) {
                big("\(d.count ?? 0)")
                HStack {
                    Button("−") { store.update(id) { $0.count = ($0.count ?? 0) - 1 } }
                    Button("+") { store.update(id) { $0.count = ($0.count ?? 0) + 1 } }
                    Button("Reset") { store.update(id) { $0.count = nil } }
                }
                TextField("What are you counting?", text: text(\.text)).textFieldStyle(.roundedBorder)
            }
        default:
            let b = TimeLogic.breath(elapsed: elapsed), on = d.clock?.isRunning == true
            VStack(spacing: 14) {
                Circle().fill(.tint.opacity(0.5)).frame(width: 60 + 90 * (on ? b.fullness : 0)).frame(width: 150, height: 150).animation(.linear(duration: 1), value: b.fullness)
                Text(on ? b.word : "Ready").font(.title3)
                startStop
            }.frame(maxWidth: .infinity)
        }
    }
    private var todoList: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Add a to-do and press Return", text: $input).textFieldStyle(.roundedBorder).onSubmit {
                let t = input.trimmingCharacters(in: .whitespaces)
                if !t.isEmpty { store.update(id) { $0.todos = ($0.todos ?? []) + [TodoItem(text: t)] } }
                input = ""
            }
            ScrollView {
                ForEach(d.todos ?? []) { item in
                    HStack {
                        Button { store.update(id) { w in if let i = w.todos?.firstIndex(where: { $0.id == item.id }) { w.todos?[i].done.toggle() } } } label: {
                            Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                        }.buttonStyle(.plain)
                        Text(item.text).strikethrough(item.done).foregroundStyle(item.done ? .secondary : .primary)
                        Spacer()
                    }
                }
            }
            Button("Clear finished") { store.update(id) { $0.todos?.removeAll(where: \.done) } }.controlSize(.small)
        }
    }

    @ViewBuilder private var media: some View {
        if kind == .nowPlaying {
            VStack(alignment: .leading, spacing: 10) {
                if let t = engine.live.track { Text(t.title).font(.title2).lineLimit(2); note("\(t.artist), on \(t.app)") }
                else { note("Open Music or Spotify and play something. macOS will ask once for permission to control the player.") }
                HStack(spacing: 22) {
                    Button { engine.player("previous track") } label: { Image(systemName: "backward.fill") }
                    Button { act() } label: { Image(systemName: engine.live.track?.playing == true ? "pause.fill" : "play.fill") }
                    Button { engine.player("next track") } label: { Image(systemName: "forward.fill") }
                }.font(.title2).buttonStyle(.plain)
            }
        } else {
            VStack {
                if let p = d.path, let i = NSImage(contentsOfFile: p) { Image(nsImage: i).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 10)) }
                Button("Choose Photo…") { choose(folders: false, types: [.image]) }
            }.frame(maxWidth: .infinity)
        }
    }
    private func choose(folders: Bool, types: [UTType] = []) {
        let p = NSOpenPanel()
        p.canChooseDirectories = folders; p.canChooseFiles = !folders; p.allowedContentTypes = types
        NSApp.activate(ignoringOtherApps: true)
        p.begin { r in
            guard r == .OK, let path = p.url?.path else { return }
            onMain { store.update(id) { $0.path = path }; engine.refreshNow(kind) }
        }
    }

    @ViewBuilder private var mac: some View {
        let l = engine.live
        switch kind {
        case .battery:
            VStack(alignment: .leading, spacing: 10) {
                if let b = l.battery {
                    big("\(b.percent)%"); ProgressView(value: Double(b.percent) / 100)
                    note(b.charging ? "Charging" + (b.remaining.map { ", \($0) until full" } ?? "") : b.pluggedIn ? "Plugged in" : b.remaining.map { "\($0) left" } ?? "On battery")
                } else { note("This Mac has no battery.") }
            }
        case .sound:
            VStack(alignment: .leading, spacing: 12) {
                big(l.volume.map { "\($0)%" } ?? "–")
                Slider(value: Binding(get: { Double(l.volume ?? 0) }, set: { engine.setVolume($0) }), in: 0...100)
                Button(l.muted ? "Unmute" : "Mute") { act() }
            }
        case .keepAwake:
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Keep this Mac awake", isOn: Binding(get: { engine.awake }, set: { engine.setAwake($0) })).toggleStyle(.switch)
                note("The display stays on until you turn this off or quit \(AppInfo.name).")
            }
        case .activity:
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(Array(l.cores.enumerated()), id: \.offset) { _, v in RoundedRectangle(cornerRadius: 2).fill(.tint).frame(height: 4 + 66 * v) }
                }.frame(height: 72, alignment: .bottom)
                meter("Processor", l.cpu, "\(Int(l.cpu * 100))%")
                meter("Memory", l.memory, "\(Int(l.memory * 100))%")
                if let g = l.gpu { meter("Graphics", Double(g) / 100, "\(g)%") }
            }
        case .network: VStack(alignment: .leading, spacing: 8) { big("↓ " + ByteText.short(l.down) + "/s"); big("↑ " + ByteText.short(l.up) + "/s") }
        case .storage:
            VStack(alignment: .leading, spacing: 10) {
                big(ByteText.short(l.free)); note("free of " + ByteText.short(l.capacity))
                ProgressView(value: l.capacity > 0 ? min(1, max(0, 1 - l.free / l.capacity)) : 0)
                Button("Storage Settings…") { if let u = URL(string: "x-apple.systempreferences:com.apple.settings.Storage") { NSWorkspace.shared.open(u) } }
            }
        case .sleep:
            VStack(alignment: .leading, spacing: 10) {
                Button("Turn Off Display") { act() }
                Button("Sleep Now") { Shell.run("pmset", ["sleepnow"]) }
                note("Turning off the display also locks this Mac if it is set to require a password right away.")
            }
        default: VStack(alignment: .leading, spacing: 10) { Button("Show or Hide Desktop Icons") { act() }; note("Finder restarts briefly. Your files stay where they are.") }
        }
    }

    private func lines(_ rows: [String], empty: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if rows.isEmpty { note(empty) }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in Text(r).lineLimit(2).textSelection(.enabled) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    @ViewBuilder private var developer: some View {
        let l = engine.live
        switch kind {
        case .devServers:
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if l.servers.isEmpty { note("No local servers are running.") }
                    ForEach(l.servers, id: \.self) { s in
                        HStack { Text(verbatim: "\(s.process) :\(s.port)").monospaced(); Spacer(); Button("Open") { if let u = URL(string: "http://localhost:\(s.port)") { NSWorkspace.shared.open(u) } }.controlSize(.small) }
                    }
                }
            }
        case .git:
            VStack(alignment: .leading, spacing: 8) {
                if let g = l.git[id] {
                    Text(g.branch).font(.title2).lineLimit(1)
                    note("\(g.changed) changed, \(g.untracked) new, \(g.ahead) to push, \(g.behind) to pull")
                } else { note(d.path == nil ? "Choose a repository to follow." : "That folder isn't a Git repository.") }
                Button("Choose Repository…") { choose(folders: true) }
            }
        case .github:
            if let r = l.reviews {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if r.isEmpty { note("No pull requests are waiting for your review.") }
                        ForEach(r, id: \.self) { line in
                            let p = line.split(separator: " ", maxSplits: 1).map(String.init)
                            Button(p.last ?? line) { if let u = p.first.flatMap({ URL(string: $0) }) { NSWorkspace.shared.open(u) } }.buttonStyle(.link)
                        }
                    }
                }
            } else { note("Install GitHub's gh tool and sign in with it to see pull requests waiting for your review.") }
        case .containers: lines(l.containers ?? [], empty: l.containers == nil ? "Docker isn't running." : "No containers are running.")
        case .simulators:
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if l.simulators.isEmpty { note("No simulators found. They come with Xcode.") }
                    ForEach(l.simulators) { s in
                        HStack {
                            Text(s.name).lineLimit(1); Spacer()
                            Button(s.booted ? "Shut Down" : "Start") { Shell.run("xcrun", ["simctl", s.booted ? "shutdown" : "boot", s.id], timeout: 120) { _ in engine.refreshNow(.simulators) } }.controlSize(.small)
                        }
                    }
                }
            }
        case .endpoints:
            VStack(alignment: .leading, spacing: 8) {
                TextField("https://example.com, then Return", text: $input).textFieldStyle(.roundedBorder).onSubmit {
                    let t = input.trimmingCharacters(in: .whitespaces)
                    if let u = URL(string: t), u.scheme == "https" || u.scheme == "http", u.host != nil, !(d.items ?? []).contains(t) { store.update(id) { $0.items = ($0.items ?? []) + [t] }; input = ""; engine.refreshNow(kind) }
                }
                ForEach(d.items ?? [], id: \.self) { a in
                    HStack {
                        Circle().fill(l.endpoints[a] == nil ? .gray : l.endpoints[a] == true ? .green : .red).frame(width: 9, height: 9)
                        Text(a).lineLimit(1); Spacer()
                        Button { store.update(id) { $0.items?.removeAll { $0 == a } } } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                    }
                }
                note("Checked once a minute. Only the addresses you add are contacted.")
            }
        case .timestamp:
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: "\(Int(engine.now.timeIntervalSince1970))").font(.title2).monospacedDigit().textSelection(.enabled)
                TextField("Paste a timestamp or ISO date", text: $input).textFieldStyle(.roundedBorder)
                if let date = TimeLogic.parseTimestamp(input) { Text(date.formatted(date: .abbreviated, time: .standard)); Text(verbatim: "\(Int(date.timeIntervalSince1970))").textSelection(.enabled) }
                Button("Copy Current") { act() }
            }
        default:
            VStack(alignment: .leading, spacing: 10) {
                if l.usage.isEmpty { note("No Claude Code or Codex logs were found on this Mac.") }
                ForEach(l.usage) { u in VStack(alignment: .leading) { Text(u.tool).font(.title3); note("\(AIUsage.short(u.input)) in, \(AIUsage.short(u.output)) out today") } }
                note("Only token counts are read, never your prompts or code. Input includes cached tokens.")
            }
        }
    }

    @ViewBuilder private var tools: some View {
        switch kind {
        case .note: TextEditor(text: text(\.text)).scrollContentBackground(.hidden).font(.body)
        case .colorPicker:
            VStack(alignment: .leading, spacing: 10) {
                Button("Pick a Color") { act() }.buttonStyle(.borderedProminent)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4)) {
                    ForEach(d.items ?? [], id: \.self) { hex in
                        Button { engine.copy(hex) } label: { VStack(spacing: 2) { RoundedRectangle(cornerRadius: 8).fill(Color(hex: hex)).frame(height: 30); Text(hex).font(.system(size: 9)) } }.buttonStyle(.plain)
                    }
                }
            }
        case .shortcuts:
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if engine.live.shortcuts.isEmpty { note("No shortcuts found.") }
                    ForEach(engine.live.shortcuts, id: \.self) { s in HStack { Text(s).lineLimit(1); Spacer(); Button("Run") { Shell.run("shortcuts", ["run", s], timeout: 600) }.controlSize(.small) } }
                }
            }
        case .appearance: VStack(alignment: .leading, spacing: 10) { Button("Switch Light or Dark") { act() }; note("macOS will ask once for permission to change this.") }
        case .calculator:
            VStack(alignment: .leading, spacing: 10) {
                TextField("12 * (3 + 4)", text: $input).textFieldStyle(.roundedBorder).font(.title3).onSubmit { if let v = Calculator.evaluate(input) { engine.copy(Calculator.format(v)) } }
                big(Calculator.evaluate(input).map(Calculator.format) ?? "–")
                note("Return copies the answer.")
            }
        case .emoji:
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 8) {
                    ForEach(Self.emoji, id: \.self) { e in Button { engine.copy(e) } label: { Text(e).font(.title) }.buttonStyle(.plain) }
                }
            }
        case .clipboard:
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(d.items ?? [], id: \.self) { clip($0, pinned: true) }
                    ForEach(engine.live.clips.filter { !(d.items ?? []).contains($0) }, id: \.self) { clip($0, pinned: false) }
                    if engine.live.clips.isEmpty, (d.items ?? []).isEmpty { note("Text you copy shows up here until you quit. Pinned text is kept.") }
                }
            }
        case .dictionary:
            VStack(alignment: .leading, spacing: 10) {
                TextField("Look up a word", text: $input).textFieldStyle(.roundedBorder)
                ScrollView { Text(define(input)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
            }
        case .converter: converter
        case .qrCode:
            VStack(spacing: 10) {
                TextField("Text or link", text: $input).textFieldStyle(.roundedBorder)
                if let i = qr(input) {
                    Image(nsImage: i).interpolation(.none).resizable().scaledToFit()
                    Button("Copy Image") { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([i]) }
                }
            }
        case .generator:
            VStack(alignment: .leading, spacing: 10) {
                Text(output).font(.title3.monospaced()).textSelection(.enabled)
                HStack { Button("New") { output = Generator.password() }; Button("Copy") { engine.copy(output) }; Button("UUID") { output = UUID().uuidString } }
            }.onAppear { output = Generator.password() }
        case .textTools:
            VStack(alignment: .leading, spacing: 8) {
                TextEditor(text: $input).font(.body.monospaced())
                let c = TextTool.counts(input)
                note("\(c.characters) characters, \(c.words) words, \(c.lines) lines")
                HStack {
                    Menu("Change") { ForEach(TextTool.allCases, id: \.self) { t in Button(t.rawValue) { if let r = t.apply(input) { input = r; output = "" } else { output = "That text doesn't fit this tool." } } } }
                    Button("Copy") { engine.copy(input) }
                }
                if !output.isEmpty { note(output) }
            }
        default: shelf
        }
    }
    private func clip(_ s: String, pinned: Bool) -> some View {
        HStack {
            Button { engine.copy(s) } label: { Text(s.trimmingCharacters(in: .whitespacesAndNewlines)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading) }.buttonStyle(.plain)
            Button { store.update(id) { w in if pinned { w.items?.removeAll { $0 == s } } else { w.items = [s] + (w.items ?? []) } } } label: { Image(systemName: pinned ? "pin.fill" : "pin") }.buttonStyle(.plain)
        }
    }
    private var converter: some View {
        let f = UnitFamily.all[family]
        return VStack(alignment: .leading, spacing: 10) {
            Picker("Type", selection: $family) { ForEach(UnitFamily.all.indices, id: \.self) { Text(UnitFamily.all[$0].name).tag($0) } }.onChange(of: family) { from = 0; to = 1 }
            HStack {
                TextField("Amount", text: $input).textFieldStyle(.roundedBorder)
                Picker("From", selection: $from) { ForEach(f.units.indices, id: \.self) { Text(f.units[$0]).tag($0) } }.labelsHidden()
                Picker("To", selection: $to) { ForEach(f.units.indices, id: \.self) { Text(f.units[$0]).tag($0) } }.labelsHidden()
            }
            // The unit choices can briefly belong to the previous type.
            if let v = Calculator.evaluate(input), f.units.indices.contains(from), f.units.indices.contains(to) { big(Calculator.format(f.convert(v, from: from, to: to)) + " " + f.units[to]) }
        }
    }
    private var shelf: some View {
        VStack(alignment: .leading, spacing: 8) {
            if (d.items ?? []).isEmpty { note("Drop files on this widget to keep them handy. The files stay where they are.") }
            ScrollView {
                ForEach(d.items ?? [], id: \.self) { p in
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: p)).resizable().frame(width: 24, height: 24)
                        Text((p as NSString).lastPathComponent).lineLimit(1); Spacer()
                        Button { store.update(id) { $0.items?.removeAll { $0 == p } } } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { NSWorkspace.shared.open(URL(fileURLWithPath: p)) }
                    .onDrag { NSItemProvider(contentsOf: URL(fileURLWithPath: p)) ?? NSItemProvider() }
                }
            }
        }
    }
    private func define(_ word: String) -> String {
        let w = word.trimmingCharacters(in: .whitespaces)
        guard !w.isEmpty else { return "" }
        let r = CFRange(location: 0, length: (w as NSString).length)
        return DCSCopyTextDefinition(nil, w as CFString, r)?.takeRetainedValue() as String? ?? "No definition found."
    }
    private func qr(_ s: String) -> NSImage? {
        guard !s.isEmpty else { return nil }
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(s.utf8)
        guard let o = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)), let c = CIContext().createCGImage(o, from: o.extent) else { return nil }
        return NSImage(cgImage: c, size: NSSize(width: c.width, height: c.height))
    }
    static let emoji = "😀 😂 🙂 😉 😍 😘 😎 🤔 😴 😢 😭 😡 🤯 🥳 🤗 🙄 😬 😅 🤷 🤦 👍 👎 👏 🙏 💪 👋 🤝 👀 ❤️ 💔 🔥 ✨ 🎉 🎂 🎁 ⭐️ ☀️ 🌙 ⚡️ 🌈 ☕️ 🍕 🍎 🍺 🚀 ✈️ 🚗 🏠 💻 📱 📷 🎧 🎵 📚 ✏️ 📌 📎 🔒 🔑 💡 ✅ ❌ ⚠️ ❓ ❗️ 💯 🐶 🐱 🌱 🌸".split(separator: " ").map(String.init)
}

extension Color {
    init(hex: String) {
        let v = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(.sRGB, red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
}
