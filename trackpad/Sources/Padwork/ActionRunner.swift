import AppKit
import PadCore

@MainActor
final class ActionRunner {
    private var keyboard = KeyboardMap.current()
    // A private source keeps the physically held key out of the shortcuts we send.
    private let source = CGEventSource(stateID: .privateState)
    private let seeker = TrackSeeker()

    func refreshKeyboard() { keyboard = .current() }

    /// Returns a message when the action can't be done.
    func run(_ action: PadAction) -> String? {
        switch action {
        case .none:
            return nil
        case .keys(let stroke):
            press(stroke)
            return nil
        case .text(let text):
            type(text)
            return nil
        case .openURL(let text):
            guard let url = URL(string: text), url.scheme != nil, NSWorkspace.shared.open(url) else {
                return "Can’t open that link"
            }
            return nil
        case .openApp(let bundleID):
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                return "App not found"
            }
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            return nil
        case .shortcut(let name):
            return launch("/usr/bin/shortcuts", ["run", name])
        case .system(let action):
            return run(action)
        }
    }

    func seek(by seconds: Int, completion: @escaping @MainActor (String?) -> Void) {
        seeker.seek(by: seconds, completion: completion)
    }

    private func run(_ action: SystemAction) -> String? {
        let missionControl = "/System/Applications/Mission Control.app/Contents/MacOS/Mission Control"
        switch action {
        case .playPause: mediaKey(16)
        case .nextTrack: mediaKey(17)
        case .previousTrack: mediaKey(18)
        case .mute: mediaKey(7)
        case .missionControl: return launch(missionControl, [])
        case .showDesktop: return launch(missionControl, ["1"])
        case .lockScreen: press(KeyStroke(key: "q", modifiers: [.control, .command]))
        case .screenshotArea: return launch("/usr/sbin/screencapture", ["-i", "-c"])
        }
        return nil
    }

    private func launch(_ path: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        do { try process.run() } catch { return "Couldn’t run that" }
        return nil
    }

    func press(_ stroke: KeyStroke) {
        guard let key = keyboard.key(for: stroke.key) else { return }
        var flags: CGEventFlags = []
        if stroke.modifiers.contains(.control) { flags.insert(.maskControl) }
        if stroke.modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if stroke.modifiers.contains(.shift) || key.needsShift { flags.insert(.maskShift) }
        if stroke.modifiers.contains(.command) { flags.insert(.maskCommand) }
        // Real arrow keys carry these two, and some system shortcuts check for them.
        if (123...126).contains(key.code) { flags.formUnion([.maskSecondaryFn, .maskNumericPad]) }
        for down in [true, false] {
            post(CGEvent(keyboardEventSource: source, virtualKey: key.code, keyDown: down), flags: flags)
        }
    }

    private func type(_ text: String) {
        // Whole characters only, so an emoji is never split between two events.
        var chunk: [UniChar] = []
        func send() {
            guard !chunk.isEmpty else { return }
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
                event?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                post(event, flags: [])
            }
            chunk = []
        }
        for character in text {
            let units = Array(String(character).utf16)
            if chunk.count + units.count > 20 { send() }
            chunk += units
        }
        send()
    }

    private func post(_ event: CGEvent?, flags: CGEventFlags) {
        guard let event else { return }
        event.flags = flags
        event.setIntegerValueField(.eventSourceUserData, value: ownEventMark)
        event.post(tap: .cghidEventTap)
    }

    /// Media keys travel as system-defined events of subtype 8.
    private func mediaKey(_ code: Int) {
        for down in [true, false] {
            let state = down ? 0xA : 0xB
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                           modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                                           timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                                           data1: (code << 16) | (state << 8), data2: -1)?.cgEvent
            event?.setIntegerValueField(.eventSourceUserData, value: ownEventMark)
            event?.post(tap: .cghidEventTap)
        }
    }
}

/// Moves the playback position in Music or Spotify. macOS asks for permission the first time.
@MainActor
private final class TrackSeeker {
    private static let players = ["com.apple.Music", "com.spotify.client"]
    private var pending = 0
    private var isBusy = false

    func seek(by seconds: Int, completion: @escaping @MainActor (String?) -> Void) {
        pending += seconds
        guard !isBusy else { return }
        let running = Self.players.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
        guard !running.isEmpty else {
            pending = 0
            completion("Open Music or Spotify first")
            return
        }
        isBusy = true
        let amount = pending
        pending = 0
        DispatchQueue.global(qos: .userInitiated).async {
            let moved = running.contains { Self.move($0, by: amount) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.isBusy = false
                    completion(moved ? nil : "Nothing is playing, or permission is off")
                    if moved, self.pending != 0 { self.seek(by: 0, completion: completion) } else { self.pending = 0 }
                }
            }
        }
    }

    private nonisolated static func move(_ player: String, by seconds: Int) -> Bool {
        let script = """
        tell application id "\(player)"
            if player state is not playing then error "not playing"
            set target to player position + (\(seconds))
            if target < 0 then set target to 0
            set player position to target
        end tell
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
