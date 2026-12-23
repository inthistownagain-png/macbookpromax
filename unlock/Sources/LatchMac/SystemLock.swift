import AppKit
import CoreGraphics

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
    enum Event { case locked, unlocked, woke, space }

    var onEvent: ((Event) -> Void)?
    /// Key presses counted by the system when the screen locked.
    private(set) var keyPressesAtLock: UInt32 = 0

    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []
    private var timer: Timer?
    private var spaceWasDown = false
    private var displayAsleep = false
    private var isLocked = false

    func start() {
        guard tokens.isEmpty else { return }
        let distributed = DistributedNotificationCenter.default()
        let workspace = NSWorkspace.shared.notificationCenter
        observe(distributed, "com.apple.screenIsLocked") { $0.setLocked(true) }
        observe(distributed, "com.apple.screenIsUnlocked") { $0.setLocked(false) }
        observe(distributed, "com.apple.screensaver.didstop") { $0.woke() }
        observe(workspace, NSWorkspace.screensDidSleepNotification.rawValue) { $0.displayAsleep = true }
        observe(workspace, NSWorkspace.screensDidWakeNotification.rawValue) { $0.woke() }
        if SystemLock.isLocked { setLocked(true) }
    }

    func stop() {
        for (center, token) in tokens { center.removeObserver(token) }
        tokens.removeAll()
        timer?.invalidate(); timer = nil
    }

    private func observe(_ center: NotificationCenter, _ name: String,
                         _ action: @escaping @MainActor (LockMonitor) -> Void) {
        let token = center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
        tokens.append((center, token))
    }

    private func setLocked(_ locked: Bool) {
        guard locked != isLocked else { return }
        isLocked = locked
        timer?.invalidate(); timer = nil
        if locked {
            keyPressesAtLock = SystemLock.keyPresses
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
        displayAsleep = false
        // The wake and lock notifications can arrive in either order.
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
        if down, !spaceWasDown { onEvent?(.space) }
    }
}
