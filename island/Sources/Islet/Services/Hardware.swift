import AppKit
import Combine
import AVFoundation
import CoreAudio
import IOKit.ps
import IslandCore

@MainActor
final class BatteryService: ObservableObject {
    struct Reading: Equatable { var level: Double; var isPluggedIn: Bool; var isCharging: Bool; var minutesLeft: Int? }
    @Published private(set) var reading: Reading?
    private(set) var news: LiveActivity?
    private var plugged = ChangeDetector<Bool>()

    func refresh() {
        let next = Self.read()
        if next != reading { reading = next }
        guard let next, plugged.changed(next.isPluggedIn) else { return }
        news = LiveActivity(kind: .charging, symbol: next.isPluggedIn ? "bolt.fill" : "battery.75percent",
                            text: Format.percent(next.level), progress: next.level, expires: Date() + 5)
    }

    /// Nil on a Mac without a battery.
    private static func read() -> Reading? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = d[kIOPSCurrentCapacityKey] as? Int, let full = d[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let minutes = d[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int ?? -1
            return Reading(level: Double(now) / Double(full), isPluggedIn: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                           isCharging: charging, minutesLeft: minutes > 0 ? minutes : nil)
        }
        return nil
    }
}

@MainActor
final class DevicesService: ObservableObject {
    @Published private(set) var devices: [BluetoothDevice] = []
    private(set) var news: LiveActivity?
    private var hasLoaded = false
    private var isRefreshing = false

    func start() {
        // Headphones appear as a sound device the moment they connect. This needs no Bluetooth permission.
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        Task {
            let result = await runTool("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"])
            let found = BluetoothReport.connected(result.output)
            let known = Set(devices.map(\.name))
            if hasLoaded, let new = found.first(where: { $0.isHeadphones && !known.contains($0.name) }) {
                news = LiveActivity(kind: .headphones, symbol: new.symbol,
                                    text: new.lowest.map { "\($0)%" } ?? "Connected", expires: Date() + 5)
            }
            hasLoaded = true
            isRefreshing = false
            devices = found
        }
    }
}

@MainActor
final class MirrorService: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var problem: String?
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "mirror")

    func start() {
        problem = nil
        Task {
            guard await AVCaptureDevice.requestAccess(for: .video) else { problem = "Camera access is off."; return }
            if session.inputs.isEmpty {
                guard let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera),
                      session.canAddInput(input) else { problem = "No camera found."; return }
                session.addInput(input)
            }
            isRunning = true
            let session = session
            queue.async { session.startRunning() } // blocks, so it stays off the main thread
        }
    }
    func stop() {
        guard isRunning else { return }
        isRunning = false
        let session = session
        queue.async { session.stopRunning() }
    }
}

@MainActor
final class StatsService: ObservableObject {
    struct Reading: Equatable {
        var cpu = 0.0
        var memoryUsed = 0.0, memoryTotal = 1.0
        var diskFree = 0.0, diskTotal = 1.0
        var down = 0.0, up = 0.0
    }
    @Published private(set) var reading = Reading()
    @Published private(set) var cpuHistory: [Double] = []
    private var ticks: CPUTicks?
    private var down = ByteRate(), up = ByteRate()

    /// Called every two seconds, only while the page is showing.
    func refresh() {
        var r = Reading()
        if let now = Self.cpuTicks() {
            if let ticks { r.cpu = now.load(since: ticks) }
            ticks = now
        }
        r.memoryTotal = Double(ProcessInfo.processInfo.physicalMemory)
        r.memoryUsed = Self.memoryUsed()
        if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
            r.diskTotal = Double(max(1, v.volumeTotalCapacity ?? 1))
            r.diskFree = Double(v.volumeAvailableCapacityForImportantUsage ?? 0)
        }
        let net = Self.networkBytes(), date = Date()
        r.down = down.update(net.received, at: date)
        r.up = up.update(net.sent, at: date)
        reading = r
        cpuHistory = Array((cpuHistory + [r.cpu]).suffix(60))
    }

    private static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks // user, system, idle, nice
        return CPUTicks(busy: UInt64(t.0) + UInt64(t.1) + UInt64(t.3), idle: UInt64(t.2))
    }

    private static func memoryUsed() -> Double {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        // App memory + wired + compressed, as Activity Monitor adds it up.
        let app = Double(info.internal_page_count) - Double(info.purgeable_count)
        return (app + Double(info.wire_count) + Double(info.compressor_page_count)) * Double(getpagesize())
    }

    private static func networkBytes() -> (received: UInt64, sent: UInt64) {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return (0, 0) }
        defer { freeifaddrs(list) }
        var total: (received: UInt64, sent: UInt64) = (0, 0)
        var next = list
        while let entry = next?.pointee {
            next = entry.ifa_next
            guard let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  String(cString: entry.ifa_name).hasPrefix("en"), let data = entry.ifa_data else { continue }
            let counters = data.assumingMemoryBound(to: if_data.self).pointee
            total.received += UInt64(counters.ifi_ibytes)
            total.sent += UInt64(counters.ifi_obytes)
        }
        return total
    }
}
