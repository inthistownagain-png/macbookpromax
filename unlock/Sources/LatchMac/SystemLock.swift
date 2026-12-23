import AppKit
import CoreGraphics
import LatchCore

/// Reads whether this user's screen is locked right now.
///
/// Apple offers no supported API for this. The session dictionary key and the notification names
/// below are undocumented, long-lived and widely used, and could change in any macOS update.
enum SystemLock {
    static var isLocked: Bool {
        guard let info = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        // With fast user switching, only the session on the screen may type.
        guard (info["kCGSSessionOnConsoleKey"] as? NSNumber)?.boolValue ?? false else { return false }
        return (info["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue ?? false
    }

    static var keyPresses: UInt32 {
        CGEventSource.counterForEventType(.hidSystemState, eventType: .keyDown)
    }
}

/// Reports locking, unlocking, waking, and the Space key while locked.
@MainActor
final class LockMonitor {
    enum Event { case locked, unlocked, slept, woke, space }

    var onEvent: ((Event) -> Void)?
    /// Key presses counted by the system when the screen locked.
    private(set) var keyPressesAtLock: UInt32 = 0

    private var observers: [DistributedObserver] = []
    private var tokens: [NSObjectProtocol] = []
    private var activity: NSObjectProtocol?
    private var loneKey = LoneKeyDetector(count: 0)
    private var timer: Timer?
    private var spaceWasDown = false
    private(set) var displayAsleep = false
    private(set) var screenSaverRunning = false
    private var isLocked = false

    func start() {
        guard tokens.isEmpty else { return }
        observers = [
            DistributedObserver("com.apple.screenIsLocked") { [weak self] in self?.setLocked(true) },
            DistributedObserver("com.apple.screenIsUnlocked") { [weak self] in self?.setLocked(false) },
            DistributedObserver("com.apple.screensaver.didstart") { [weak self] in self?.screenSaverRunning = true },
            DistributedObserver("com.apple.screensaver.didstop") { [weak self] in
                self?.screenSaverRunning = false
                self?.woke()
            },
        ]
        observe(NSWorkspace.screensDidSleepNotification) {
            $0.displayAsleep = true
            $0.onEvent?(.slept)
        }
        observe(NSWorkspace.screensDidWakeNotification) { $0.woke() }
        checkLock()
    }

    func stop() {
        observers.forEach { $0.cancel() }
        observers.removeAll()
        for token in tokens { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        tokens.removeAll()
        endActivity()
        timer?.invalidate(); timer = nil
    }

    /// Catches a lock or unlock whose notification never arrived. Called every two seconds.
    func checkLock() { setLocked(SystemLock.isLocked) }

    private func observe(_ name: Notification.Name, _ action: @escaping @MainActor (LockMonitor) -> Void) {
        tokens.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        })
    }

    private func endActivity() {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    private func setLocked(_ locked: Bool) {
        guard locked != isLocked else { return }
        isLocked = locked
        timer?.invalidate(); timer = nil
        endActivity()
        if !locked { screenSaverRunning = false }
        if locked {
            // Without this, macOS slows a windowless app down so much that key checks are missed.
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "Watching the lock screen")
            keyPressesAtLock = SystemLock.keyPresses
            loneKey = LoneKeyDetector(count: keyPressesAtLock)
            spaceWasDown = true // ignore a Space that is already held
            // Key events aren't delivered while a password field is active, so the key's
            // state is read instead. It runs only while locked with the display on.
            let t = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkSpace() }
            }
            t.tolerance = 0.03
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        onEvent?(locked ? .locked : .unlocked)
    }

    private func woke() {
        checkLock()
        displayAsleep = false
        // The wake and lock notifications can arrive in either order.
        if isLocked {
            onEvent?(.woke)
            return
        }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self else { return }
            if SystemLock.isLocked, !self.isLocked { self.setLocked(true) }
            if self.isLocked { self.onEvent?(.woke) }
        }
    }

    private func checkSpace() {
        guard !displayAsleep else { return }
        let down = CGEventSource.keyState(.hidSystemState, key: 49)
        defer { spaceWasDown = down }
        let lone = loneKey.update(count: SystemLock.keyPresses, time: ProcessInfo.processInfo.systemUptime)
        if (down && !spaceWasDown) || lone { onEvent?(.space) }
    }
}
