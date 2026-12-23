import AppKit
import SwiftUI
import Combine
import DockCore

/// Owns the Dock window: decides what is in it, where it sits, and what clicks do.
@MainActor final class DockController: DockViewDelegate {
    let store: Store, engine: Engine, apps = Apps()
    var openSettings: () -> Void = {}
    private let panel: NSPanel
    private let view = DockView()
    private let glass: NSView
    private let cards: CardPresenter
    private var page = 0
    private var overflow = WidgetOverflow.split(count: 0, capacity: 1, mode: .pages, page: 0)
    private var folders: [String: [ActiveDownload]] = [:]
    private var badges: [String: String] = [:]
    private var bounces: [(tile: Tile, start: Date, count: Double)] = []
    private var monitors: [Any] = []
    private var animation: Ticker?
    private var slowTicker: Ticker?
    private var hovering = false
    private var leftAt: Date?
    private var bag: Set<AnyCancellable> = []

    init(store: Store, engine: Engine) {
        self.store = store; self.engine = engine
        cards = CardPresenter(store: store, engine: engine)
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        glass = Self.makeGlass(cornerRadius: 20)
        let root = NSView()
        panel.contentView = root
        root.addSubview(glass)
        root.addSubview(view)
        view.autoresizingMask = [.width, .height]
        view.delegate = self
        view.onMove = { [weak self] in self?.pointerMoved() }
        view.registerForDraggedTypes([.fileURL])

        store.changed = { [weak self] in onMain { self?.rebuild() } }
        apps.changed = { [weak self] in self?.rebuild() }
        apps.launched = { [weak self] path in
            guard let self else { return }
            self.store.state.noteLaunched(path)
        }
        engine.rang = { [weak self] id in self?.bounce(.widget(id), count: 5) }
        engine.objectWillChange.sink { [weak self] _ in onMain { self?.refreshContent() } }.store(in: &bag)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        }

