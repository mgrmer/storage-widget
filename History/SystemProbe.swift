import Darwin
import Foundation

/// Cumulative CPU time across all cores since boot. Compare two readings to get the load between them.
struct CPUTicks: Equatable, Sendable {
    var busy: UInt32
    var idle: UInt32

    /// The share of CPU time spent working since `earlier`, or nil if no time has passed.
    func busyFraction(since earlier: CPUTicks) -> Double? {
        // The kernel's 32-bit counters wrap, so subtract with wrapping.
        let busy = Double(busy &- earlier.busy)
        let total = busy + Double(idle &- earlier.idle)
        return total > 0 ? min(1, max(0, busy / total)) : nil
    }
}

enum SystemProbe {
    static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = info.cpu_ticks // user, system, idle, nice
        return CPUTicks(busy: ticks.0 &+ ticks.1 &+ ticks.3, idle: ticks.2)
    }

    /// Memory in use as Activity Monitor counts it: app memory, wired memory and compressed memory.
    static func memory() -> MemoryReading? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        var pageSize: vm_size_t = 0
        guard result == KERN_SUCCESS, host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS else {
            return nil
        }

        let appPages = Int64(stats.internal_page_count) - Int64(stats.purgeable_count)
        let pages = max(0, appPages) + Int64(stats.wire_count) + Int64(stats.compressor_page_count)
        let total = Int64(ProcessInfo.processInfo.physicalMemory)
        return MemoryReading(used: min(total, pages * Int64(pageSize)), total: total,
                             swap: swapUsed(), pressure: pressure())
    }

    private static func swapUsed() -> Int64? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
        return Int64(usage.xsu_used)
    }

    private static func pressure() -> MemoryPressure? {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return nil }
        switch level {
        case 1: return .normal
        case 2: return .warning
        case 4: return .critical
        default: return nil
        }
    }
}
