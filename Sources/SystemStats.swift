import AppKit
import Darwin

struct Stats {
    var cpu = 0.0                 // 0...1
    var memUsed: UInt64 = 0
    var memTotal: UInt64 = 1
    var swapUsed: UInt64 = 0
    var pressure = 1              // 1 normal, 2 warning, 4 critical (the kernel's own verdict)
    var diskFree: Int64 = 0
    var diskTotal: Int64 = 1
    var thermal = 0               // macOS's own heat verdict: 0 normal, 1 warm, 2 hot, 3 critical
    var mem: Double { Double(memUsed) / Double(memTotal) }
    var disk: Double { 1 - Double(diskFree) / Double(max(diskTotal, 1)) }
}

struct AppUsage { let name: String; let bytes: UInt64 }
/// The app working the processor hardest just now, as a share of one core (Activity Monitor's way of counting).
struct Hog { let name: String; let cpu: Double }
/// What System Settings shows under Battery Health; nil on a Mac without a battery.
struct BatteryHealth: Equatable { let health: Int; let cycles: Int }

/// Reads the machine's state off the main thread and reports back on it. Read-only.
final class SystemMonitor {
    var onStats: ((Stats) -> Void)?
    var onApps: (([AppUsage]) -> Void)?
    var onHog: ((Hog?) -> Void)?
    var onBattery: ((BatteryHealth?) -> Void)?
    private let queue = DispatchQueue(label: "blockpet.stats", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var lastTicks: (busy: UInt64, total: UInt64)?
    private var stats = Stats()
    private var round = 0

    func start() {
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        round = 0
        t.schedule(deadline: .now(), repeating: 2, leeway: .milliseconds(300))
        t.setEventHandler { [weak self] in self?.sample() }
        t.resume()
        timer = t
    }
    func stop() { timer?.cancel(); timer = nil }

    private func sample() {
        readCPU(); readMemory()
        stats.thermal = ProcessInfo.processInfo.thermalState.rawValue
        if round % 15 == 0 { readDisk() }
        // Every half hour, however often the panel is covered and uncovered.
        let up = ProcessInfo.processInfo.systemUptime
        if batteryAt == 0 || up - batteryAt > 1800 { batteryAt = up; let b = Self.battery(); DispatchQueue.main.async { self.onBattery?(b) } }
        let s = stats
        DispatchQueue.main.async { self.onStats?(s) }
        if round % 5 == 0 {
            let apps = topApps(), hog = self.hog
            DispatchQueue.main.async { self.onApps?(apps); self.onHog?(hog) }
        }
        round += 1
    }

    private func readCPU() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard ok == KERN_SUCCESS else { return }
        let (u, s, i, n) = info.cpu_ticks
        let busy = UInt64(u) + UInt64(s) + UInt64(n), total = busy + UInt64(i)
        if let l = lastTicks, total > l.total, busy >= l.busy {
            stats.cpu = Double(busy - l.busy) / Double(total - l.total)
        }
        lastTicks = (busy, total)
    }

    private func readMemory() {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let ok = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        stats.memTotal = ProcessInfo.processInfo.physicalMemory
        if ok == KERN_SUCCESS {
            // Same definition as Activity Monitor's "Memory Used": app + wired + compressed.
            let app = UInt64(vm.internal_page_count) - min(UInt64(vm.purgeable_count), UInt64(vm.internal_page_count))
            stats.memUsed = (app + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)) * UInt64(getpagesize())
        }
        var swap = xsw_usage(); var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 { stats.swapUsed = swap.xsu_used }
        var level: Int32 = 1; size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 { stats.pressure = Int(level) }
    }

    private func readDisk() {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        if let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
            stats.diskTotal = Int64(v.volumeTotalCapacity ?? 1)
            stats.diskFree = v.volumeAvailableCapacityForImportantUsage ?? 0
        }
    }

    /// Memory footprint summed per app, so a browser's helper processes count toward the browser.
    private var lastTime: [String: UInt64] = [:], lastAt: UInt64 = 0, hog: Hog?, batteryAt = 0.0
    private static let tick: Double = { var t = mach_timebase_info(); mach_timebase_info(&t); return Double(t.numer) / Double(t.denom) }()

    /// Battery health and charge cycles, read the way System Settings reports them.
    static func battery() -> BatteryHealth? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler"); p.arguments = ["SPPowerDataType", "-json"]
        p.standardOutput = out; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let items = j["SPPowerDataType"] as? [[String: Any]] else { return nil }
        for i in items {
            guard let h = i["sppower_battery_health_info"] as? [String: Any], let m = h["sppower_battery_health_maximum_capacity"] as? String,
                  let pct = Int(m.filter(\.isNumber)) else { continue }
            return BatteryHealth(health: pct, cycles: h["sppower_battery_cycle_count"] as? Int ?? 0)
        }
        return nil
    }

    func topApps(limit: Int = 5) -> [AppUsage] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride)))
        var sums: [String: UInt64] = [:], time: [String: UInt64] = [:]
        var buf = [CChar](repeating: 0, count: 4096)
        for pid in pids.prefix(max(n, 0)) where pid > 0 {
            var ri = rusage_info_v4()
            let r = withUnsafeMutablePointer(to: &ri) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard r == 0, proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { continue }
            let path = String(cString: buf)
            let key = path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" } ?? path
            sums[key, default: 0] += ri.ri_phys_footprint
            time[key, default: 0] += ri.ri_user_time + ri.ri_system_time
        }
        // Processor time used since the last look, app by app; a process that started or ended in between is left out of the sum.
        let now = mach_absolute_time()
        if lastAt > 0 {
            let wall = Double(now - lastAt) * Self.tick
            let best = time.compactMap { k, t -> (String, Double)? in guard let o = lastTime[k], t >= o else { return nil }; return (k, Double(t - o) * Self.tick / wall) }.max { $0.1 < $1.1 }
            hog = best.map { var name = FileManager.default.displayName(atPath: $0.0); if name.hasSuffix(".app") { name.removeLast(4) }; return Hog(name: name, cpu: $0.1) }
        }
        lastTime = time; lastAt = now
        return sums.sorted { $0.value > $1.value }.prefix(limit).map {
            var name = FileManager.default.displayName(atPath: $0.key)
            if name.hasSuffix(".app") { name.removeLast(4) }
            return AppUsage(name: name, bytes: $0.value)
        }
    }
}

func gb(_ b: UInt64) -> String {
    let g = Double(b) / 1_073_741_824
    return g >= 1 ? String(format: "%.1f GB", g) : String(format: "%.0f MB", g * 1024)
}
