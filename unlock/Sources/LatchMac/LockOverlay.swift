import AppKit
import LatchCore
import SwiftUI

/// Shows the scan animation at the notch, above the lock screen where macOS lets it.
///
/// Drawing over the lock screen takes calls from Apple's private SkyLight framework. They work
/// on some macOS versions (reported on 27.0.1) and are refused on others (27.2.1). There the
/// result is played on the desktop right after unlocking.
@MainActor
final class LockOverlay {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
        override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
    }

    private var panel: Panel?
    private var state: ScanViewState?
    private var run = 0
    private var shownHint: String?
    private(set) var isVisibleOnLockScreen = false
    /// What happened last, for the activity list.
    private(set) var report = ""

    /// Starts the scanning animation.
    func begin(onLockScreen: Bool) {
        close()
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens.first
        else { report = "no screen found"; return }
        // The tile grows and swings, so the window leaves room around it.
        let size = CGSize(width: 420, height: 300)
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
        panel.level = onLockScreen ? NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1) : .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let frame = panel.frame
        let state = ScanViewState(calm: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        self.state = state
        let content = NSHostingView(rootView: ScanView(state: state, notch: Self.notch(of: screen)))
        // Otherwise the view shrinks the window to the closed tile, which has almost no size.
        content.sizingOptions = []
        panel.contentView = content
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        self.panel = panel
        isVisibleOnLockScreen = false
        if !onLockScreen {
            report = "shown on the desktop"
        } else if let result = SkyLight.shared?.raise(panel.windowNumber) {
            isVisibleOnLockScreen = result.worked
            report = (result.worked ? "sent to the lock screen" : "macOS keeps it off the lock screen") + " (\(result.codes))"
        } else {
            report = "this macOS has no way to show it on the lock screen"
        }
    }

    func hint(_ text: String?) {
        guard panel != nil, text != shownHint else { return }
        shownHint = text
        state?.setHint(text)
    }

    func succeed() { finish(.success(after: elapsed), hold: ScanArt.successDuration) }
    func fail() { finish(.failure(after: elapsed), hold: ScanArt.failureDuration) }

    /// The whole animation in short form, for the desktop. `delay` lets the lock screen fade first.
    func playSuccess(after delay: Double = 0) {
        close()
        let waiting = run
        Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard run == waiting else { return }
            begin(onLockScreen: false)
            let mine = run
            try? await Task.sleep(for: .seconds(1.1))
            if run == mine { succeed() }
        }
    }

    func dismiss() {
        guard panel != nil else { return }
        run += 1
        let mine = run
        state?.island.close(at: ScanViewState.now)
        Task {
            try? await Task.sleep(for: .seconds(Island.closingTime))
            if run == mine { close() }
        }
    }

    private var elapsed: Double { state?.elapsed ?? 0 }

    private func finish(_ phase: ScanArt.Phase, hold: Double) {
        guard panel != nil else { return }
        shownHint = nil
        state?.change(to: phase)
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
        state = nil
        shownHint = nil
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

    /// Tries to move a window above the lock screen.
    func raise(_ window: Int) -> (worked: Bool, codes: String) {
        let refused: Int32 = 3
        // On macOS 27.0 a working call returns other odd values, so only this one means no. From
        // 27.2 on, apps have been reported to be kept off the lock screen, whatever is returned.
        let blocked = ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 0))
        let shown = show(connection, [space] as CFArray)
        let added = add(connection, space, [window] as CFArray, 7)
        return (!blocked && shown != refused && added != refused, "codes \(shown), \(added)")
    }
}
