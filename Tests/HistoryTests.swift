import XCTest

final class HistoryTests: XCTestCase {
    private let gb = DiskSpace.gigabyte
    private let gib: Int64 = 1 << 30
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func snapshot(_ minutes: Double, cpu: Double? = 0.5, memory: Int64 = 8 << 30,
                          pressure: MemoryPressure = .normal, free: Int64 = 100_000_000_000) -> HardwareSnapshot {
        HardwareSnapshot(time: start.addingTimeInterval(minutes * 60),
                         disk: DiskSpace(name: "Test", freeBytes: free, totalBytes: 500 * gb),
                         cpu: cpu,
                         memory: MemoryReading(used: memory, total: 16 << 30, swap: 0, pressure: pressure))
    }

    func testAccumulatorSummarizesFiveMinuteWindows() {
        var accumulator = HistoryAccumulator()
        var records: [HistoryRecord] = []
        for (minute, cpu) in [(0.0, nil), (1, 0.2), (2, 0.4), (3, 0.6), (4, 0.2)] {
            records += accumulator.add(snapshot(minute, cpu: cpu))
        }
        XCTAssertTrue(records.isEmpty)
        records += accumulator.add(snapshot(5, cpu: 0.6, memory: 12 << 30, pressure: .warning))

        XCTAssertEqual(records.count, 1)
        let record = records[0]
        XCTAssertEqual(record.time, start.addingTimeInterval(300))
        XCTAssertEqual(record.cpuAverage!, 0.4, accuracy: 0.0001)
        XCTAssertEqual(record.cpuPeak, 0.6)
        XCTAssertEqual(record.memoryPeak, 12 << 30)
        XCTAssertEqual(record.memoryUsed, (5 * (8 << 30) + (12 << 30)) / 6)
        XCTAssertEqual(record.pressure, .warning)
        XCTAssertTrue(accumulator.isEmpty)

        // The next window runs from the last record, so records land every five minutes.
        for minute in 6...9 { XCTAssertTrue(accumulator.add(snapshot(Double(minute))).isEmpty) }
        XCTAssertEqual(accumulator.add(snapshot(10)).map(\.time), [start.addingTimeInterval(600)])
    }

    func testAccumulatorClosesWindowAcrossSleep() {
        var accumulator = HistoryAccumulator()
        _ = accumulator.add(snapshot(0))
        _ = accumulator.add(snapshot(1))
        let records = accumulator.add(snapshot(120))
        XCTAssertEqual(records.map(\.time), [start.addingTimeInterval(60)])
        XCTAssertEqual(accumulator.flush()?.time, start.addingTimeInterval(120 * 60))
        XCTAssertNil(accumulator.flush())
    }

    func testCSVRoundTripKeepsMissingValues() {
        let full = HistoryRecord(time: start, diskFree: 1, diskTotal: 2, cpuAverage: 0.25, cpuPeak: 0.5,
                                 memoryUsed: 3, memoryPeak: 4, memoryTotal: 5, swapUsed: 6, pressure: .critical)
        let sparse = HistoryRecord(time: start, diskFree: 7)
        XCTAssertEqual(HistoryRecord(csvLine: Substring(full.csvLine)), full)
        XCTAssertEqual(HistoryRecord(csvLine: Substring(sparse.csvLine)), sparse)
        XCTAssertNil(HistoryRecord(csvLine: Substring(HistoryRecord.csvHeader)))
    }

    func testStoreAppendsAndPrunesOldRecords() throws {
        let (store, folder) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = HistoryRecord(time: start.addingTimeInterval(-31 * 86_400), diskFree: 1)
        let recent = HistoryRecord(time: start.addingTimeInterval(-86_400), diskFree: 2)

        try store.append([old])
        try store.append([recent])
        XCTAssertEqual(store.load(), [old, recent])
        XCTAssertEqual(try store.prune(now: start), [recent])
        XCTAssertEqual(store.load(), [recent])
        let text = try String(contentsOf: store.url, encoding: .utf8)
        XCTAssertTrue(text.hasPrefix(HistoryRecord.csvHeader + "\n"))
    }

    private func temporaryStore() -> (HistoryStore, URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        return (HistoryStore(url: folder.appending(path: "history.csv")), folder)
    }