        // The window covers a strip of the screen, so it lets clicks through except over the Dock itself.
        // These monitors see the pointer elsewhere; the view reports it over the Dock.
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in MainActor.assumeIsolated { self?.pointerMoved() } }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in MainActor.assumeIsolated { self?.pointerMoved() }; return e }) { monitors.append(m) }
        slowTicker = Ticker(2) { [weak self] in self?.slowTick() }
        rebuild()
        slowTick()
        panel.orderFrontRegardless()
    }

    /// Liquid Glass on macOS 26 and later, frosted glass before that.
    static func makeGlass(cornerRadius: Double) -> NSView {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let g = NSGlassEffectView()
            g.cornerRadius = cornerRadius
            return g
        }
        #endif
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.wantsLayer = true
        v.layer?.cornerRadius = cornerRadius
        v.layer?.masksToBounds = true
        return v
    }

    // MARK: Contents

    private func rebuild() {
        guard let screen = NSScreen.screens.first else { return }
        let s = store.state.settings
        if !s.autoHide { view.reveal = 1 }
        let vertical = s.position.isVertical
        let length = vertical ? screen.visibleFrame.height : screen.frame.width
        let deep = s.peakSize + 70
        let area = screen.frame
        let frame: NSRect
        switch s.position {
        case .bottom: frame = NSRect(x: area.minX, y: area.minY, width: area.width, height: deep)
        case .left: frame = NSRect(x: area.minX, y: screen.visibleFrame.minY, width: deep + 200, height: length)
        case .right: frame = NSRect(x: area.maxX - deep - 200, y: screen.visibleFrame.minY, width: deep + 200, height: length)
        }
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        view.frame = NSRect(origin: .zero, size: frame.size)

        let pinnedApps = store.state.pinned.filter { $0.kind == .app }.map(\.path)
        var before: [Tile] = pinnedApps.map { .app(path: $0, pinned: true) }
        before += apps.order.filter { !pinnedApps.contains($0) }.map { .app(path: $0, pinned: false) }
        let recents = store.state.visibleRecents(running: Set(apps.running.keys)).filter { FileManager.default.fileExists(atPath: $0) }
        if !recents.isEmpty { before += [.divider] + recents.map { .app(path: $0, pinned: false) } }
        var after: [Tile] = store.state.pinned.filter { $0.kind == .folder }.map { .folder(path: $0.path) }
        if s.showTrash { after.append(.trash) }

        // Whatever room apps and folders leave goes to widgets. Magnification needs some spare length too.
        let gap = DockView.gap, wide = vertical ? 1.0 : 2.2
        let widgets = store.state.widgets
        let fixed = (before + after).reduce(0) { $0 + $1.spec.ratio * s.iconSize + gap } + s.iconSize
        let usable = length - 40 - (s.magnify ? (s.peakSize - s.iconSize) * 3 : 0)
        let capacity = max(1, Int((usable - fixed) / (wide * s.iconSize + gap)))
        overflow = .split(count: widgets.count, capacity: capacity, mode: s.overflow, page: page)
        page = overflow.page
        var middle: [Tile] = widgets[overflow.visible].map { .widget($0.id) }
        if overflow.hasMore { middle.append(.more) }

        view.tiles = before
        for part in [middle, after] where !part.isEmpty { view.tiles += (view.tiles.isEmpty ? [] : [.divider]) + part }
        view.specs = view.tiles.map { t in
            if case .widget(let id) = t, !vertical, store.widget(id)?.kind.isWide == true { return TileSpec(ratio: wide) }
            return t.spec
        }
        view.settings = s
        view.base = DockLayout.fittedBase(view.specs, base: s.iconSize, gap: gap, available: usable)
        refreshContent()
    }

    private func refreshContent() {
        view.content = view.tiles.map(content)
        glass.frame = view.barRect
        view.needsDisplay = true
    }

    private func content(_ t: Tile) -> TileContent {
        var c = TileContent()
        switch t {
        case .app(let path, _):
            c.image = apps.icon(path); c.label = apps.name(path); c.running = apps.running[path] != nil; c.badge = badges[c.label]
        case .folder(let path):
            c.image = apps.icon(path); c.label = apps.name(path)
            if let d = folders[path], !d.isEmpty {
                let known = d.compactMap(\.fraction)
                c.progress = known.isEmpty ? 0 : known.reduce(0, +) / Double(known.count)
                c.badge = "\(d.count)"
            }
        case .widget(let id):
            guard let w = store.widget(id) else { return c }
            c.face = engine.face(w); c.label = w.kind.title
            if w.kind == .photoFrame, let p = w.data.path { c.image = photo(p) }
        case .more:
            c.face = store.state.settings.overflow == .stack ? TileFace(symbol: "square.stack.3d.up.fill") : TileFace(symbol: "chevron.right", text: "\(overflow.page + 1)/\(overflow.pageCount)")
            c.label = store.state.settings.overflow == .stack ? "More widgets" : "Next widgets"
        case .trash: c.image = NSImage(named: NSImage.trashEmptyName); c.label = "Trash"
        case .divider: break
        }
        return c
    }
    private var photos: [String: NSImage] = [:]
    private func photo(_ path: String) -> NSImage? {
        if photos[path] == nil { photos[path] = NSImage(contentsOfFile: path) }
        return photos[path]
    }

    /// Folder contents and badges, read in the background.
    private func slowTick() {
        let paths = store.state.pinned.filter { $0.kind == .folder }.map(\.path)
        let wantsBadges = store.state.settings.showBadges
        guard !paths.isEmpty || wantsBadges || !badges.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async {
            var found: [String: [ActiveDownload]] = [:]
            for p in paths { found[p] = FolderListing.downloads(in: FolderListing.read(URL(fileURLWithPath: p))) }
            let b = wantsBadges ? Badges.read() : [:]
            onMain { [weak self] in
                guard let self else { return }
                for (p, now) in found where now.count < (self.folders[p] ?? []).count { self.bounce(.folder(path: p), count: 2) }
                guard found != self.folders || b != self.badges else { return }
                self.folders = found; self.badges = b
                self.refreshContent()
            }
        }
    }

    // MARK: Pointer and animation

    private func pointerMoved() {
        let mouse = NSEvent.mouseLocation
        let local = NSPoint(x: mouse.x - panel.frame.minX, y: mouse.y - panel.frame.minY)
        let s = view.settings
        var inside = view.reveal > 0.5 && view.contains(local)
        if s.autoHide, view.reveal < 0.5, atEdge(mouse) { inside = true }
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        if inside { view.pointer = view.along(local) }
        if inside != hovering { hovering = inside; leftAt = inside ? nil : Date(); animate() }
        if inside { glass.frame = view.barRect; view.needsDisplay = true }
    }
    private func atEdge(_ p: NSPoint) -> Bool {
        guard let a = NSScreen.screens.first?.frame, a.insetBy(dx: -1, dy: -1).contains(p) else { return false }
        switch view.settings.position {
        case .bottom: return p.y <= a.minY + 1
        case .left: return p.x <= a.minX + 1
        case .right: return p.x >= a.maxX - 2
        }
    }

    private func bounce(_ t: Tile, count: Double) {
        guard store.state.settings.launchAnimation == .bounce, !bounces.contains(where: { $0.tile == t }) else { return }
        bounces.append((t, Date(), count))
        animate()
    }

    /// Runs at 60 frames a second only while something is moving.
    private func animate() {
        guard animation == nil else { return }
        animation = Ticker(1.0 / 60) { [weak self] in self?.step() }
    }
    private func step() {
        func ease(_ v: inout Double, to target: Double, by step: Double) { v = v < target ? min(target, v + step) : max(target, v - step) }
        ease(&view.amount, to: hovering ? 1 : 0, by: 0.12)
        let waiting = !hovering && (leftAt.map { Date().timeIntervalSince($0) < 0.5 } ?? false)
        let target = !view.settings.autoHide || hovering || waiting || cards.isOpen ? 1.0 : 0.0
        ease(&view.reveal, to: target, by: 0.09)
        if !hovering, view.amount == 0 { view.pointer = nil }
        let period = 0.55
        bounces.removeAll { Date().timeIntervalSince($0.start) > period * $0.count }
        view.bounce = [:]
        for b in bounces {
            if let i = view.tiles.firstIndex(of: b.tile) {
                let t = (Date().timeIntervalSince(b.start) / period).truncatingRemainder(dividingBy: 1)
                view.bounce[i] = 4 * t * (1 - t) * view.base * 0.4
            }
        }
        glass.frame = view.barRect
        view.needsDisplay = true
        let settled = view.amount == (hovering ? 1 : 0) && view.reveal == target && !(waiting && view.settings.autoHide)
        if settled, bounces.isEmpty, !(cards.isOpen && view.settings.autoHide) { animation?.stop(); animation = nil }
    }

    // MARK: Actions

    private func anchor(_ i: Int) -> NSRect {
        view.tileRect(i).offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
    }

    func dockClicked(_ i: Int) {
        guard view.tiles.indices.contains(i) else { return }
        let t = view.tiles[i]
        switch t {
        case .app(let path, _):
            if NSEvent.modifierFlags.contains(.command) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]); return }
            if apps.running[path] == nil { bounce(t, count: 3) }
            apps.open(path)
        case .folder(let path): cards.toggleFolder(path, at: anchor(i), position: view.settings.position); animate()
        case .widget(let id):
            guard let w = store.widget(id) else { return }
            if !engine.quickAction(w) { cards.toggleWidget(w, at: anchor(i), position: view.settings.position); animate() }
        case .more:
            if view.settings.overflow == .pages { page += 1; rebuild() }
            else { cards.toggleStack(Array(store.state.widgets[overflow.visible.upperBound...]), at: anchor(i), position: view.settings.position); animate() }
        case .trash: NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash"))
        case .divider: break
        }
    }

    func dockHeld(_ i: Int) {
        guard view.tiles.indices.contains(i) else { return }
        if case .widget(let id) = view.tiles[i], let w = store.widget(id) { cards.toggleWidget(w, at: anchor(i), position: view.settings.position); animate(); return }
        let r = view.tileRect(i)
        dockMenu(i).popUp(positioning: nil, at: NSPoint(x: r.minX, y: r.maxY + 8), in: view)
    }

    func dockMenu(_ i: Int?) -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        if let i, view.tiles.indices.contains(i) {
            switch view.tiles[i] {
            case .app(let path, let pinned):
                let app = apps.running[path]
                m.addItem(ActionItem("Open") { [weak self] in self?.apps.open(path) })
                m.addItem(ActionItem("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) })
                m.addItem(ActionItem(pinned ? "Remove from Dock" : "Keep in Dock") { [weak self] in
                    if pinned { self?.store.state.pinned.removeAll { $0.path == path } } else { self?.store.state.pinned.append(PinnedItem(.app, path: path)) }
                })
                if let app {
                    m.addItem(.separator())
                    m.addItem(ActionItem(app.isHidden ? "Show" : "Hide") { if app.isHidden { app.unhide() } else { app.hide() } })
                    m.addItem(ActionItem("Quit") { app.terminate() })
                }
            case .folder(let path):
                m.addItem(ActionItem("Open in Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) })
                m.addItem(ActionItem("Remove from Dock") { [weak self] in self?.store.state.pinned.removeAll { $0.path == path } })
            case .widget(let id):
                m.addItem(ActionItem("Open Card") { [weak self] in
                    guard let self, let w = self.store.widget(id) else { return }
                    self.cards.toggleWidget(w, at: self.anchor(i), position: self.view.settings.position)
                })
                m.addItem(ActionItem("Remove Widget") { [weak self] in self?.store.state.widgets.removeAll { $0.id == id } })
            case .trash:
                m.addItem(ActionItem("Open") { [weak self] in self?.dockClicked(i) })
                m.addItem(ActionItem("Empty Trash…") { [weak self] in self?.emptyTrash() })
            case .more, .divider: break
            }
            m.addItem(.separator())
        }
        m.addItem(ActionItem("Hide Automatically", checked: store.state.settings.autoHide) { [weak self] in self?.store.state.settings.autoHide.toggle(); self?.animate() })
        m.addItem(ActionItem("Magnification", checked: store.state.settings.magnify) { [weak self] in self?.store.state.settings.magnify.toggle() })
        m.addItem(ActionItem("\(AppInfo.name) Settings…") { [weak self] in self?.openSettings() })
        m.addItem(.separator())
        m.addItem(ActionItem("Quit \(AppInfo.name)") { NSApp.terminate(nil) })
        return m
    }

    private func emptyTrash() {
        let a = NSAlert()
        a.messageText = "Permanently erase the items in the Trash?"
        a.informativeText = "You can't undo this."
        a.addButton(withTitle: "Cancel")
        a.addButton(withTitle: "Empty Trash").hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertSecondButtonReturn { Shell.run("osascript", ["-e", "tell application \"Finder\" to empty trash"], timeout: 600) }
    }

    func dockMoved(from: Int, to: Int) -> Bool {
        guard view.tiles.indices.contains(from), view.tiles.indices.contains(to) else { return false }
        switch (view.tiles[from], view.tiles[to]) {
        case (.app(let a, true), .app(let b, true)), (.folder(let a), .folder(let b)):
            guard let i = store.state.pinned.firstIndex(where: { $0.path == a }), let j = store.state.pinned.firstIndex(where: { $0.path == b }) else { return false }
            store.state.pinned.insert(store.state.pinned.remove(at: i), at: j)
        case (.widget(let a), .widget(let b)):
            guard let i = store.state.widgets.firstIndex(where: { $0.id == a }), let j = store.state.widgets.firstIndex(where: { $0.id == b }) else { return false }
            store.state.widgets.insert(store.state.widgets.remove(at: i), at: j)
        default: return false
        }
        rebuild()
        return true
    }

    func dockDraggedOut(_ i: Int) {
        guard view.tiles.indices.contains(i) else { return }
        switch view.tiles[i] {
        case .app(let path, true), .folder(let path): store.state.pinned.removeAll { $0.path == path }
        case .widget(let id): store.state.widgets.removeAll { $0.id == id }
        default: break
        }
    }

    func dockDropped(_ files: [URL], on i: Int?) -> Bool {
        if let i, view.tiles.indices.contains(i) {
            switch view.tiles[i] {
            case .trash: NSWorkspace.shared.recycle(files, completionHandler: nil); return true
            case .folder(let path):
                let folder = URL(fileURLWithPath: path)
                // moveItem refuses to replace a file, so nothing is overwritten.
                return files.filter { (try? FileManager.default.moveItem(at: $0, to: folder.appendingPathComponent($0.lastPathComponent))) == nil }.isEmpty
            case .widget(let id) where store.widget(id)?.kind == .shelf:
                store.update(id) { d in d.items = (d.items ?? []) + files.map(\.path).filter { !(d.items ?? []).contains($0) } }
                return true
            case .app(let path, _) where !files.contains(where: { $0.pathExtension == "app" }): apps.open(path, files: files); return true
            default: break
            }
        }
        var added = false
        for f in files where !store.state.pinned.contains(where: { $0.path == f.path }) {
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: f.path, isDirectory: &isFolder), isFolder.boolValue else { continue }
            store.state.pinned.append(PinnedItem(f.pathExtension == "app" ? .app : .folder, path: f.path))
            added = true
        }
        return added
    }
}
