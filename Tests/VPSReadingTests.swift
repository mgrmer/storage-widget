import XCTest

final class VPSReadingTests: XCTestCase {
    private let sample = "v1 120 400 2048 8192 25000000 100000000\n"

    func testReadsAggregateCPUAvailableMemoryAndRootDisk() throws {
        let reading = try XCTUnwrap(VPSReading(sample))
        XCTAssertEqual(reading.load.cpu, 0.3)
        XCTAssertEqual(reading.load.memory, 0.75)
        XCTAssertEqual(reading.disk.freeBytes, 25_600_000_000)
        XCTAssertEqual(reading.disk.totalBytes, 102_400_000_000)
    }

    func testZeroAndFullUsageAreValid() throws {
        let full = try XCTUnwrap(VPSReading("v1 4 4 0 10 0 1"))
        XCTAssertEqual(full.load.cpu, 1)
        XCTAssertEqual(full.load.memory, 1)
        XCTAssertEqual(full.disk.freeBytes, 0)
        let empty = try XCTUnwrap(VPSReading("v1 0 4 10 10 1 1"))
        XCTAssertEqual(empty.load.cpu, 0)
        XCTAssertEqual(empty.load.memory, 0)
        XCTAssertEqual(empty.disk.usedFraction, 0)
    }

    func testRejectsUnexpectedOutputAndImpossibleMeasurements() {
        for line in ["", "banner\n" + sample, "v2 1 4 5 10 1 2", "v1 1 4 5 10 1", "v1 1 0 1 1 1 1",
                     "v1 2 1 1 1 1 1", "v1 1 4 0 0 1 1", "v1 1 4 6 5 1 1", "v1 1 4 1 2 -1 1",
                     "v1 1 4 1 2 2 1", "v1 1 4 1 2 1 \(Int64.max)"] {
            XCTAssertNil(VPSReading(line), line)
        }
    }

    func testWidgetRejectsOldMissingInvalidAndFutureSamples() throws {
        let now = Date()
        let value = VPSSnapshot(date: now, line: sample)
        let decoded = try JSONDecoder().decode(VPSSnapshot.self, from: JSONEncoder().encode(value))
        guard case .online = decoded.status(at: now.addingTimeInterval(10)) else {
            return XCTFail("Expected a fresh VPS reading")
        }
        for status in [decoded.status(at: now.addingTimeInterval(36)), decoded.status(at: now.addingTimeInterval(-1)),
                       VPSSnapshot(date: now, line: nil).status(at: now),
                       VPSSnapshot(date: now, line: "invalid").status(at: now)] {
            guard case .offline = status else { return XCTFail("Expected an offline VPS") }
        }
        XCTAssertFalse(VPSStatus.disabled.enabled)
        XCTAssertTrue(VPSStatus.offline.enabled)
    }
}