    func testFailedAppendKeepsExistingHistory() throws {
        let (store, folder) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let existing = (0..<5).map { HistoryRecord(time: start.addingTimeInterval(Double($0) * 300), diskFree: 1) }
        try store.append(existing)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: store.url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: store.url.path) }

        XCTAssertThrowsError(try store.append([HistoryRecord(time: start.addingTimeInterval(1_800))]))
        XCTAssertEqual(store.load(), existing)
    }

    func testAppendAfterUnterminatedLineKeepsBothRecords() throws {
        let (store, folder) = temporaryStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = HistoryRecord(time: start, diskFree: 1)
        let second = HistoryRecord(time: start.addingTimeInterval(300), diskFree: 2)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data((HistoryRecord.csvHeader + "\n" + first.csvLine).utf8).write(to: store.url)

        try store.append([second])
        XCTAssertEqual(store.load(), [first, second])
    }

    func testForecastLineReachesZeroOnTheFullDate() {
        let forecast = DiskForecast(latest: start, latestFree: 10 * gb, bytesPerDay: -5 * Double(gb), basedOn: 86_400)
        let horizon = start.addingTimeInterval(7 * 86_400)
        let line = forecast.line(until: horizon)
        XCTAssertEqual(line.map(\.date), [start, start.addingTimeInterval(2 * 86_400), horizon])
        XCTAssertEqual(line.map(\.free), [Double(10 * gb), 0, 0])

        let slow = DiskForecast(latest: start, latestFree: 100 * gb, bytesPerDay: -2 * Double(gb), basedOn: 86_400)
        XCTAssertEqual(slow.line(until: horizon).map(\.free), [Double(100 * gb), Double(86 * gb)])
    }

    func testLowDiskIsFlaggedBeforeForecastIsReady() {
        let history = [HistoryRecord(time: start, diskFree: 15 * gb)]
        XCTAssertEqual(HistoryAnalysis(records: history, now: start).disk.status, .watch)
    }

    func testCPUTicksHandleCounterWrap() {
        let earlier = CPUTicks(user: UInt32.max - 9, system: 0, idle: 100, nice: 0)
        let later = CPUTicks(user: 20, system: 0, idle: 130, nice: 0)
        XCTAssertEqual(later.usage(since: earlier)!, 0.5, accuracy: 0.0001)
        XCTAssertNil(later.usage(since: later))
    }

    private func records(days: Double, every minutes: Double = 60,
                         _ make: (Double) -> HistoryRecord) -> [HistoryRecord] {
        stride(from: 0, through: days * 24 * 60, by: minutes).map { make($0 / (24 * 60)) }
    }

    func testForecastProjectsShrinkingDisk() {
        // 100 GB free, losing 2 GB a day for 5 days.
        let now = start.addingTimeInterval(5 * 86_400)
        let history = records(days: 5) { day in
            HistoryRecord(time: self.start.addingTimeInterval(day * 86_400),
                          diskFree: Int64((100 - 2 * day) * Double(self.gb)))
        }
        let analysis = HistoryAnalysis(records: history, now: now)
        let forecast = try! XCTUnwrap(analysis.forecast)
        XCTAssertEqual(forecast.bytesPerDay / Double(gb), -2, accuracy: 0.001)
        XCTAssertEqual(forecast.daysUntil(0)!, 45, accuracy: 0.01)
        XCTAssertEqual(forecast.daysUntil(20 * gb)!, 35, accuracy: 0.01)
        XCTAssertEqual(analysis.disk.status, .watch)
        XCTAssertEqual(analysis.disk.headline, "Full in ~45 days")
    }

    func testForecastNeedsTwelveHoursAndReportsStableDisk() {
        let short = records(days: 0.4, every: 5) { day in
            HistoryRecord(time: self.start.addingTimeInterval(day * 86_400), diskFree: 50 * self.gb)
        }
        XCTAssertNil(HistoryAnalysis(records: short, now: short.last!.time).forecast)
        XCTAssertEqual(HistoryAnalysis(records: short, now: short.last!.time).disk.status, .collecting)

        let stable = records(days: 3) { day in
            HistoryRecord(time: self.start.addingTimeInterval(day * 86_400), diskFree: 50 * self.gb)
        }
        let analysis = HistoryAnalysis(records: stable, now: stable.last!.time)
        XCTAssertEqual(analysis.disk.status, .good)
        XCTAssertNil(analysis.forecast?.daysUntil(0))
    }

    func testMemoryVerdictUsesPressure() {
        func analysis(elevatedEvery n: Int) -> HistoryAnalysis {
            var index = 0
            let history = records(days: 2, every: 5) { day in
                index += 1
                return HistoryRecord(time: self.start.addingTimeInterval(day * 86_400),
                                     memoryUsed: 12 * self.gib, memoryTotal: 16 * self.gib, swapUsed: 0,
                                     pressure: index % n == 0 ? .warning : .normal)
            }
            return HistoryAnalysis(records: history, now: history.last!.time)
        }
        XCTAssertEqual(analysis(elevatedEvery: 5).memory.status, .act)
        XCTAssertEqual(analysis(elevatedEvery: 40).memory.status, .watch)
        XCTAssertEqual(analysis(elevatedEvery: 1_000_000).memory.status, .good)
    }

    func testCPUVerdictCountsBusyTime() {
        func analysis(busyEvery n: Int) -> HistoryAnalysis {
            var index = 0
            let history = records(days: 2, every: 5) { day in
                index += 1
                return HistoryRecord(time: self.start.addingTimeInterval(day * 86_400),
                                     cpuAverage: index % n == 0 ? 0.95 : 0.1)
            }
            return HistoryAnalysis(records: history, now: history.last!.time)
        }
        XCTAssertEqual(analysis(busyEvery: 5).cpu.status, .act)
        XCTAssertEqual(analysis(busyEvery: 30).cpu.status, .watch)
        XCTAssertEqual(analysis(busyEvery: 1_000_000).cpu.status, .good)
    }

    func testHourlyBucketsBreakAcrossGapsAndIgnoreOldData() {
        let history = [
            HistoryRecord(time: start.addingTimeInterval(-8 * 86_400), cpuAverage: 1),
            HistoryRecord(time: start, cpuAverage: 0.2),
            HistoryRecord(time: start.addingTimeInterval(600), cpuAverage: 0.4, cpuPeak: 0.9),
            HistoryRecord(time: start.addingTimeInterval(5 * 3600), cpuAverage: 0.1),
        ]
        let analysis = HistoryAnalysis(records: history, now: start.addingTimeInterval(6 * 3600))
        XCTAssertEqual(analysis.records.count, 3)
        XCTAssertEqual(analysis.hours.count, 2)
        XCTAssertEqual(analysis.hours[0].cpuAverage!, 0.3, accuracy: 0.0001)
        XCTAssertEqual(analysis.hours[0].cpuPeak, 0.9)
        XCTAssertEqual(analysis.hours.map(\.segment), [0, 1])
    }
}
