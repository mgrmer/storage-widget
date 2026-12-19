import Foundation

/// Keeps history as a CSV file that you can also open in Numbers or a spreadsheet.
struct HistoryStore: Sendable {
    /// Charts show a week; a month of records leaves room for comparisons and costs about 1 MB.
    static let retention: TimeInterval = 30 * 24 * 60 * 60

    let url: URL

    static var standard: HistoryStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return HistoryStore(url: base.appending(path: "Disk Space/history.csv"))
    }

    func load() -> [HistoryRecord] {
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else {
            return []
        }
        return text.split(whereSeparator: \.isNewline)
            .compactMap(HistoryRecord.init(csvLine:))
            .sorted { $0.time < $1.time }
    }

    func append(_ records: [HistoryRecord]) throws {
        guard !records.isEmpty else { return }
        let lines = records.map { $0.csvLine + "\n" }.joined()
        guard FileManager.default.fileExists(atPath: url.path) else {
            try write(header: true, lines)
            return
        }
        // Any other failure to open must not fall through to a rewrite, or the log would be lost.
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        let end = try handle.seekToEnd()
        var prefix = ""
        if end > 0 {
            // A crash or hand edit can leave the last line unterminated; don't glue a record onto it.
            try handle.seek(toOffset: end - 1)
            if try handle.read(upToCount: 1) != Data("\n".utf8) { prefix = "\n" }
            try handle.seekToEnd()
        }
        try handle.write(contentsOf: Data((prefix + lines).utf8))
    }

    /// Rewrites the file without records older than the retention period and returns what is left.
    func prune(now: Date = .now) throws -> [HistoryRecord] {
        let all = load()
        let kept = all.filter { now.timeIntervalSince($0.time) <= Self.retention }
        if kept.count != all.count {
            try write(header: true, kept.map { $0.csvLine + "\n" }.joined())
        }
        return kept
    }

    private func write(header: Bool, _ lines: String) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let text = (header ? HistoryRecord.csvHeader + "\n" : "") + lines
        try Data(text.utf8).write(to: url, options: .atomic)
    }
}
