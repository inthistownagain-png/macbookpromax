import AppKit
import Combine
import EventKit
import IOKit.pwr_mgt
import IslandCore

@MainActor
final class TimerService: ObservableObject {
    @Published private(set) var timers: [CountdownTimer] { didSet { try? store.save(timers, "timers") } }
    private let store: JSONStore
    private var ringing: LiveActivity?

    init(store: JSONStore) {
        self.store = store
        timers = store.load([CountdownTimer].self, "timers") ?? []
    }

    func add(minutes: Int) {
        timers.append(CountdownTimer(label: Format.minutes(minutes), duration: Double(minutes) * 60, now: Date()))
    }
    func toggle(_ id: UUID) { change(id) { $0.isRunning ? $0.pause(at: Date()) : $0.resume(at: Date()) } }
    func addMinute(_ id: UUID) { change(id) { $0.add(60, at: Date()) } }
    func remove(_ id: UUID) { timers.removeAll { $0.id == id } }

    private func change(_ id: UUID, _ edit: (inout CountdownTimer) -> Void) {
        if let i = timers.firstIndex(where: { $0.id == id }) { edit(&timers[i]) }
    }

    func tick(_ now: Date) {
        for i in timers.indices {
            var timer = timers[i]
            guard timer.ringIfNeeded(at: now) else { continue }
            timers[i] = timer
            ringing = LiveActivity(kind: .timer, symbol: "bell.fill", text: "Done", progress: 1, expires: now + 10)
            NSSound(named: "Glass")?.play()
        }
    }

    func activity(_ now: Date) -> LiveActivity? {
        if let ringing, let end = ringing.expires, end > now { return ringing }
        guard let next = timers.filter(\.isRunning).min(by: { $0.remaining(at: now) < $1.remaining(at: now) }) else { return nil }
        return LiveActivity(kind: .timer, symbol: "timer", text: Format.clock(next.remaining(at: now).rounded(.up)),
                            progress: next.progress(at: now))
    }
}

@MainActor
final class CalendarService: NSObject, ObservableObject {
    enum Access { case notAsked, allowed, denied }
    @Published private(set) var events: [AgendaEvent] = []
    @Published private(set) var access: Access = .notAsked
    private let store = EKEventStore()

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged), name: .EKEventStoreChanged, object: store)
    }
    // EventKit may post this from another thread.
    @objc nonisolated private func storeChanged() { Task { @MainActor in self.refresh() } }

    func requestAccess() {
        Task {
            _ = try? await store.requestFullAccessToEvents()
            refresh()
        }
    }

    func refresh() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: access = .allowed
        case .notDetermined: access = .notAsked
        default: access = .denied
        }
        guard access == .allowed else { return }
        let now = Date()
        let calendar = Calendar.current
        let end = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now)) ?? now
        let found = store.events(matching: store.predicateForEvents(withStart: now, end: end, calendars: nil))
            .filter { $0.status != .canceled }
            .map { e in
                // Repeating events share one identifier, so the start time is part of the id.
                AgendaEvent(id: "\(e.eventIdentifier ?? e.title ?? "")-\(e.startDate.timeIntervalSince1970)",
                            title: e.title ?? "Untitled", start: e.startDate, end: e.endDate, isAllDay: e.isAllDay,
                            link: Agenda.callLink(in: [e.url?.absoluteString, e.location, e.notes]))
            }
            .sorted { $0.start < $1.start }
        if found != events { events = found }
    }
}

@MainActor
final class NotesService: ObservableObject {
    @Published var text: String { didSet { if text != oldValue { scheduleSave() } } }
    private let store: JSONStore
    private var saveTask: Task<Void, Never>?

    init(store: JSONStore) {
        self.store = store
        text = store.load(String.self, "notes") ?? ""
    }
    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.5))
            if !Task.isCancelled { self?.saveNow() }
        }
    }
    func saveNow() { try? store.save(text, "notes") }
}

@MainActor
final class KeepAwakeService: ObservableObject {
    @Published private(set) var isOn = false
    @Published private(set) var until: Date?
    private var assertion = IOPMAssertionID(0)

    /// Pass nil to stay awake until switched off.
    func start(minutes: Int?) {
        stop()
        let result = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "\(appName) Keep Awake" as CFString, &assertion)
        isOn = result == kIOReturnSuccess
        until = isOn ? minutes.map { Date() + Double($0) * 60 } : nil
    }
    func stop() {
        if isOn { IOPMAssertionRelease(assertion) }
        isOn = false
        until = nil
    }
    func tick(_ now: Date) {
        if let until, until <= now { stop() }
    }
}

@MainActor
final class ColorService: ObservableObject {
    @Published private(set) var recent: [PickedColor] { didSet { try? store.save(recent, "colors") } }
    private let store: JSONStore
    private let sampler = NSColorSampler()

    init(store: JSONStore) {
        self.store = store
        recent = store.load([PickedColor].self, "colors") ?? []
    }
    func pick() {
        sampler.show { [weak self] color in
            guard let c = color?.usingColorSpace(.sRGB) else { return }
            let picked = PickedColor(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent)
            MainActor.assumeIsolated {
                guard let self else { return }
                self.recent = PickedColor.remember(picked, in: self.recent)
                copyToPasteboard(picked.hex)
            }
        }
    }
}
