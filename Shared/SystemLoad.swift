import Foundation

struct SystemLoad {
    let cpu: Double?
    let memory: Double?

    static func read(previousCPU: inout CPUTicks?) -> SystemLoad {
        let current = CPUTicks.read()
        let cpu = previousCPU.flatMap { current?.usage(since: $0) }
        previousCPU = current

        return SystemLoad(cpu: cpu, memory: PhysicalMemory.read()?.fraction)
    }

    private func percent(_ fraction: Double?) -> String {
        guard let fraction else { return "–" }
        return "\(Int((fraction * 100).rounded()))%"
    }

    var cpuText: String { percent(cpu) }
    var memoryText: String { percent(memory) }
    var summary: String {
        "CPU \(cpu == nil ? "unavailable" : cpuText), memory \(memory == nil ? "unavailable" : memoryText)"
    }
}

struct PhysicalMemory: Equatable, Sendable {
    let used: Int64
    let total: Int64
    var fraction: Double { Double(used) / Double(total) }

    static func read() -> Self? {
        var stats = vm_statistics64()
        guard readHostStats(&stats, flavor: HOST_VM_INFO64) else { return nil }
        return Self(stats, pageSize: Int(getpagesize()), physicalBytes: ProcessInfo.processInfo.physicalMemory)
    }

    init?(_ stats: vm_statistics64, pageSize: Int, physicalBytes: UInt64) {
        guard pageSize > 0, let capacity = Int64(exactly: physicalBytes), capacity > 0 else { return nil }
        // Exclude the file cache and reclaimable app pages. Count compressed data at its resident size.
        let app = max(0, Int64(stats.internal_page_count) - Int64(stats.purgeable_count))
        let pages = app + Int64(stats.wire_count) + Int64(stats.compressor_page_count)
        total = capacity
        used = min(total, pages * Int64(pageSize))
    }
}

struct CPUTicks: Equatable, Sendable {
    let user, system, idle, nice: UInt32

    static func read() -> CPUTicks? {
        var stats = host_cpu_load_info()
        guard readHostStats(&stats, flavor: HOST_CPU_LOAD_INFO) else { return nil }
        let (user, system, idle, nice) = stats.cpu_ticks
        return CPUTicks(user: user, system: system, idle: idle, nice: nice)
    }

    func usage(since previous: Self) -> Double? {
        // The kernel sums all cores into four wrapping 32-bit counters.
        let busy = UInt64(user &- previous.user) + UInt64(system &- previous.system) + UInt64(nice &- previous.nice)
        let total = busy + UInt64(idle &- previous.idle)
        guard total > 0 else { return nil }
        return Double(busy) / Double(total)
    }
}

private func readHostStats<T>(_ stats: inout T, flavor: host_flavor_t) -> Bool {
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }
    var count = mach_msg_type_number_t(MemoryLayout<T>.size / MemoryLayout<integer_t>.size)
    return withUnsafeMutablePointer(to: &stats) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            host_statistics64(host, flavor, $0, &count) == KERN_SUCCESS
        }
    }
}
