import Foundation

/// How hard macOS is working to keep memory available, as the kernel reports it.
enum MemoryPressure: Int, Comparable, Sendable {
    case normal = 0, warning = 1, critical = 2

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// One five-minute summary of hardware use. Any metric can be missing if its reading failed.
struct HistoryRecord: Equatable, Sendable {
    var time: Date
    var diskFree: Int64?
    var diskTotal: Int64?
    /// Average share of all CPU cores in use, 0...1.
    var cpuAverage: Double?
    /// Busiest CPU sample in the window, 0...1.
    var cpuPeak: Double?
    var memoryUsed: Int64?
    var memoryPeak: Int64?
    var memoryTotal: Int64?
    var swapUsed: Int64?
    var pressure: MemoryPressure?

    static let csvHeader = "time,disk_free_bytes,disk_total_bytes,cpu_average,cpu_peak,"
        + "memory_used_bytes,memory_peak_bytes,memory_total_bytes,swap_used_bytes,memory_pressure"

    var csvLine: String {
        func text<T>(_ value: T?) -> String { value.map { "\($0)" } ?? "" }
        func fraction(_ value: Double?) -> String {
            value.map { String(format: "%.4f", $0) } ?? ""
        }
        return [
            time.formatted(.iso8601),
            text(diskFree), text(diskTotal),
            fraction(cpuAverage), fraction(cpuPeak),
            text(memoryUsed), text(memoryPeak), text(memoryTotal), text(swapUsed),
            text(pressure?.rawValue),
        ].joined(separator: ",")
    }

    init(time: Date, diskFree: Int64? = nil, diskTotal: Int64? = nil,
         cpuAverage: Double? = nil, cpuPeak: Double? = nil,
         memoryUsed: Int64? = nil, memoryPeak: Int64? = nil, memoryTotal: Int64? = nil,
         swapUsed: Int64? = nil, pressure: MemoryPressure? = nil) {
        self.time = time
        self.diskFree = diskFree
        self.diskTotal = diskTotal
        self.cpuAverage = cpuAverage
        self.cpuPeak = cpuPeak
        self.memoryUsed = memoryUsed
        self.memoryPeak = memoryPeak
        self.memoryTotal = memoryTotal
        self.swapUsed = swapUsed
        self.pressure = pressure
    }

    init?(csvLine line: Substring) {
        let fields = line.split(separator: ",", omittingEmptySubsequences: false)
        guard fields.count >= 10, let time = try? Date(String(fields[0]), strategy: .iso8601) else { return nil }
        func int(_ i: Int) -> Int64? { Int64(fields[i]) }
        func double(_ i: Int) -> Double? { Double(fields[i]) }
        self.init(time: time, diskFree: int(1), diskTotal: int(2),
                  cpuAverage: double(3), cpuPeak: double(4),
                  memoryUsed: int(5), memoryPeak: int(6), memoryTotal: int(7), swapUsed: int(8),
                  pressure: Int(fields[9]).flatMap(MemoryPressure.init(rawValue:)))
    }
}

/// A local or remote reading with its own sampling time.
struct HardwareSnapshot: Sendable {
    var time: Date
    var disk: DiskSpace?
    var cpu: Double?
    var memory: MemoryReading?
}

struct MemoryReading: Equatable, Sendable {
    var used: Int64
    var total: Int64
    var swap: Int64?
    var pressure: MemoryPressure?
}

/// Folds snapshots into five-minute records at each machine’s own sampling rate.
struct HistoryAccumulator: Sendable {
    static let interval: TimeInterval = 5 * 60
    /// A longer silence means the Mac slept or the app was closed; the window closes early.
    static let maximumGap: TimeInterval = 15 * 60

    private var start: Date?
    private var last: HardwareSnapshot?
    private var cpu: [Double] = []
    private var memory: [Int64] = []
    private var memoryTotal: Int64?
    private var swap: Int64?
    private var pressure: MemoryPressure?
    private var disk: DiskSpace?

    var isEmpty: Bool { last == nil }

    /// Adds a snapshot and returns any records that are now complete, oldest first.
    mutating func add(_ snapshot: HardwareSnapshot) -> [HistoryRecord] {
        var finished: [HistoryRecord] = []
        if let last, !(0...Self.maximumGap).contains(snapshot.time.timeIntervalSince(last.time)),
           let record = flush() {
            finished.append(record)
        }

        if start == nil { start = snapshot.time }
        last = snapshot
        if let value = snapshot.cpu { cpu.append(value) }
        if let reading = snapshot.memory {
            memory.append(reading.used)
            memoryTotal = reading.total
            if let value = reading.swap { swap = max(swap ?? 0, value) }
            if let value = reading.pressure { pressure = max(pressure ?? .normal, value) }
        }
        if let reading = snapshot.disk { disk = reading }

        // Allow for the refresh timer's tolerance so records land every five minutes.
        if let start, snapshot.time.timeIntervalSince(start) >= Self.interval - 15,
           let record = flush() {
            finished.append(record)
            self.start = snapshot.time
        }
        return finished
    }

    /// Ends the current window early, for example when the app quits.
    mutating func flush() -> HistoryRecord? {
        defer { self = HistoryAccumulator() }
        return summary
    }

    /// Display the first readings immediately without writing incomplete periods on every poll.
    var summary: HistoryRecord? {
        guard let last else { return nil }
        return HistoryRecord(
            time: last.time,
            diskFree: disk?.freeBytes,
            diskTotal: disk?.totalBytes,
            cpuAverage: cpu.isEmpty ? nil : cpu.reduce(0, +) / Double(cpu.count),
            cpuPeak: cpu.max(),
            memoryUsed: averageMemory,
            memoryPeak: memory.max(),
            memoryTotal: memoryTotal,
            swapUsed: swap,
            pressure: pressure
        )
    }

    // Divide first so multiple large, valid remote values cannot overflow their sum.
    private var averageMemory: Int64? {
        let count = Int64(memory.count)
        guard count > 0 else { return nil }
        return memory.reduce(0) { $0 + $1 / count } + memory.reduce(0) { $0 + $1 % count } / count
    }
}
