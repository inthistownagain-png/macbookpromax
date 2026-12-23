import AppKit
import LatchCore
import ServiceManagement
import SwiftUI

/// Connects the rules in `UnlockPolicy` to the Mac: camera, lock state, typing and storage.
@MainActor
public final class AppModel: ObservableObject {
    struct LogEntry: Identifiable {
        let id = UUID()
        let date = Date()
        let text: String
    }

    static let maximumFaces = 5

    // Settings
    @Published var strictness: Strictness { didSet { defaults.set(strictness.rawValue, forKey: "strictness") } }
    @Published var scanSeconds: Double { didSet { defaults.set(scanSeconds, forKey: "scanSeconds") } }
    @Published var scanOnWake: Bool { didSet { defaults.set(scanOnWake, forKey: "scanOnWake"); policy.scanOnWake = scanOnWake } }
    @Published var scanOnSpace: Bool { didSet { defaults.set(scanOnSpace, forKey: "scanOnSpace"); policy.scanOnSpace = scanOnSpace } }
    @Published var watchWhileLocked: Bool {
        didSet {
            defaults.set(watchWhileLocked, forKey: "watchWhileLocked")
            policy.watchWhileLocked = watchWhileLocked
        }
    }
    /// Also look when the person who locked the Mac stays in front of it.
    @Published var scanWhenStaying: Bool { didSet { defaults.set(scanWhenStaying, forKey: "scanWhenStaying") } }
    @Published var showsAnimation: Bool { didSet { defaults.set(showsAnimation, forKey: "showsAnimation") } }
    @Published var isPaused: Bool { didSet { defaults.set(isPaused, forKey: "isPaused"); policy.isPaused = isPaused } }

    // Status
    @Published private(set) var cameraAllowed = false
    @Published private(set) var typingAllowed = false
    @Published private(set) var hasVault = false
    @Published private(set) var faces: [SavedFace] = []
    @Published private(set) var isArmed = false
    @Published private(set) var isBusy = false
    @Published private(set) var needsNewPassword = false
    /// Kept in memory only, and without pictures.
    @Published private(set) var log: [LogEntry] = []
    @Published var problem: String?

    let scanner: Scanner
    let overlay = LockOverlay()
    private var password: SecretBytes?
    private var policy: UnlockPolicy
    private let monitor = LockMonitor()
    private let store: VaultStore
    private let defaults: UserDefaults
    private var statusTimer: Timer?
    private var keyBaseline: UInt32?
    private var scanStarted = Date()
    private var cameraDelay = 0.0
    private var isWatching = false
    /// The next watch starts with nobody in front of the Mac.
    private var alreadyAway = false
    private var watchAgainAfter = Date.distantPast

    public convenience init() {
        self.init(models: Bundle.main.resourceURL!.appendingPathComponent("Models"), store: VaultStore(), defaults: .standard)
    }

    init(models: URL, store: VaultStore, defaults: UserDefaults) {
        self.store = store
        self.defaults = defaults
        scanner = Scanner(models: models)
        defaults.register(defaults: ["strictness": Strictness.standard.rawValue, "scanSeconds": 5.0,
                                     "scanOnWake": true, "scanOnSpace": true, "showsAnimation": true, "watchWhileLocked": true,
                                     "scanWhenStaying": true])
        strictness = Strictness(rawValue: defaults.string(forKey: "strictness") ?? "") ?? .standard
        scanSeconds = min(max(defaults.double(forKey: "scanSeconds"), 3), 10)
        scanOnWake = defaults.bool(forKey: "scanOnWake")
        scanOnSpace = defaults.bool(forKey: "scanOnSpace")
        watchWhileLocked = defaults.bool(forKey: "watchWhileLocked")
        scanWhenStaying = defaults.bool(forKey: "scanWhenStaying")
        showsAnimation = defaults.bool(forKey: "showsAnimation")
        isPaused = defaults.bool(forKey: "isPaused")
        policy = UnlockPolicy(rejectedPasswords: defaults.integer(forKey: "rejectedPasswords"))
        policy.scanOnWake = scanOnWake
        policy.scanOnSpace = scanOnSpace
        policy.watchWhileLocked = watchWhileLocked
        policy.isPaused = isPaused
        needsNewPassword = policy.needsNewPassword
    }

