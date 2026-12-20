import Foundation

struct VPSReading {
    let disk: DiskSpace
    let load: SystemLoad
    let memoryUsedBytes: Int64
    let memoryTotalBytes: Int64

    // The sample contains CPU ticks, available/total RAM and available/total disk in KiB.
    init?(_ line: String) {
        let fields = line.split(whereSeparator: \.isWhitespace)
        guard fields.count == 7, fields[0] == "v1",
              let busy = Int64(fields[1]), let ticks = Int64(fields[2]),
              ticks > 0, (0...ticks).contains(busy),
              let available = Int64(fields[3]), let memory = Int64(fields[4]),
              (1...Int64.max / 1024).contains(memory), (0...memory).contains(available),
              let free = Int64(fields[5]), let capacity = Int64(fields[6]),
              (1...Int64.max / 1024).contains(capacity), (0...capacity).contains(free),
              let disk = DiskSpace(name: "VPS", freeBytes: free * 1024, totalBytes: capacity * 1024)
        else { return nil }
        self.disk = disk
        memoryUsedBytes = (memory - available) * 1024
        memoryTotalBytes = memory * 1024
        load = SystemLoad(cpu: Double(busy) / Double(ticks), memory: Double(memory - available) / Double(memory))
    }
}

enum VPSStatus {
    case disabled, connecting, offline, online(VPSReading)

    var enabled: Bool {
        if case .disabled = self { return false }
        return true
    }

    var summary: String {
        switch self {
        case .disabled: "VPS disabled"
        case .connecting: "VPS connecting"
        case .offline: "VPS offline"
        case let .online(reading): "VPS · \(reading.disk.freeText) GB free · \(reading.load.summary)"
        }
    }
}

// Only the Mac app runs the user script. WidgetKit reads the latest sample at timeline creation.
struct VPSSnapshot: Codable {
    let date: Date
    let line: String?

    func status(at now: Date) -> VPSStatus {
        guard (0...35).contains(now.timeIntervalSince(date)),
              let line, let reading = VPSReading(line) else { return .offline }
        return .online(reading)
    }

    private static var file: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "VPSGroup") as? String,
              !group.hasPrefix("."), !group.isEmpty else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("vps.json")
    }

    static func read() -> VPSStatus {
        guard let file, let data = try? Data(contentsOf: file) else { return .disabled }
        guard let snapshot = try? JSONDecoder().decode(Self.self, from: data) else { return .offline }
        return snapshot.status(at: .now)
    }

    static func save(_ snapshot: Self?) {
        guard let file else { return }
        do {
            if let snapshot {
                try JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
            } else if FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.removeItem(at: file)
            }
        } catch {
            NSLog("Could not save VPS snapshot: %@", error.localizedDescription)
        }
    }
}
