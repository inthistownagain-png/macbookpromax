import AppKit
import AudioToolbox
import CoreAudio
import CoreMediaIO
import Network
import IslandCore

/// Watches the settings behind the signs. Only signs that are switched on are read.
@MainActor
final class SignMonitor {
    private var volume = ChangeDetector<Int>()
    private var muted = ChangeDetector<Bool>()
    private var caps = ChangeDetector<Bool>()
    private var mic = ChangeDetector<Bool>()
    private var camera = ChangeDetector<Bool>()
    private var online = ChangeDetector<Bool>()
    private var recording = ChangeDetector<Bool>()
    private var focus = ChangeDetector<Bool>()
    private var lastBrightness: Double?
    private let network = NWPathMonitor()

    func start(enabled: @escaping @MainActor () -> Set<SignKind>, isMirrorOn: @escaping @MainActor () -> Bool,
               show: @escaping @MainActor (Sign) -> Void) {
        every(0.25) { [weak self] in self?.checkFast(enabled(), show) }
        every(1) { [weak self] in self?.checkSlow(enabled(), isMirrorOn(), show) }
        network.pathUpdateHandler = { [weak self] path in
            let isOnline = path.status == .satisfied
            MainActor.assumeIsolated {
                guard let self, self.online.changed(isOnline), enabled().contains(.connection) else { return }
                show(.toggle(.connection, on: isOnline))
            }
        }
        network.start(queue: .main)
    }

    private func checkFast(_ on: Set<SignKind>, _ show: (Sign) -> Void) {
        if on.contains(.volume), let device = Audio.defaultDevice(output: true), let level = Audio.volume(device) {
            let isMuted = Audio.isMuted(device)
            // Both are read every time, so that neither goes stale.
            let a = volume.changed(Int((level * 100).rounded())), b = muted.changed(isMuted)
            if a || b { show(.volume(level, muted: isMuted)) }
        }
        if on.contains(.capsLock) {
            let isOn = NSEvent.modifierFlags.contains(.capsLock)
            if caps.changed(isOn) { show(.toggle(.capsLock, on: isOn)) }
        }
        if on.contains(.brightness), let level = Brightness.read() {
            // Automatic brightness drifts in tiny steps; a key press moves it by about 6%.
            if let last = lastBrightness, abs(level - last) >= 0.03 { show(.brightness(level)) }
            lastBrightness = level
        }
    }

    private func checkSlow(_ on: Set<SignKind>, _ mirror: Bool, _ show: (Sign) -> Void) {
        if on.contains(.microphone), let device = Audio.defaultDevice(output: false) {
            let used = Audio.isRunning(device)
            if mic.changed(used) { show(.toggle(.microphone, on: used)) }
        }
        if on.contains(.camera), !mirror {
            let used = Camera.isInUse()
            if camera.changed(used) { show(.toggle(.camera, on: used)) }
        }
        if on.contains(.screenRecording), let watched = ScreenWatcher.isPresent() {
            if recording.changed(watched) { show(.toggle(.screenRecording, on: watched)) }
        }
        if on.contains(.focus) {
            // Readable only with Full Disk Access. Without it the sign stays quiet.
            let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/DoNotDisturb/DB/Assertions.json")
            if let data = try? Data(contentsOf: file), let isOn = FocusFile.isOn(data), focus.changed(isOn) {
                show(.toggle(.focus, on: isOn))
            }
        }
    }
}

private enum Audio {
    static func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ initial: T) -> T? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }
    static func defaultDevice(output: Bool) -> AudioObjectID? {
        let selector = output ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice
        return read(AudioObjectID(kAudioObjectSystemObject), selector, kAudioObjectPropertyScopeGlobal, AudioObjectID(0))
            .flatMap { $0 == 0 ? nil : $0 }
    }
    static func volume(_ device: AudioObjectID) -> Double? {
        read(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput, Float32(0)).map(Double.init)
    }
    static func isMuted(_ device: AudioObjectID) -> Bool {
        read(device, kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput, UInt32(0)) == 1
    }
    static func isRunning(_ device: AudioObjectID) -> Bool {
        (read(device, kAudioDevicePropertyDeviceIsRunningSomewhere, kAudioObjectPropertyScopeGlobal, UInt32(0)) ?? 0) != 0
    }
}

private enum Camera {
    static func isInUse() -> Bool {
        var list = address(kCMIOHardwarePropertyDevices)
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0, used: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &list, 0, nil, &size) == 0, size > 0 else { return false }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        guard CMIOObjectGetPropertyData(system, &list, 0, nil, size, &used, &devices) == 0 else { return false }
        return devices.contains { device in
            var running = address(kCMIODevicePropertyDeviceIsRunningSomewhere)
            var value: UInt32 = 0, valueSize: UInt32 = 0
            return CMIOObjectGetPropertyData(device, &running, 0, nil, UInt32(MemoryLayout<UInt32>.size), &valueSize, &value) == 0 && value != 0
        }
    }
    private static func address(_ selector: Int) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(selector),
                                  mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }
}

// The next two have no public API. They are looked up at run time, and give nil if Apple removes them.

private enum Brightness {
    private typealias Function = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private static let function: Function? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let symbol = dlsym(library, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(symbol, to: Function.self)
    }()
    static func read() -> Double? {
        var value: Float = 0
        guard let function, function(CGMainDisplayID(), &value) == 0 else { return nil }
        return Double(value)
    }
}

private enum ScreenWatcher {
    private typealias Function = @convention(c) () -> Bool
    private static let function: Function? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSIsScreenWatcherPresent") else { return nil }
        return unsafeBitCast(symbol, to: Function.self)
    }()
    static func isPresent() -> Bool? { function?() }
}