    var isReady: Bool {
        cameraAllowed && typingAllowed && isArmed && !faces.isEmpty && !needsNewPassword && !isPaused
            && canStartScan
    }

    /// With all of them off, nothing ever makes the camera look.
    var canStartScan: Bool { scanOnWake || scanOnSpace || watchWhileLocked }

    public var statusText: String {
        if needsNewPassword { return "Enter your new Mac password" }
        if !hasVault || !cameraAllowed || !typingAllowed || (isArmed && faces.isEmpty) { return "Setup isn't finished" }
        if !isArmed { return "Off until you turn it on with Touch ID" }
        if isPaused { return "Paused" }
        return canStartScan ? "Ready" : "Off: nothing starts a scan"
    }

    // MARK: Start

    public func start() {
        refresh()
        monitor.onEvent = { [weak self] in self?.lockEvent($0) }
        monitor.start()
        statusTimer = .scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        Task {
            do { try await scanner.warmUp() } catch { problem = error.localizedDescription }
            if hasVault, !needsNewPassword { await arm() }
        }
    }

    private func refresh() {
        func set<T: Equatable>(_ path: ReferenceWritableKeyPath<AppModel, T>, _ value: T) {
            if self[keyPath: path] != value { self[keyPath: path] = value }
        }
        set(\.cameraAllowed, Camera.isAllowed)
        set(\.typingAllowed, PasswordTyper.isAllowed)
        set(\.hasVault, store.exists)
        monitor.checkLock()
        updateWatch()
    }

    // MARK: Locking and unlocking

    private func lockEvent(_ event: LockMonitor.Event) {
        switch event {
        case .locked:
            alreadyAway = monitor.displayAsleep
            note("Mac locked")
            if isArmed { scanner.camera.prepare() }
            send(.screenLocked)
        case .unlocked: send(.screenUnlocked)
        case .slept:
            alreadyAway = true
            updateWatch()
        case .woke where !scanOnWake && watchWhileLocked:
            updateWatch()
        case .woke: trigger(.woke, enabled: scanOnWake, "Display woke")
        case .space: trigger(.spacePressed, enabled: scanOnSpace, "Key pressed")
        }
    }

    /// Notes what happened, so a scan that never starts can be explained afterwards.
    private func trigger(_ event: UnlockPolicy.Event, enabled: Bool, _ name: String) {
        updateArmed()
        let obstacle = policy.obstacle
        if !enabled { note("\(name), but that switch is off") }
        else if let obstacle, obstacle != .busy { note("\(name), but \(obstacle.explanation)") }
        else if obstacle == nil { note("\(name), looking for a face") }
        send(event)
    }

    private func updateArmed() {
        policy.isArmed = isArmed && password != nil && !faces.isEmpty && cameraAllowed && typingAllowed
    }

    private func send(_ event: UnlockPolicy.Event) {
        updateArmed()
        let commands = policy.handle(event)
        if defaults.integer(forKey: "rejectedPasswords") != policy.rejectedPasswords {
            defaults.set(policy.rejectedPasswords, forKey: "rejectedPasswords")
        }
        needsNewPassword = policy.needsNewPassword
        for command in commands {
            switch command {
            case .startScan: startScan()
            case .stopScan:
                scanner.stop()
                isWatching = false
                overlay.dismiss()
            case .typePassword: typePassword()
            case .askForNewPassword:
                disarm()
                note("The Mac refused the saved password twice. Enter the new one in Settings.")
            }
        }
        updateWatch()
    }

