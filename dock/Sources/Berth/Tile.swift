import AppKit
import DockCore

/// One thing in the Dock, in the order it is drawn.
enum Tile: Equatable {
    case app(path: String, pinned: Bool)
    case folder(path: String)
    case widget(UUID)
    case more
    case divider
    case trash

    var spec: TileSpec { self == .divider ? .divider : TileSpec() }
}

/// Opens apps and files, and keeps track of what is running.
@MainActor final class Apps {
    var changed: () -> Void = {}
    var launched: (String) -> Void = { _ in }
    private(set) var running: [String: NSRunningApplication] = [:]
    private(set) var order: [String] = []
    private var icons: [String: NSImage] = [:]
    private var observers: [NSObjectProtocol] = []

    init() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didActivateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let path = app?.activationPolicy == .regular ? app?.bundleURL?.path : nil
                let isLaunch = name == NSWorkspace.didLaunchApplicationNotification
                MainActor.assumeIsolated {
                    self?.refresh()
                    if isLaunch, let path { self?.launched(path) }
                    self?.changed()
                }
            })
        }
        refresh()
    }

    func refresh() {
        let mine = ProcessInfo.processInfo.processIdentifier
        let list = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != mine }
        running = [:]
        for a in list { if let p = a.bundleURL?.path { running[p] = a } }
        order = order.filter { running[$0] != nil }
        for a in list { if let p = a.bundleURL?.path, !order.contains(p) { order.append(p) } }
    }

    func icon(_ path: String) -> NSImage {
        if let i = icons[path] { return i }
        let i = NSWorkspace.shared.icon(forFile: path)
        i.size = NSSize(width: 256, height: 256)
        icons[path] = i
        return i
    }
    func name(_ path: String) -> String {
        let n = FileManager.default.displayName(atPath: path)
        return n.hasSuffix(".app") ? String(n.dropLast(4)) : n
    }
    /// Opening an app that is already running brings it forward and restores a window, as the macOS Dock does.
    func open(_ path: String, files: [URL] = []) {
        let url = URL(fileURLWithPath: path), config = NSWorkspace.OpenConfiguration()
        if files.isEmpty { NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil) }
        else { NSWorkspace.shared.open(files, withApplicationAt: url, configuration: config, completionHandler: nil) }
    }
}
