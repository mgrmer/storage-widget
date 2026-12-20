import Foundation

/// Hourly averages and peaks for charting. Memory uses binary gigabytes, as macOS reports RAM.
struct HourBucket: Identifiable, Sendable {
    let time: Date
    /// Consecutive hours share a segment, so charts do not draw lines across sleep or downtime.
    let segment: Int
    let diskFreeGB: Double?
    let cpuAverage: Double?
    let cpuPeak: Double?
    let memoryGB: Double?
    let memoryPeakGB: Double?
    let swapGB: Double?
    let pressure: MemoryPressure?

    var id: Date { time }
}

/// A straight-line trend of free disk space, anchored at the latest reading.
struct DiskForecast: Sendable {
    let latest: Date
    let latestFree: Int64
    /// Negative when free space is shrinking.
    let bytesPerDay: Double
    let basedOn: TimeInterval

    func free(at date: Date) -> Double {
        Double(latestFree) + bytesPerDay * date.timeIntervalSince(latest) / 86_400
    }

    /// The projected line from the latest reading to `horizon`, as (time, free bytes) points.
    /// When the disk fills before the horizon, the line reaches zero on that day and stays there.
    func line(until horizon: Date) -> [(date: Date, free: Double)] {
        guard horizon > latest else { return [(latest, Double(latestFree))] }
        if let days = daysUntil(0), days > 0 {
            let full = latest.addingTimeInterval(days * 86_400)
            if full < horizon {
                return [(latest, Double(latestFree)), (full, 0), (horizon, 0)]
            }
        }
        return [(latest, Double(latestFree)), (horizon, max(0, free(at: horizon)))]
    }

    /// Days from the latest reading until free space falls to `bytes`; 0 if it already has, nil if it never will.
    func daysUntil(_ bytes: Int64) -> Double? {
        if latestFree <= bytes { return 0 }
        guard bytesPerDay < 0 else { return nil }
        return Double(latestFree - bytes) / -bytesPerDay
    }
}

struct Verdict: Equatable, Sendable {
    enum Status: Equatable, Sendable { case collecting, good, watch, act }

    let status: Status
    let headline: String
    let detail: String
}

struct HistoryAnalysis: Sendable {
    static let window: TimeInterval = 7 * 86_400
    static let minimumForecastSpan: TimeInterval = 12 * 3600
    static let minimumVerdictSpan: TimeInterval = 3600

    let now: Date
    /// The left edge of the charts: the start of the hour that holds the oldest reading in the window.
    let chartStart: Date
    let records: [HistoryRecord]
    let hours: [HourBucket]
    let savedCount: Int
    /// Approximate coverage for assessments. A period saved on quit can be shorter than five minutes.
    let coverage: TimeInterval
    let forecast: DiskForecast?
    let disk: Verdict
    let memory: Verdict
    let cpu: Verdict

    init(records all: [HistoryRecord], pending: HistoryRecord? = nil,
         now: Date = .now, calendar: Calendar = .current) {
        let saved = all.filter { (0...Self.window).contains(now.timeIntervalSince($0.time)) }
        var records = saved
        if let pending, (0...Self.window).contains(now.timeIntervalSince(pending.time)) {
            // Show the current period immediately. Only completed periods count toward coverage.
            let index = records.lastIndex { $0.time <= pending.time }.map { $0 + 1 } ?? 0
            records.insert(pending, at: index)
        }
        self.now = now
        let windowStart = now.addingTimeInterval(-Self.window)
        chartStart = calendar.dateInterval(of: .hour, for: windowStart)?.start ?? windowStart
        self.records = records
        savedCount = saved.count
        coverage = min(Self.window, Double(savedCount) * HistoryAccumulator.interval)
        hours = Self.buckets(records, calendar: calendar)
        forecast = Self.forecast(saved)
        disk = Self.diskVerdict(records, forecast: forecast)
        memory = Self.memoryVerdict(saved, coverage: coverage)
        cpu = Self.cpuVerdict(saved, coverage: coverage)
    }

    // MARK: Buckets