    /// Turns the watching camera on or off to match the rules. Safe to call at any time.
    private func updateWatch() {
        updateArmed()
        let wanted = policy.shouldWatch && !monitor.displayAsleep && SystemLock.isLocked
        if isWatching, !wanted {
            isWatching = false
            // A scan that just took over keeps the camera.
            if !policy.isScanning { scanner.stop() }
        } else if !isWatching, wanted, Date() >= watchAgainAfter {
            isWatching = true
            let away = alreadyAway
            alreadyAway = false
            let stayTime = scanWhenStaying ? PresenceGate.defaultStayTime : nil
            scanner.waitForSomeone(alreadyAway: away, stayTime: stayTime, arrived: { [weak self] in
                guard let self else { return }
                isWatching = false
                note("Someone is in view, looking for a match")
                send(.faceAppeared)
            }, failed: { [weak self] message in
                guard let self else { return }
                isWatching = false
                watchAgainAfter = Date().addingTimeInterval(30)
                note("Can't watch: \(message)")
            })
        }
    }

    private func startScan() {
        keyBaseline = nil
        isWatching = false
        let started = Date()
        scanStarted = started
        if showsAnimation { overlay.begin(onLockScreen: true) }
        scanner.scan(faces: faces, strictness: strictness, seconds: scanSeconds, live: { [weak self] live in
            guard let self else { return }
            cameraDelay = live.cameraDelay
            overlay.hint(live.missing == .movement ? "Blink" : nil)
            standDownIfTyping(since: started)
        }, finished: { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .accepted:
                alreadyAway = false
                overlay.succeed()
                send(.scanMatched)
            case .refused(let missing, let sawFace):
                alreadyAway = !sawFace
                if sawFace { overlay.fail() } else { overlay.dismiss() }
                note(sawFace ? "Not unlocked: \(missing.explanation)" : "Nobody in view")
                send(.scanFailed(sawFace: sawFace))
            case .failed(let message):
                overlay.dismiss()
                note("Scan failed: \(message)")
                send(.scanCancelled)
            }
        })
    }

    /// Someone typing the password by hand always wins over the camera.
    private func standDownIfTyping(since started: Date) {
        guard Date().timeIntervalSince(started) > 0.4 else { return }
        let now = SystemLock.keyPresses
        guard let baseline = keyBaseline else { keyBaseline = now; return }
        if now &- baseline > 1 {
            scanner.stop()
            overlay.dismiss()
            note("Stopped looking because someone was typing")
            send(.scanCancelled)
        }
    }

    private func typePassword() {
        guard let password else { send(.typingAborted); return }
        let matched = Date(), started = scanStarted, camera = cameraDelay
        let saver = monitor.screenSaverRunning
        let typed = Int(SystemLock.keyPresses &- monitor.keyPressesAtLock)
        Task {
            let sent = await Task.detached(priority: .userInitiated) {
                PasswordTyper.send(password, clearing: typed, endingScreenSaver: saver)
            }.value
            guard sent else {
                note("Matched, but the password wasn't typed")
                send(.typingAborted)
                return
            }
            for _ in 0..<60 {
                try? await Task.sleep(for: .milliseconds(100))
                if !SystemLock.isLocked {
                    // The unlock notification normally got here first; sending it twice is harmless.
                    func seconds(_ t: Double) -> String { t.formatted(.number.precision(.fractionLength(1))) }
                    note("Unlocked in \(seconds(Date().timeIntervalSince(started))) s (camera \(seconds(camera)), face \(seconds(matched.timeIntervalSince(started) - camera)), password \(seconds(Date().timeIntervalSince(matched))))")
                    // Where macOS hides the overlay on the lock screen, show the result now.
                    if showsAnimation {
                        note("Animation: \(overlay.report)")
                        if !overlay.isVisibleOnLockScreen { overlay.playSuccess(after: 0.6) }
                    }
                    send(.screenUnlocked)
                    return
                }
            }
            note("Matched, but the Mac stayed locked")
            send(.stillLockedAfterTyping)
        }
    }

    private func note(_ text: String) {
        log.insert(LogEntry(text: text), at: 0)
        if log.count > 30 { log.removeLast() }
    }

    // MARK: Touch ID and saved data

    /// Asks for Touch ID and loads the password and faces into memory until the app quits.
    func arm() async {
        guard !isArmed, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        let store = store
        do {
            let contents = try await Task.detached { try store.open(reason: "turn on face unlock") }.value
            guard let contents else { return }
            load(contents)
        } catch {
            problem = "Face unlock is still off. \(error.localizedDescription)"
        }
    }

    func disarm() {
        scanner.stop()
        isWatching = false
        password = nil
        faces = []
        isArmed = false
        policy.isArmed = false
    }

    private func load(_ contents: VaultContents) {
        password = SecretBytes(contents.password)
        faces = contents.faces
        isArmed = true
    }

    private func save(_ contents: VaultContents) async throws {
        let store = store
        try await Task.detached { try store.save(contents) }.value
        load(contents)
        hasVault = true
    }

    /// Returns nil on success, or what went wrong.
    func setPassword(_ text: String) async -> String? {
        guard !isBusy else { return "Please wait a moment." }
        isBusy = true
        defer { isBusy = false }
        guard VaultStore.isSupported else { return VaultStore.Failure.noSecureEnclave.localizedDescription }
        guard await Task.detached(operation: { Account.accepts(password: text) }).value else {
            return "macOS says that isn't your login password."
        }
        do {
            var saved = faces
            if store.exists, !isArmed {
                // Keep the faces that are already saved. Opening the vault shows Touch ID.
                let store = store
                saved = try await Task.detached { try store.open(reason: "change the saved password") }.value?.faces ?? []
            } else if await !Account.confirmOwner(reason: "save your password for face unlock") {
                return "Not confirmed, so nothing was saved."
            }
            try await save(VaultContents(password: text, faces: saved))
            send(.passwordReplaced)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func confirmFaceChange() async -> Bool {
        guard isArmed else { return false }
        return await Account.confirmOwner(reason: "change the saved faces")
    }

    func addFace(name: String, samples: [[Float]], eyeOpenness: Double) async -> String? {
        guard let password, faces.count < Self.maximumFaces else { return "The face couldn't be added." }
        let face = SavedFace(name: name.isEmpty ? "Face \(faces.count + 1)" : name,
                             samples: samples, eyeOpenness: eyeOpenness)
        guard face.samples.count == EnrolmentGuide.Pose.allCases.count else { return "Some samples were unusable. Try again." }
        do { try await save(VaultContents(password: password.string, faces: faces + [face])); return nil }
        catch { return error.localizedDescription }
    }

    func removeFace(_ face: SavedFace) async {
        guard let password, await confirmFaceChange() else { return }
        do { try await save(VaultContents(password: password.string, faces: faces.filter { $0.id != face.id })) }
        catch { problem = error.localizedDescription }
    }

    func eraseEverything() {
        disarm()
        do { try store.delete() } catch { problem = error.localizedDescription }
        log.removeAll()
        refresh()
    }

    /// macOS can remember a missing permission until the app is started again.
    func restart() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            guard error == nil else { return }
            Task { @MainActor in NSApp.terminate(nil) }
        }
    }

    // MARK: Start at login

    var startsAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch { problem = error.localizedDescription }
        }
    }
}

extension UnlockPolicy.Obstacle {
    var explanation: String {
        switch self {
        case .notLocked: "the Mac wasn't locked"
        case .notArmed: "setup isn't finished or face unlock is off"
        case .paused: "face unlock is paused"
        case .needsNewPassword: "it needs your new password"
        case .gaveUp: "it stopped after 5 refused faces"
        case .busy: "it was already looking"
        }
    }
}

extension ScanSession.Missing {
    var explanation: String {
        switch self {
        case .face: "no face"
        case .match: "the face didn't match"
        case .eyesOpen: "the eyes were closed"
        case .realness: "it didn't look like a live face"
        case .movement: "no blink or head turn was seen"
        case .deviceShape: "the face looked like it was on a screen or a print"
        }
    }
}
