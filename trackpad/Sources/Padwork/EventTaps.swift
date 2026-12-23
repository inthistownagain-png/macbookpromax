import AppKit
import CoreGraphics
import PadCore

/// Marks events this app creates, so it doesn't react to its own key presses.
let ownEventMark: Int64 = 0x5041_4457

private func mask(_ types: [CGEventType]) -> CGEventMask {
    types.reduce(0) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
}

/// Watches the hold key. It only listens, so it can never block typing.
@MainActor
final class KeyWatcher {
    enum Input { case holdDown, holdUp, other }

    var holdKey = HoldKey.rightCommand
    var onInput: ((Input) -> Void)?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    var isRunning: Bool { tap != nil }

    func start() -> Bool {
        guard tap == nil else { return true }
        let callback: CGEventTapCallBack = { _, type, event, info in
            if let info {
                MainActor.assumeIsolated {
                    Unmanaged<KeyWatcher>.fromOpaque(info).takeUnretainedValue().handle(type, event)
                }
            }
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: mask([.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown]),
            callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.tap = tap
        self.source = source
        return true
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        self.tap = nil
        source = nil
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap, AXIsProcessTrusted() { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        guard event.getIntegerValueField(.eventSourceUserData) != ownEventMark else { return }
        guard type == .flagsChanged,
              event.getIntegerValueField(.keyboardEventKeycode) == Int64(holdKey.keyCode) else {
            onInput?(.other)
            return
        }
        onInput?(event.flags.rawValue & holdKey.deviceFlag != 0 ? .holdDown : .holdUp)
    }
}

/// Keeps the pointer still and swallows clicks and scrolling while the pad is open.
///
/// The blocking tap exists only during a session. If permission were withdrawn while
/// a blocking tap was running, macOS could stop responding to the mouse.
@MainActor
final class PointerLock {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var anchor = CGPoint.zero

    // Trackpad gestures, which CGEventType has no names for.
    private static let gestureEvents: CGEventMask = (1 << 29) | (1 << 30)

    func engage() -> Bool {
        guard tap == nil else { return true }
        anchor = CGEvent(source: nil)?.location ?? .zero
        let callback: CGEventTapCallBack = { _, type, event, info in
            guard let info else { return Unmanaged.passUnretained(event) }
            let swallow = MainActor.assumeIsolated {
                Unmanaged<PointerLock>.fromOpaque(info).takeUnretainedValue().handle(type, event)
            }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }
        let mouse = mask([.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
                          .rightMouseDown, .rightMouseUp, .rightMouseDragged,
                          .otherMouseDown, .otherMouseUp, .otherMouseDragged, .scrollWheel])
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mouse | Self.gestureEvents,
            callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.tap = tap
        self.source = source
        CGAssociateMouseAndMouseCursorPosition(0)
        return true
    }

    func release() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        self.tap = nil
        source = nil
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    /// Returns true to swallow the event.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap, AXIsProcessTrusted() { CGEvent.tapEnable(tap: tap, enable: true) } else { release() }
            return false
        }
        // Detaching the mouse isn't always honored for a background app, so also move it back.
        if type == .mouseMoved, event.location != anchor { CGWarpMouseCursorPosition(anchor) }
        return true
    }
}
