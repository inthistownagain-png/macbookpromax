import ApplicationServices
import CoreGraphics
import Foundation
import LatchCore

/// Types into the lock screen's password field. Needs the Accessibility permission.
enum PasswordTyper {
    /// Since macOS 27.3, Accessibility can be limited to chosen apps, which doesn't include the
    /// lock screen. So from there on only the permission to send key presses counts.
    static var isAllowed: Bool {
        if CGPreflightPostEventAccess() { return true }
        return !hasSplitPermission && AXIsProcessTrusted()
    }

    static var hasSplitPermission: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0))
    }

    /// What the list in System Settings is called on this Mac.
    static var settingsName: String {
        if hasSplitPermission { return "System & App Protection Override" }
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return version.majorVersion >= 27 ? "Device Control and Data Access" : "Accessibility"
    }

    static func askForPermission() {
        CGRequestPostEventAccess()
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    /// Returns false if anything was off. The lock is checked again before every key press, so
    /// the password can't end up in another app if the Mac unlocks halfway through.
    static func send(_ secret: SecretBytes, clearing keyPresses: Int, endingScreenSaver: Bool = false,
                     isLocked: () -> Bool = { SystemLock.isLocked }) -> Bool {
        guard isAllowed, isLocked(), let source = CGEventSource(stateID: .hidSystemState) else { return false }

        func press(_ key: CGKeyCode, _ characters: [UInt16]? = nil) -> Bool {
            guard isLocked(),
                  let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
            else { return false }
            // Held modifier keys must not change what is typed.
            down.flags = []; up.flags = []
            if let characters {
                down.keyboardSetUnicodeString(stringLength: characters.count, unicodeString: characters)
                up.keyboardSetUnicodeString(stringLength: characters.count, unicodeString: characters)
            }
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
            usleep(6_000)
            return true
        }

        if endingScreenSaver {
            // The first key only ends the screen saver. Give the password field time to appear.
            guard press(51) else { return false }
            usleep(800_000)
        }
        for _ in 0..<Typing.deletesNeeded(keyPresses: keyPresses) {
            guard press(51) else { return false } // Delete
        }
        for characters in Typing.keystrokes(for: secret.string) {
            guard press(0, characters) else { return false }
        }
        usleep(30_000)
        return press(36) // Return
    }
}