    private static func buckets(_ records: [HistoryRecord], calendar: Calendar) -> [HourBucket] {
        let groups = Dictionary(grouping: records) {
            calendar.dateInterval(of: .hour, for: $0.time)?.start ?? $0.time
        }
        var segment = 0
        var previous: Date?
        return groups.keys.sorted().map { hour in
            let group = groups[hour]!
            if let previous, hour.timeIntervalSince(previous) > 3600 { segment += 1 }
            previous = hour
            return HourBucket(
                time: hour,
                segment: segment,
                diskFreeGB: mean(group.compactMap(\.diskFree).map { Double($0) / Double(DiskSpace.gigabyte) }),
                cpuAverage: mean(group.compactMap(\.cpuAverage)),
                cpuPeak: group.compactMap(\.cpuPeak).max(),
                memoryGB: mean(group.compactMap(\.memoryUsed).map(binaryGB)),
                memoryPeakGB: group.compactMap(\.memoryPeak).max().map(binaryGB),
                swapGB: group.compactMap(\.swapUsed).max().map(binaryGB),
                pressure: group.compactMap(\.pressure).max()
            )
        }
    }

    // MARK: Disk

    private static func forecast(_ records: [HistoryRecord]) -> DiskForecast? {
        let points = records.compactMap { record in record.diskFree.map { (record.time, Double($0)) } }
        guard points.count >= 12, let first = points.first, let last = points.last,
              last.0.timeIntervalSince(first.0) >= minimumForecastSpan else { return nil }

        // Least-squares slope of free bytes against time in days.
        let xs = points.map { $0.0.timeIntervalSince(first.0) / 86_400 }
        let ys = points.map(\.1)
        let meanX = xs.reduce(0, +) / Double(xs.count)
        let meanY = ys.reduce(0, +) / Double(ys.count)
        let covariance = zip(xs, ys).reduce(0) { $0 + ($1.0 - meanX) * ($1.1 - meanY) }
        let variance = xs.reduce(0) { $0 + ($1 - meanX) * ($1 - meanX) }
        guard variance > 0 else { return nil }

        return DiskForecast(latest: last.0, latestFree: Int64(last.1),
                            bytesPerDay: covariance / variance,
                            basedOn: last.0.timeIntervalSince(first.0))
    }

    private static func diskVerdict(_ records: [HistoryRecord], forecast: DiskForecast?) -> Verdict {
        let gb = Double(DiskSpace.gigabyte)
        guard let latest = records.last(where: { $0.diskFree != nil })?.diskFree else {
            return Verdict(status: .collecting, headline: "Collecting data",
                           detail: "Disk history appears after the first five minutes.")
        }
        let free = gbText(Double(latest) / gb)
        guard let forecast else {
            if latest < 10 * DiskSpace.gigabyte {
                return Verdict(status: .act, headline: "Almost full", detail: "\(free) free at the last reading.")
            }
            if latest < 20 * DiskSpace.gigabyte {
                return Verdict(status: .watch, headline: "Low space",
                               detail: "\(free) free. A forecast appears after 12 hours of history.")
            }
            return Verdict(status: .collecting, headline: "Collecting data",
                           detail: "\(free) free. A forecast appears after 12 hours of history.")
        }

        let perDay = forecast.bytesPerDay / gb
        if perDay > -0.1 {
            let change = perDay >= 0.1 ? "Gaining \(gbText(perDay)) a day" : "Little change this week"
            let status: Verdict.Status = latest < 10 * DiskSpace.gigabyte ? .act
                : latest < 20 * DiskSpace.gigabyte ? .watch : .good
            return Verdict(status: status, headline: "Stable", detail: "\(change), \(free) free.")
        }

        let usage = "Using \(gbText(-perDay)) a day"
        let toFull = forecast.daysUntil(0) ?? .infinity
        let toLow = forecast.daysUntil(20 * DiskSpace.gigabyte) ?? .infinity
        let status: Verdict.Status = toLow < 14 ? .act : toLow < 60 ? .watch : .good
        let lowNote = toLow > 0 && toLow < toFull ? ". Below 20 GB in \(daysText(toLow))" : ""
        return Verdict(status: status, headline: "Full in \(daysText(toFull))", detail: usage + lowNote + ".")
    }

    // MARK: Memory

