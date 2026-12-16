import Foundation

struct DiskSpace: Equatable {
    enum Level {
        case normal, low, critical
    }

    static let gigabyte: Int64 = 1_000_000_000
    let name: String
    let freeBytes: Int64
    let totalBytes: Int64

    init?(name: String, freeBytes: Int64, totalBytes: Int64) {
        guard totalBytes > 0, (0...totalBytes).contains(freeBytes) else { return nil }
        self.name = name.isEmpty ? "Startup Disk" : name
        self.freeBytes = freeBytes
        self.totalBytes = totalBytes
    }

    static func read() -> DiskSpace? {
        let startup = URL(fileURLWithPath: "/", isDirectory: true)
        guard let values = try? startup.resourceValues(forKeys: [
            .volumeNameKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey
        ]),
        let available = values.volumeAvailableCapacity,
        let capacity = values.volumeTotalCapacity else { return nil }

        return DiskSpace(
            name: values.volumeName ?? "Startup Disk",
            freeBytes: Int64(available),
            totalBytes: Int64(capacity)
        )
    }

    var level: Level {
        if freeBytes < 10 * Self.gigabyte { return .critical }
        if freeBytes < 20 * Self.gigabyte { return .low }
        return .normal
    }

    var usedFraction: Double {
        Double(totalBytes - freeBytes) / Double(totalBytes)
    }

    var usedText: String {
        if usedFraction > 0.99 && freeBytes > 0 { return ">99% used" }
        if usedFraction < 0.01 && freeBytes < totalBytes { return "<1% used" }
        return "\(Int((usedFraction * 100).rounded()))% used"
    }

    var freeText: String {
        // Truncate before formatting so 9.99 GB never appears as 10 GB in red.
        let tenths = freeBytes / (Self.gigabyte / 10)
        if tenths == 0 && freeBytes > 0 { return "<" + 0.1.formatted(.number) }
        let digits = tenths < 1_000 ? 1 : 0
        return (Double(tenths) / 10).formatted(.number.precision(.fractionLength(digits)))
    }

    var totalText: String {
        let gb = Double(totalBytes) / Double(Self.gigabyte)
        if gb >= 1_000 {
            return (gb / 1_000).formatted(.number.precision(.fractionLength(0...1))) + " TB"
        }
        return gb.formatted(.number.precision(.fractionLength(0))) + " GB"
    }

    var summary: String {
        "\(name), \(freeText) GB free of \(totalText), \(usedText)"
    }
}

struct SpaceAlert {
    enum Action: Equatable {
        case send, clear
    }

    private(set) var sent: Bool

    mutating func update(for reading: DiskSpace?) -> Action? {
        guard let reading else { return nil }
        let critical = reading.level == .critical
        guard critical != sent else { return nil }
        sent = critical
        return critical ? .send : .clear
    }
}
