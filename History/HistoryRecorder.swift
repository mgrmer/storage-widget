import Foundation
import Observation

enum HistoryMachine: String, Identifiable, Sendable {
    case mac = "Mac", vps = "VPS"
    var id: Self { self }

    var fileName: String {
        switch self {
        case .mac: "history.csv"  // Keep the original Mac log in place.
        case .vps: "history-vps.csv"
        }
    }
}

enum HistoryScope: String, CaseIterable {
    case both = "Both", mac = "Mac", vps = "VPS"

    var machines: [HistoryMachine] {
        switch self {
        case .both: [.mac, .vps]
        case .mac: [.mac]
        case .vps: [.vps]
        }
    }
}

@MainActor
@Observable
final class HistoryRecorder {
    enum Connection { case disabled, connecting, online, offline }

    let mac: MachineHistory
    let vps: MachineHistory
    private(set) var connection = Connection.disabled
    @ObservationIgnored private var lastTicks: CPUTicks?
    @ObservationIgnored private var lastSample: Date?

    init(directory: URL = HistoryStore.directory) {
        mac = MachineHistory(machine: .mac, directory: directory)
        vps = MachineHistory(machine: .vps, directory: directory)
    }

    var hasVPS: Bool { connection != .disabled || !vps.records.isEmpty || vps.pending != nil }

    subscript(machine: HistoryMachine) -> MachineHistory {
        machine == .mac ? mac : vps
    }

    func logURLs(for scope: HistoryScope) -> [URL] {
        scope.machines.compactMap { machine in
            let log = self[machine]
            return log.records.isEmpty ? nil : log.fileURL
        }
    }

    func sample(disk: DiskSpace?, now: Date = .now) {
        // Ignore quick manual refreshes. Start a new CPU interval after sleep or clock changes.
        if let lastSample {
            let elapsed = now.timeIntervalSince(lastSample)
            if (0..<30).contains(elapsed) { return }
            if elapsed < 0 || elapsed > HistoryAccumulator.maximumGap { lastTicks = nil }
        }
        lastSample = now
        let ticks = CPUTicks.read()
        let cpu = lastTicks.flatMap { previous in ticks?.usage(since: previous) }
        lastTicks = ticks
        mac.add(HardwareSnapshot(time: now, disk: disk, cpu: cpu, memory: SystemProbe.memory()))
    }

    /// Consume the same fresh, validated SSH result as the live panel, once per successful poll.
    func updateVPS(_ status: VPSStatus, at time: Date = .now) {
        switch status {
        case .online(let reading):
            connection = .online
            let memory = MemoryReading(used: reading.memoryUsedBytes, total: reading.memoryTotalBytes,
                                       swap: nil, pressure: nil)
            vps.add(HardwareSnapshot(time: time, disk: reading.disk, cpu: reading.load.cpu, memory: memory))
        case .connecting:
            connection = .connecting
        case .offline:
            connection = .offline
        case .disabled:
            connection = .disabled
            vps.flush()
        }
    }

    func flush() {
        mac.flush()
        vps.flush()
    }
}

/// Each machine has independent windows and a separate CSV, even when both are on screen.
@MainActor
@Observable
final class MachineHistory {
    let machine: HistoryMachine
    private(set) var records: [HistoryRecord] = []
    private(set) var pending: HistoryRecord?
    @ObservationIgnored private let store: HistoryStore
    @ObservationIgnored private var accumulator = HistoryAccumulator()
    @ObservationIgnored private var lastPrune = Date.distantPast

    var fileURL: URL { store.url }

    init(machine: HistoryMachine, directory: URL) {
        self.machine = machine
        store = HistoryStore(url: directory.appending(path: machine.fileName))
        prune(now: .now)
    }

    func add(_ snapshot: HardwareSnapshot) {
        save(accumulator.add(snapshot))
        pending = accumulator.summary
        if snapshot.time.timeIntervalSince(lastPrune) > 86_400 { prune(now: snapshot.time) }
    }

    func flush() {
        if let record = accumulator.flush() { save([record]) }
        pending = nil
    }

    private func save(_ new: [HistoryRecord]) {
        guard !new.isEmpty else { return }
        let ordered = records.last.map { last in new.allSatisfy { $0.time >= last.time } } ?? true
        records.append(contentsOf: new)
        if !ordered { records.sort { $0.time < $1.time } }
        do {
            try store.append(new)
        } catch {
            NSLog("Could not write %@ history: %@", machine.rawValue, error.localizedDescription)
        }
    }

    private func prune(now: Date) {
        lastPrune = now
        do {
            records = try store.prune(now: now)
        } catch {
            records = store.load()
            NSLog("Could not prune %@ history: %@", machine.rawValue, error.localizedDescription)
        }
    }
}