    private static func memoryVerdict(_ records: [HistoryRecord], coverage: TimeInterval) -> Verdict {
        let readings = records.filter { $0.memoryUsed != nil }
        guard coverage >= minimumVerdictSpan, let total = readings.last?.memoryTotal, total > 0 else {
            return Verdict(status: .collecting, headline: "Collecting data",
                           detail: "A verdict appears after an hour of history.")
        }
        let totalText = gbText(binaryGB(total), digits: 0)
        let peak = gbText(binaryGB(readings.compactMap { $0.memoryPeak ?? $0.memoryUsed }.max() ?? 0))
        let swap = percentile(readings.compactMap(\.swapUsed).map(Double.init), 0.95) ?? 0
        let swapNote = swap >= Double(1 << 30) ? ", swap up to \(gbText(swap / Double(1 << 30)))" : ""

        let pressures = readings.compactMap(\.pressure)
        if !pressures.isEmpty {
            let elevated = share(pressures) { $0 >= .warning }
            let critical = share(pressures) { $0 == .critical }
            let detail = "Pressure high in \(percentText(elevated)) of 5-minute periods. "
                + "Peak \(peak) of \(totalText)\(swapNote)."
            if critical >= 0.01 || elevated >= 0.10 {
                return Verdict(status: .act, headline: "More memory would help", detail: detail)
            }
            if elevated >= 0.01 {
                return Verdict(status: .watch, headline: "Tight at times", detail: detail)
            }
            return Verdict(status: .good, headline: "Enough memory",
                           detail: "Pressure stayed normal. Peak \(peak) of \(totalText)\(swapNote).")
        }

        // Without pressure readings, fall back to how full RAM ran and how much spilled to swap.
        let used = percentile(readings.compactMap(\.memoryUsed).map { Double($0) / Double(total) }, 0.95) ?? 0
        let detail = "Usually below \(percentText(used)) full. Peak \(peak) of \(totalText)\(swapNote)."
        if used >= 0.95 && swap >= 0.25 * Double(total) {
            return Verdict(status: .act, headline: "More memory would help", detail: detail)
        }
        if used >= 0.90 {
            return Verdict(status: .watch, headline: "Tight at times", detail: detail)
        }
        return Verdict(status: .good, headline: "Enough memory", detail: detail)
    }

    // MARK: CPU

    private static func cpuVerdict(_ records: [HistoryRecord], coverage: TimeInterval) -> Verdict {
        let loads = records.compactMap(\.cpuAverage)
        guard coverage >= minimumVerdictSpan, let average = mean(loads) else {
            return Verdict(status: .collecting, headline: "Collecting data",
                           detail: "A verdict appears after an hour of history.")
        }
        let busy = share(loads) { $0 >= 0.8 }
        let detail = "Average \(percentText(average)). " + (busy == 0
            ? "Stayed below 80%."
            : "At least 80% busy in \(percentText(busy)) of periods.")
        if busy >= 0.10 { return Verdict(status: .act, headline: "Often maxed out", detail: detail) }
        if busy >= 0.02 { return Verdict(status: .watch, headline: "Busy at times", detail: detail) }
        return Verdict(status: .good, headline: "Plenty of headroom", detail: detail)
    }

    // MARK: Helpers

    static func binaryGB(_ bytes: Int64) -> Double { Double(bytes) / Double(1 << 30) }

    static func gbText(_ value: Double, digits: Int = 1) -> String {
        value.formatted(.number.precision(.fractionLength(0...digits))) + " GB"
    }

    static func daysText(_ days: Double) -> String {
        if days < 1 { return "under a day" }
        if days > 365 { return "over a year" }
        let count = Int(days.rounded())
        return count == 1 ? "~1 day" : "~\(count) days"
    }

    static func percentText(_ fraction: Double) -> String {
        if fraction > 0 && fraction < 0.01 { return "<1%" }
        return fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    private static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    private static func share<T>(_ values: [T], where test: (T) -> Bool) -> Double {
        values.isEmpty ? 0 : Double(values.filter(test).count) / Double(values.count)
    }

    static func percentile(_ values: [Double], _ p: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return sorted[min(sorted.count - 1, Int((Double(sorted.count - 1) * p).rounded()))]
    }
}
