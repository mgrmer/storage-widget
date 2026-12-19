import Foundation
import Observation

/// Samples CPU, memory and disk on each refresh and logs a five-minute summary to disk.
@MainActor
@Observable
final class HistoryRecorder {
    private(set) var records: [HistoryRecord] = []

    @ObservationIgnored private let store: HistoryStore
    @ObservationIgnored private var accumulator = HistoryAccumulator()
    @ObservationIgnored private var lastTicks: CPUTicks?
    @ObservationIgnored private var lastSample: Date?
    @ObservationIgnored private var lastPrune = Date.distantPast

    var fileURL: URL { store.url }

    init(store: HistoryStore = .standard) {
        self.store = store
        prune()
    }

    /// Takes a reading. Calls closer than 30 seconds apart are ignored so manual refreshes
    /// do not skew the averages with very short CPU intervals.
    func sample(disk: DiskSpace?, now: Date = .now) {
        if let lastSample, now.timeIntervalSince(lastSample) < 30 { return }
        lastSample = now

        let ticks = SystemProbe.cpuTicks()
        let cpu = ticks.flatMap { current in lastTicks.flatMap { current.busyFraction(since: $0) } }
        lastTicks = ticks
        let snapshot = HardwareSnapshot(time: now, disk: disk, cpu: cpu, memory: SystemProbe.memory())
        save(accumulator.add(snapshot))
        if now.timeIntervalSince(lastPrune) > 86_400 { prune() }
    }

    /// Writes the partial window, for example before the app quits.
    func flush() {
        save(accumulator.flush().map { [$0] } ?? [])
    }

    private func save(_ new: [HistoryRecord]) {
        guard !new.isEmpty else { return }
        let ordered = records.last.map { last in new.allSatisfy { $0.time >= last.time } } ?? true
        records.append(contentsOf: new)
        // The clock can move backwards; analysis expects time order.
        if !ordered { records.sort { $0.time < $1.time } }
        do {
            try store.append(new)
        } catch {
            NSLog("Could not write hardware history: %@", error.localizedDescription)
        }
    }

    private func prune() {
        lastPrune = .now
        do {
            records = try store.prune()
        } catch {
            records = store.load()
            NSLog("Could not prune hardware history: %@", error.localizedDescription)
        }
    }
}
