import SwiftUI
import IOKit

struct StatsReading: Equatable { var cpu = 0.0, memory = 0.0, memoryUsed = 0.0, memoryTotal = 0.0, disk = 0.0, diskFree = 0.0, down = 0.0, up = 0.0, health: Int?, cycles: Int?, uptime = 0.0, history: [Double] = [] }

/// Samples only while something on screen shows it.
@MainActor final class Stats: ObservableObject {
    @Published private(set) var now = StatsReading()
    private var viewers = 0, timer: Timer?, cpu: (busy: Double, all: Double)?, net: (down: UInt64, up: UInt64, at: Date)?, slow = Date.distantPast
    func watch(_ on: Bool) {
        viewers = max(0, viewers + (on ? 1 : -1))
        if viewers > 0, timer == nil { sample(); let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.sample() } }; t.tolerance = 0.5; RunLoop.main.add(t, forMode: .common); timer = t }
        else if viewers == 0 { timer?.invalidate(); timer = nil; cpu = nil; net = nil }
    }
    func sample() {
        var r = now
        let c = Self.cpuTicks(); if let o = cpu, c.all > o.all { r.cpu = min(1, max(0, (c.busy - o.busy) / (c.all - o.all))); r.history = Array((r.history + [r.cpu]).suffix(40)) }; cpu = c
        (r.memoryUsed, r.memoryTotal) = Self.memory(); r.memory = r.memoryTotal > 0 ? r.memoryUsed / r.memoryTotal : 0
        let n = Self.network(); if let o = net { let s = Date.now.timeIntervalSince(o.at); if s > 0.2 { r.down = n.0 >= o.down ? Double(n.0 - o.down) / s : 0; r.up = n.1 >= o.up ? Double(n.1 - o.up) / s : 0 } }; net = (n.0, n.1, .now)
        if slow.timeIntervalSinceNow < -30 {
            slow = .now; r.uptime = Self.uptime(); (r.health, r.cycles) = Self.battery()
            if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]), let t = v.volumeTotalCapacity, let f = v.volumeAvailableCapacityForImportantUsage, t > 0 { r.diskFree = Double(f); r.disk = 1 - Double(f) / Double(t) }
        }
        now = r
    }
    nonisolated static func cpuTicks() -> (busy: Double, all: Double) {
        var i = host_cpu_load_info(), n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / 4)
        let ok = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &n) } }
        guard ok == KERN_SUCCESS else { return (0, 0) }; let t = i.cpu_ticks, b = Double(t.0) + Double(t.1) + Double(t.3); return (b, b + Double(t.2))
    }
    nonisolated static func memory() -> (Double, Double) {
        var v = vm_statistics64(), n = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / 4)
        let ok = withUnsafeMutablePointer(to: &v) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &n) } }
        let page = Double(getpagesize()), total = Double(ProcessInfo.processInfo.physicalMemory); guard ok == KERN_SUCCESS else { return (0, total) }
        // As Activity Monitor counts: app memory, wired and compressed.
        return ((Double(v.internal_page_count) - Double(v.purgeable_count) + Double(v.wire_count) + Double(v.compressor_page_count)) * page, total)
    }
    nonisolated static func network() -> (UInt64, UInt64) {
        var p: UnsafeMutablePointer<ifaddrs>?, d: UInt64 = 0, u: UInt64 = 0; guard getifaddrs(&p) == 0 else { return (0, 0) }; defer { freeifaddrs(p) }
        var i = p; while let x = i { defer { i = x.pointee.ifa_next }
            guard x.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), String(cString: x.pointee.ifa_name).hasPrefix("en"), let s = x.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) else { continue }
            d += UInt64(s.pointee.ifi_ibytes); u += UInt64(s.pointee.ifi_obytes) }
        return (d, u)
    }
    nonisolated static func uptime() -> Double { var t = timeval(), n = MemoryLayout<timeval>.size; return sysctlbyname("kern.boottime", &t, &n, nil, 0) == 0 ? Date.now.timeIntervalSince1970 - Double(t.tv_sec) : 0 }
    nonisolated static func battery() -> (Int?, Int?) {
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery")); guard s != 0 else { return (nil, nil) }; defer { IOObjectRelease(s) }
        func n(_ k: String) -> Int? { IORegistryEntryCreateCFProperty(s, k as CFString, nil, 0)?.takeRetainedValue() as? Int }
        guard let d = n("DesignCapacity"), d > 0, let m = n("AppleRawMaxCapacity") ?? n("NominalChargeCapacity") else { return (nil, n("CycleCount")) }; return (min(100, Int((Double(m) / Double(d) * 100).rounded())), n("CycleCount"))
    }
    nonisolated static func speed(_ b: Double) -> String { b < 1000 ? "0 KB/s" : ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .file) + "/s" }
}
