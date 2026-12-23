import AppKit
import Darwin

/// A repeating timer that calls back on the main actor.
@MainActor final class Ticker: NSObject {
    private var timer: Timer?
    private let work: @MainActor () -> Void
    init(_ interval: Double, repeats: Bool = true, _ work: @escaping @MainActor () -> Void) {
        self.work = work
        super.init()
        let t = Timer(timeInterval: interval, target: self, selector: #selector(fire), userInfo: nil, repeats: repeats)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    @objc private func fire() { work() }
    func stop() { timer?.invalidate(); timer = nil }
}

@MainActor final class ActionItem: NSMenuItem {
    private let work: @MainActor () -> Void
    init(_ title: String, checked: Bool = false, _ work: @escaping @MainActor () -> Void) {
        self.work = work
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        state = checked ? .on : .off
    }
    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { work() }
}

/// CPU, memory and network counters straight from the kernel.
final class SystemCounters {
    private var lastTicks: [(busy: UInt64, total: UInt64)] = []
    private var lastBytes: (down: UInt64, up: UInt64, at: Date)?

    /// Load of each core since the previous call, 0...1.
    func cores() -> [Double] {
        var count: natural_t = 0, size: mach_msg_type_number_t = 0
        var info: processor_info_array_t?
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &size) == KERN_SUCCESS, let info else { return [] }
        defer { vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), vm_size_t(Int(size) * MemoryLayout<integer_t>.stride)) }
        let now = (0..<Int(count)).map { c -> (busy: UInt64, total: UInt64) in
            let v = (0..<Int(CPU_STATE_MAX)).map { UInt64(UInt32(bitPattern: info[c * Int(CPU_STATE_MAX) + $0])) }
            let total = v.reduce(0, +)
            return (total - v[Int(CPU_STATE_IDLE)], total)
        }
        defer { lastTicks = now }
        guard lastTicks.count == now.count else { return now.map { _ in 0 } }
        return zip(lastTicks, now).map { a, b in
            b.total > a.total && b.busy >= a.busy ? min(1, Double(b.busy - a.busy) / Double(b.total - a.total)) : 0
        }
    }

    /// Share of memory in use, 0...1.
    func memory() -> Double {
        var stats = vm_statistics64_data_t()
        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let ok = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &size) }
        }
        guard ok == KERN_SUCCESS else { return 0 }
        let used = Double(stats.active_count) + Double(stats.wire_count) + Double(stats.compressor_page_count)
        return min(1, used * Double(getpagesize()) / Double(ProcessInfo.processInfo.physicalMemory))
    }

    /// Bytes per second across Wi-Fi and Ethernet since the previous call.
    func network() -> (down: Double, up: Double) {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return (0, 0) }
        defer { freeifaddrs(list) }
        var down: UInt64 = 0, up: UInt64 = 0
        var next = list
        while let a = next?.pointee {
            next = a.ifa_next
            guard let address = a.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  String(cString: a.ifa_name).hasPrefix("en"), let d = a.ifa_data else { continue }
            let data = d.assumingMemoryBound(to: if_data.self).pointee
            down += UInt64(data.ifi_ibytes); up += UInt64(data.ifi_obytes)
        }
        let now = Date()
        defer { lastBytes = (down, up, now) }
        guard let l = lastBytes, now > l.at, down >= l.down, up >= l.up else { return (0, 0) } // counters wrap at 4 GB
        let t = now.timeIntervalSince(l.at)
        return (Double(down - l.down) / t, Double(up - l.up) / t)
    }
}
