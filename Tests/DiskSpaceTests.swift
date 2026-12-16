import XCTest

final class DiskSpaceTests: XCTestCase {
    private let gb = DiskSpace.gigabyte

    private func reading(_ bytes: Int64) -> DiskSpace {
        DiskSpace(name: "Test", freeBytes: bytes, totalBytes: 500 * gb)!
    }

    func testExactThresholdsUseDecimalGigabytes() {
        XCTAssertEqual(reading(20_000_000_000).level, .normal)
        XCTAssertEqual(reading(19_999_999_999).level, .low)
        XCTAssertEqual(reading(10_000_000_000).level, .low)
        XCTAssertEqual(reading(9_999_999_999).level, .critical)
        XCTAssertEqual(reading(0).level, .critical)
    }

    func testFormattingDoesNotRoundAcrossWarnings() {
        for threshold in [10, 20] {
            let below = reading(Int64(threshold) * gb - 1)
            XCTAssertEqual(below.freeText, (Double(threshold) - 0.1).formatted(.number))
        }
        XCTAssertEqual(reading(1).freeText, "<" + 0.1.formatted(.number))
        XCTAssertEqual(reading(500 * gb).usedFraction, 0)
        XCTAssertEqual(reading(0).usedFraction, 1)
        XCTAssertEqual(reading(400 * gb).usedText, "20% used")
    }

    func testInvalidMeasurementsAreUnavailable() {
        XCTAssertNil(DiskSpace(name: "Test", freeBytes: 0, totalBytes: 0))
        XCTAssertNil(DiskSpace(name: "Test", freeBytes: -1, totalBytes: 10))
        XCTAssertNil(DiskSpace(name: "Test", freeBytes: 11, totalBytes: 10))
    }

    func testWarnsOnceUntilRecoveryEvenAcrossRestartsAndFailedReads() {
        var alert = SpaceAlert(sent: false)
        XCTAssertNil(alert.update(for: reading(20 * gb)))
        XCTAssertNil(alert.update(for: reading(10 * gb)))
        XCTAssertEqual(alert.update(for: reading(9 * gb)), .send)
        XCTAssertNil(alert.update(for: nil))
        var restarted = SpaceAlert(sent: alert.sent)
        XCTAssertNil(restarted.update(for: reading(8 * gb)))
        XCTAssertEqual(restarted.update(for: reading(10 * gb)), .clear)
        XCTAssertNil(restarted.update(for: reading(18 * gb)))
        XCTAssertEqual(restarted.update(for: reading(7 * gb)), .send)
    }
}
