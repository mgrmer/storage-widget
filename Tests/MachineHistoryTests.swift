import XCTest

@MainActor
final class MachineHistoryTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    // The existing CSV stores timestamps to whole seconds.
    private let now = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded(.down))

    private func reading() throws -> VPSReading {
        try XCTUnwrap(VPSReading("v1 1 4 3072 4096 80000000 100000000"))
    }

    private func local(_ time: Date) -> HardwareSnapshot {
        HardwareSnapshot(time: time, disk: DiskSpace(name: "Mac", freeBytes: 5_000_000_000,
                                                    totalBytes: 50_000_000_000), cpu: 0.75,
                         memory: MemoryReading(used: 6 << 30, total: 8 << 30, swap: 512, pressure: .warning))
    }

    func testExistingMacCSVAndVPSHistoryStaySeparateAfterRestart() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = HistoryRecord(time: now.addingTimeInterval(-3600), diskFree: 1)
        let legacy = HistoryStore(url: folder.appending(path: "history.csv"))
        try legacy.append([old])
        let recorder = HistoryRecorder(directory: folder)
        XCTAssertFalse(recorder.hasVPS)
        XCTAssertEqual(recorder.mac.records, [old])
        XCTAssertTrue(recorder.vps.records.isEmpty)
        let earlier = now.addingTimeInterval(-300)
        recorder.mac.add(local(earlier))
        recorder.updateVPS(.online(try reading()), at: earlier)
        XCTAssertTrue(recorder.hasVPS)
        XCTAssertNotEqual(recorder.mac.fileURL, recorder.vps.fileURL)
        recorder.mac.add(local(now))
        recorder.updateVPS(.online(try reading()), at: now)
        let restored = HistoryRecorder(directory: folder)
        XCTAssertEqual(restored.mac.records.count, 2)
        XCTAssertEqual(restored.mac.records.first?.diskFree, 1)
        XCTAssertEqual(restored.mac.records.last?.cpuAverage, 0.75)
        XCTAssertEqual(restored.mac.records.last?.pressure, .warning)
        XCTAssertEqual(restored.vps.records.count, 1)
        let vps = try XCTUnwrap(restored.vps.records.first)
        XCTAssertEqual(vps.cpuAverage, 0.25)
        XCTAssertEqual(vps.diskFree, 80_000_000 * 1024)
        XCTAssertEqual(vps.memoryUsed, 1024 * 1024)
        XCTAssertEqual(vps.memoryTotal, 4096 * 1024)
        XCTAssertNil(vps.pressure)
        XCTAssertNil(vps.swapUsed)
        XCTAssertTrue(restored.hasVPS)
        XCTAssertEqual(restored.logURLs(for: .mac), [legacy.url])
        XCTAssertEqual(restored.logURLs(for: .vps), [restored.vps.fileURL])
        XCTAssertEqual(restored.logURLs(for: .both), [legacy.url, restored.vps.fileURL])
    }

    func testOfflineAndPausedStatesNeverInventReadings() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = HistoryRecorder(directory: folder)
        recorder.updateVPS(.connecting, at: now)
        recorder.updateVPS(.offline, at: now)
        XCTAssertTrue(recorder.hasVPS)
        XCTAssertNil(recorder.vps.pending)
        let before = now.addingTimeInterval(-7200)
        recorder.updateVPS(.online(try reading()), at: before)
        recorder.updateVPS(.offline, at: before.addingTimeInterval(30))
        XCTAssertEqual(recorder.vps.pending?.time, before)
        recorder.updateVPS(.online(try reading()), at: now)
        XCTAssertEqual(recorder.vps.records.map(\.time), [before])
        recorder.updateVPS(.disabled)
        XCTAssertNil(recorder.vps.pending)
        XCTAssertTrue(recorder.hasVPS)
        XCTAssertEqual(recorder.vps.records.map(\.time), [before, now])
        recorder.flush()
        XCTAssertEqual(recorder.vps.records.count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: recorder.mac.fileURL.path))
        let report = HistoryAnalysis(records: recorder.vps.records, now: now)
        XCTAssertEqual(report.hours.map(\.segment), [0, 1])
        XCTAssertEqual(report.savedCount, 2)
    }

    func testFirstSampleAndFilteringDoNotMixOrDisableMachines() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = HistoryRecorder(directory: folder)
        recorder.mac.add(local(now))
        recorder.updateVPS(.online(try reading()), at: now)
        XCTAssertEqual(HistoryScope.both.machines, [.mac, .vps])
        XCTAssertEqual(HistoryScope.mac.machines, [.mac])
        XCTAssertEqual(HistoryScope.vps.machines, [.vps])
        for machine in HistoryScope.both.machines {
            let history = recorder[machine]
            let analysis = HistoryAnalysis(records: history.records, pending: history.pending, now: now)
            XCTAssertEqual(analysis.hours.count, 1)
            XCTAssertEqual(analysis.hours.first?.diskFreeGB, machine == .mac ? 5 : 81.92)
            XCTAssertEqual(analysis.coverage, 0)
            XCTAssertEqual(analysis.savedCount, 0)
            XCTAssertNil(analysis.forecast)
            XCTAssertEqual(analysis.disk.status, machine == .mac ? .act : .collecting)
            XCTAssertTrue(history.records.isEmpty)
        }
        recorder.flush()
        XCTAssertNil(recorder.mac.pending)
        XCTAssertNil(recorder.vps.pending)
        XCTAssertEqual(recorder.mac.records.count, 1)
        XCTAssertEqual(recorder.vps.records.count, 1)
    }

    func testServerPollsKeepTheirOwnAverageAndDoNotDelayMacWindows() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = HistoryRecorder(directory: folder)
        recorder.mac.add(local(now))
        let peak = try XCTUnwrap(VPSReading("v1 3 4 1024 4096 80000000 100000000"))
        recorder.updateVPS(.online(try reading()), at: now.addingTimeInterval(30))
        recorder.updateVPS(.online(peak), at: now.addingTimeInterval(40))
        recorder.updateVPS(.offline, at: now.addingTimeInterval(50))
        recorder.mac.add(local(now.addingTimeInterval(300)))
        XCTAssertEqual(recorder.mac.records.count, 1)
        XCTAssertTrue(recorder.vps.records.isEmpty)
        XCTAssertEqual(recorder.vps.pending?.memoryUsed, 2 * 1024 * 1024)
        XCTAssertEqual(recorder.vps.pending?.memoryPeak, 3 * 1024 * 1024)
        XCTAssertEqual(recorder.vps.pending?.cpuAverage, 0.5)
        XCTAssertEqual(recorder.vps.pending?.cpuPeak, 0.75)
        XCTAssertEqual(recorder.logURLs(for: .both), [recorder.mac.fileURL])
        recorder.updateVPS(.online(peak), at: now.addingTimeInterval(330))
        XCTAssertEqual(recorder.vps.records.count, 1)
        XCTAssertNil(recorder.vps.pending)
    }

    func testVPSMemoryOverflowAndExtremeValidValues() async throws {
        XCTAssertNil(VPSReading("v1 1 4 0 \(Int64.max) 4 10"))
        let kb = Int64.max / 1024
        let value = try XCTUnwrap(VPSReading("v1 1 4 0 \(kb) 4 10"))
        let recorder = HistoryRecorder(directory: folder)
        for t in 0...3 { recorder.updateVPS(.online(value), at: now.addingTimeInterval(Double(t))) }
        XCTAssertEqual(recorder.vps.pending?.memoryUsed, kb * 1024)
    }
}
