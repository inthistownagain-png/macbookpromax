import AppKit
import SwiftUI
import DockCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: Store!
    private var engine: Engine!
    private var dock: DockController!
    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var signals: [DispatchSourceSignal] = []
    private var effectWatcher: Ticker?
    private var effect = MinimizeEffect.genie

    func applicationDidFinishLaunching(_ note: Notification) {
        store = Store()
        engine = Engine(store: store)
        dock = DockController(store: store, engine: engine)
        dock.openSettings = { [weak self] in self?.showSettings() }
        addMenus()

        // Ctrl-C and `kill` also put the macOS Dock back. The watcher covers crashes and force quits.
        for s in [SIGINT, SIGTERM, SIGHUP] {
            signal(s) { _ in } // an empty handler, because tools we start would inherit SIG_IGN and ignore being stopped
            let source = DispatchSource.makeSignalSource(signal: s, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
            source.resume()
            signals.append(source)
        }
        effect = store.state.settings.minimizeEffect
        SystemDock.startWatcher()
        if !SystemDock.hide(effect: effect) {
            let a = NSAlert()
            a.messageText = "The macOS Dock was left as it is"
            a.informativeText = "\(AppInfo.name) couldn't save your current Dock settings, so it didn't change them. Both Docks will show."
            a.runModal()
        }
        effectWatcher = Ticker(1) { [weak self] in
            guard let self, self.store.state.settings.minimizeEffect != self.effect else { return }
            self.effect = self.store.state.settings.minimizeEffect
            SystemDock.hide(effect: self.effect)
        }
    }

    func applicationWillTerminate(_ note: Notification) {
        store?.save()
        engine?.setAwake(false)
        SystemDock.restore()
    }

    /// Opening the app again while it runs shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { showSettings(); return false }

    private func addMenus() {
        // A second way to quit that doesn't depend on the Dock window working.
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: AppInfo.name)
        let m = NSMenu()
        m.addItem(ActionItem("Settings…") { [weak self] in self?.showSettings() })
        m.addItem(.separator())
        m.addItem(ActionItem("Quit \(AppInfo.name)") { NSApp.terminate(nil) })
        item.menu = m
        statusItem = item

        // Text fields need an Edit menu for copy and paste to work.
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        main.addItem(NSMenuItem())
        let holder = NSMenuItem()
        holder.submenu = edit
        main.addItem(holder)
        NSApp.mainMenu = main
    }

    private func showSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 560), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "\(AppInfo.name) Settings"
            w.contentView = NSHostingView(rootView: SettingsView(store: store))
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
