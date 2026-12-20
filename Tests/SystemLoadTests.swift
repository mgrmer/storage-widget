import XCTest

final class SystemLoadTests: XCTestCase {
    func testCPUCountsOnlyTicksSinceLastSampleAcrossAllCores() {
        let start = CPUTicks(user: 100, system: 30, idle: 5, nice: 0)
        let end = CPUTicks(user: 112, system: 36, idle: 85, nice: 2)
        XCTAssertEqual(end.usage(since: start), 0.2)
        XCTAssertNil(start.usage(since: start))
        XCTAssertEqual(CPUTicks(user: 100, system: 30, idle: 10, nice: 0).usage(since: start), 0)
        XCTAssertEqual(CPUTicks(user: 110, system: 30, idle: 5, nice: 0).usage(since: start), 1)
    }

    func testCPUCountersCanWrap() {
        let start = CPUTicks(user: .max - 1, system: 0, idle: .max, nice: 0)
        let end = CPUTicks(user: 1, system: 0, idle: 8, nice: 0)
        XCTAssertEqual(end.usage(since: start), 0.25)
    }

    func testMemoryExcludesCacheAndPurgeablePages() {
        var stats = vm_statistics64()
        stats.internal_page_count = 45
        stats.purgeable_count = 5
        stats.external_page_count = 20
        stats.wire_count = 10
        stats.compressor_page_count = 15
        stats.total_uncompressed_pages_in_compressor = 50
        for size in [4_096, 16_384] {
            XCTAssertEqual(PhysicalMemory(stats, pageSize: size, physicalBytes: UInt64(size * 100))?.fraction, 0.65)
        }
    }

    func testMemoryHandlesInconsistentCountersAndMissingCapacity() {
        var stats = vm_statistics64()
        stats.purgeable_count = 5
        stats.wire_count = 1
        XCTAssertEqual(PhysicalMemory(stats, pageSize: 4096, physicalBytes: 8192)?.fraction, 0.5)
        XCTAssertEqual(PhysicalMemory(stats, pageSize: 4096, physicalBytes: 1024)?.fraction, 1)
        XCTAssertNil(PhysicalMemory(stats, pageSize: 4096, physicalBytes: 0))
    }

    func testMissingReadingIsDistinctFromZero() {
        let load = SystemLoad(cpu: nil, memory: 0)
        XCTAssertEqual(load.summary, "CPU unavailable, memory 0%")
        XCTAssertEqual(SystemLoad(cpu: 0.238, memory: nil).summary, "CPU 24%, memory unavailable")
    }
}
