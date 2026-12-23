import AppKit
import DockCore

/// Hides the macOS Dock while the app runs and puts the user's settings back afterwards.
/// The original settings go to disk before anything changes, so a crash can't lose them.
enum SystemDock {
    private static let domain = "com.apple.dock" as CFString
    private static var file: URL { AppInfo.supportFolder.appendingPathComponent("original-dock.json") }

    static func value(_ key: String) -> Any? {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(key as CFString, domain)
    }

    @discardableResult static func hide(effect: MinimizeEffect) -> Bool {
        if !FileManager.default.fileExists(atPath: file.path) {
            var original = SystemDockSnapshot(autohide: value("autohide") as? Bool,
                                              autohideDelay: value("autohide-delay") as? Double,
                                              autohideTime: value("autohide-time-modifier") as? Double,
                                              minimizeEffect: value("mineffect") as? String)
            if original.isOurs { original = SystemDockSnapshot() }
            guard let data = try? JSONEncoder().encode(original), (try? data.write(to: file, options: .atomic)) != nil else { return false }
        }
        write(.hidden(effect: effect))
        return true
    }

    static func restore() {
        guard let data = try? Data(contentsOf: file), let original = try? JSONDecoder().decode(SystemDockSnapshot.self, from: data) else { return }
        write(original)
        try? FileManager.default.removeItem(at: file)
    }

    private static func write(_ s: SystemDockSnapshot) {
        func set(_ key: String, _ v: CFPropertyList?) { CFPreferencesSetAppValue(key as CFString, v, domain) }
        set("autohide", s.autohide.map { $0 as CFBoolean })
        set("autohide-delay", s.autohideDelay.map { $0 as CFNumber })
        set("autohide-time-modifier", s.autohideTime.map { $0 as CFNumber })
        set("mineffect", s.minimizeEffect.map { $0 as CFString })
        CFPreferencesAppSynchronize(domain)
        _ = Shell.wait("killall", ["Dock"], timeout: 5) // macOS starts it again with the new settings
    }

    /// The user's own Dock contents, used the first time the app opens.
    static func pinnedItems() -> [PinnedItem] {
        let apps = SystemDockImport.paths(value("persistent-apps") as? [[String: Any]] ?? [])
        let others = SystemDockImport.paths(value("persistent-others") as? [[String: Any]] ?? [])
        let finder = PinnedItem(.app, path: "/System/Library/CoreServices/Finder.app")
        let list = [finder] + apps.filter { $0 != finder.path }.map { PinnedItem(.app, path: $0) } + others.map { PinnedItem(.folder, path: $0) }
        return list.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    // MARK: Watcher

    /// Starts a second copy of this program whose only job is to restore the Dock if we crash or are force-quit.
    static func startWatcher() {
        guard let path = Bundle.main.executablePath else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["--watch", String(ProcessInfo.processInfo.processIdentifier)]
        try? p.run()
    }

    static func watch(_ pid: pid_t) -> Never {
        for s in [SIGINT, SIGTERM, SIGHUP] { signal(s, SIG_IGN) }
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        source.setEventHandler { restore(); exit(0) }
        source.resume()
        if kill(pid, 0) != 0 { restore(); exit(0) }
        dispatchMain()
    }
}
