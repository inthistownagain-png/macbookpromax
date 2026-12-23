import AppKit
import SwiftUI
import IslandCore

/// Floats above the menu bar and never activates the app.
final class IslandPanel: NSPanel {
    var mayBecomeKey = false
    var onCancel: () -> Void = {}

    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true
    }

    override var canBecomeKey: Bool { mayBecomeKey }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onCancel() }

    // AppKit otherwise pushes windows below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    // Take the keyboard only when a text area is clicked.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !isKeyWindow, hitsTextInput(event.locationInWindow) {
            mayBecomeKey = true
            makeKey()
        }
        super.sendEvent(event)
    }

    private func hitsTextInput(_ point: NSPoint) -> Bool {
        var view = contentView?.hitTest(point)
        while let v = view, v !== contentView {
            if v is NSTextField || v is NSTextInputClient { return true }
            view = v.superview
        }
        return false
    }
}

/// Lets a button work on the first click although the panel is not the key window.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class IslandController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private let panel: IslandPanel
    private var monitors: [Any] = []
    private var openTask: Task<Void, Never>?
    private var closeTask: Task<Void, Never>?
    private var dragCount = NSPasteboard(name: .drag).changeCount

    init(model: AppModel) {
        self.model = model
        panel = IslandPanel(frame: model.geometry.frame(for: .open))
        super.init()
        panel.delegate = self
        panel.contentView = FirstClickHostingView(rootView: IslandView(model: model))
        panel.onCancel = { [weak self] in self?.close() }
        panel.orderFrontRegardless()

        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseDown]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.pointer(type) }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.pointer(type) }
            return event
        }) { monitors.append(m) }

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    static func currentGeometry() -> NotchGeometry {
        let screens = NSScreen.screens
        guard let screen = screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? screens.first else {
            return NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1440, height: 900), topInset: 0, leftArea: nil, rightArea: nil)
        }
        return NotchGeometry(screen: screen.frame, topInset: screen.safeAreaInsets.top,
                             leftArea: screen.auxiliaryTopLeftArea, rightArea: screen.auxiliaryTopRightArea)
    }

    @objc private func screensChanged() {
        model.geometry = Self.currentGeometry()
        panel.setFrame(model.geometry.frame(for: .open), display: true)
        panel.orderFrontRegardless()
    }

    private var isInside: Bool {
        model.geometry.contains(NSEvent.mouseLocation, shape: model.shape, slop: model.isOpen ? 8 : 0)
    }

    private func pointer(_ type: NSEvent.EventType) {
        let inside = isInside
        // Outside the drawn shape, clicks go to whatever is underneath.
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        if type == .leftMouseDown { dragCount = NSPasteboard(name: .drag).changeCount }

        if inside {
            closeTask?.cancel()
            closeTask = nil
            guard !model.isOpen else { return }
            if type == .leftMouseDragged, isDraggingFiles {
                model.open(.shelf)
            } else if type == .mouseMoved, model.settings.values.openOnHover {
                openSoon()
            }
        } else {
            openTask?.cancel()
            openTask = nil
            if model.isOpen, type == .leftMouseDown { close() } else if model.isOpen { closeSoon() }
        }
    }

    private var isDraggingFiles: Bool {
        let board = NSPasteboard(name: .drag)
        return board.changeCount != dragCount && board.types?.contains(.fileURL) == true
    }

    private func openSoon() {
        guard openTask == nil else { return }
        openTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(140))
            guard let self, !Task.isCancelled else { return }
            self.openTask = nil
            if self.isInside { self.model.open(self.model.sign == nil ? self.model.activity?.kind.tab : nil) }
        }
    }

    private func closeSoon() {
        guard closeTask == nil else { return }
        closeTask = Task { [weak self] in
            // Wait while a button is held, so a drag out of the Shelf is not cut off.
            repeat { try? await Task.sleep(for: .milliseconds(320)) } while !Task.isCancelled && NSEvent.pressedMouseButtons != 0
            guard let self, !Task.isCancelled else { return }
            self.closeTask = nil
            // While someone is typing, only Escape or a click elsewhere closes the island.
            if !self.isInside, !self.panel.isKeyWindow { self.close() }
        }
    }

    func close() {
        let hadKeyboard = panel.isKeyWindow
        panel.mayBecomeKey = false
        model.isOpen = false
        model.mirror.stop()
        panel.ignoresMouseEvents = !isInside
        if hadKeyboard {
            // Ordering out hands the keyboard back to the window that had it.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        panel.mayBecomeKey = false
        if !isInside, model.isOpen { closeSoon() }
    }
}
