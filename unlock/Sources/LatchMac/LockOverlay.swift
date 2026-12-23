import AppKit
import LatchCore
import SwiftUI

/// Shows the scan animation at the notch, above the lock screen where macOS lets it.
///
/// Drawing over the lock screen takes calls from Apple's private SkyLight framework. They work
/// on some macOS versions and are refused on others (reported on 27.2.1). Then the result is
/// played on the desktop right after unlocking.
@MainActor
final class LockOverlay {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
        override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
    }

    private var panel: Panel?
    private var state = ScanViewState()
    private var run = 0
    private(set) var isVisibleOnLockScreen = false

    /// Starts the scanning animation.
    func begin(onLockScreen: Bool) {
        close()
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens.first
        else { return }
        let state = ScanViewState()
        self.state = state

        let size = CGSize(width: 320, height: 240)
        let panel = Panel(contentRect: NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                                              width: size.width, height: size.height),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.canBecomeVisibleWithoutLogin = true
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: ScanView(state: state, notch: Self.notch(of: screen)))
        panel.orderFrontRegardless()
        self.panel = panel
        isVisibleOnLockScreen = onLockScreen && SkyLight.shared?.raise(panel.windowNumber) == true
        state.phaseStart = Date()
        DispatchQueue.main.async { withAnimation(.spring(duration: 0.42, bounce: 0.28)) { state.expanded = true } }
    }

    func hint(_ text: String?) {
        if panel != nil, state.hint != text { state.hint = text }
    }

    func succeed() { finish(.success(after: elapsed), hold: ScanArt.successDuration) }
    func fail() { finish(.failure(after: elapsed), hold: ScanArt.failureDuration) }

    /// The whole animation in short form, for the desktop.
    func playSuccess() {
        begin(onLockScreen: false)
        let mine = run
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            if run == mine { succeed() }
        }
    }

    func dismiss() {
        guard panel != nil else { return }
        run += 1
        let mine = run
        withAnimation(.easeIn(duration: 0.18)) { state.expanded = false }
        Task {
            try? await Task.sleep(for: .milliseconds(220))
            if run == mine { close() }
        }
    }

    private var elapsed: Double { Date().timeIntervalSince(state.phaseStart) }

    private func finish(_ phase: ScanArt.Phase, hold: Double) {
        guard panel != nil else { return }
        state.hint = nil
        state.phaseStart = Date()
        state.phase = phase
        run += 1
        let mine = run
        Task {
            try? await Task.sleep(for: .seconds(hold))
            if run == mine { dismiss() }
        }
    }

    private func close() {
        run += 1
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
    }

    /// Size of the notch, or a thin strip where the tile can grow from on other Macs.
    private static func notch(of screen: NSScreen) -> CGSize {
        guard screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea
        else { return CGSize(width: 120, height: 2) }
        return CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
    }
}

/// The few private window-server calls the overlay needs, looked up while running so the app
/// still works if Apple removes them.
@MainActor
private final class SkyLight {
    static let shared = SkyLight()

    private typealias MainConnection = @convention(c) () -> Int32
    private typealias CreateSpace = @convention(c) (Int32, Int32, Int32) -> UInt64
    private typealias SetLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32

    private let connection: Int32
    private let space: UInt64
    private let show: ShowSpaces
    private let add: AddWindows

    private init?() {
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        func find<T>(_ name: String, _ type: T.Type) -> T? { dlsym(library, name).map { unsafeBitCast($0, to: type) } }
        guard let main = find("SLSMainConnectionID", MainConnection.self),
              let create = find("SLSSpaceCreate", CreateSpace.self),
              let setLevel = find("SLSSpaceSetAbsoluteLevel", SetLevel.self),
              let show = find("SLSShowSpaces", ShowSpaces.self),
              let add = find("SLSSpaceAddWindowsAndRemoveFromSpaces", AddWindows.self) else { return nil }
        connection = main()
        space = create(connection, 1, 0)
        guard space != 0 else { return nil }
        self.show = show
        self.add = add
        // 400 sits above the lock screen.
        _ = setLevel(connection, space, 400)
    }

    /// Moves a window above the lock screen. False when macOS refuses.
    func raise(_ window: Int) -> Bool {
        let refused: Int32 = 3
        // On macOS 27 a working call can return other odd values, so only this one counts.
        let shown = show(connection, [space] as CFArray)
        let added = add(connection, space, [window] as CFArray, 7)
        return shown != refused && added != refused
    }
}
