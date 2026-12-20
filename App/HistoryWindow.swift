import AppKit
import SwiftUI

final class HistoryWindow: NSWindow {
    init(recorder: HistoryRecorder) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 900, height: 820),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable],
                   backing: .buffered, defer: false)
        title = "Hardware History"
        isReleasedWhenClosed = false
        contentMinSize = NSSize(width: 620, height: 520)
        contentViewController = NSHostingController(rootView: HistoryView(recorder: recorder))
        if !setFrameUsingName("HistoryWindow") { center() }
        setFrameAutosaveName("HistoryWindow")
    }
}

extension HistoryMachine {
    var color: Color { self == .mac ? .teal : .blue }
    var symbol: String { self == .mac ? "laptopcomputer" : "server.rack" }
}

struct HistoryView: View {
    let recorder: HistoryRecorder
    @AppStorage("historyScope") private var scope = HistoryScope.both

    var body: some View {
        let selection = recorder.hasVPS ? scope : .mac
        let now = Date.now
        let reports = selection.machines.map { machine in
            let history = recorder[machine]
            return MachineReport(machine: machine, analysis: HistoryAnalysis(
                records: history.records, pending: history.pending, now: now))
        }
        VStack(spacing: 0) {
            controls(selection)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            HStack(spacing: 14) {
                ForEach(reports) { report in
                    MachineHeader(report: report, connection: recorder.connection)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 12)
            Divider()
            ScrollView {
                HistoryCharts(reports: reports)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
            }
            .id(selection)
        }
        .frame(minWidth: 620, minHeight: 520)
    }

    private func controls(_ selection: HistoryScope) -> some View {
        let files = recorder.logURLs(for: selection)
        return HStack(spacing: 12) {
            Text("Last 7 days").font(.title2.weight(.semibold))
            Spacer()
            if recorder.hasVPS {
                Picker("Machines", selection: $scope) {
                    ForEach(HistoryScope.allCases, id: \.self) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 220)
                Spacer()
            }
            Button {
                NSWorkspace.shared.activateFileViewerSelecting(files)
            } label: {
                Label(selection == .both ? "Show Logs" : "Show Log", systemImage: "folder")
            }
            .disabled(files.isEmpty)
            .help("Reveal the selected machines’ saved CSV files in Finder")
        }
    }
}

struct MachineReport: Identifiable {
    let machine: HistoryMachine
    let analysis: HistoryAnalysis

    var id: HistoryMachine { machine }
    var latest: HistoryRecord? { analysis.records.last }
}

private struct MachineHeader: View {
    let report: MachineReport
    let connection: HistoryRecorder.Connection

    var body: some View {
        let machine = report.machine
        let latest = report.latest
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: machine.symbol).foregroundStyle(machine.color)
                Text(machine.rawValue).font(.headline)
                if machine == .vps, let status {
                    Text(status).font(.caption.weight(.medium))
                        .foregroundStyle(connection == .offline ? .orange : .secondary)
                }
                Spacer(minLength: 0)
                Text(lastUpdate).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            HStack(spacing: 6) {
                metric("Free disk", latest?.diskFree.map {
                    HistoryAnalysis.gbText(Double($0) / Double(DiskSpace.gigabyte))
                })
                metric("Memory used", latest?.memoryUsed.map {
                    HistoryAnalysis.gbText(HistoryAnalysis.binaryGB($0))
                })
                metric("CPU", latest?.cpuAverage.map(HistoryAnalysis.percentText))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(machine.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(machine.color.opacity(0.2)))
        .accessibilityElement(children: .combine)
    }

    private func metric(_ name: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(value ?? "–")
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .monospacedDigit()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var lastUpdate: String {
        guard let latest = report.latest else { return "No samples yet" }
        let date = latest.time.formatted(date: Calendar.current.isDateInToday(latest.time) ? .omitted : .abbreviated,
                                         time: .shortened)
        let count = report.analysis.savedCount
        guard count > 0 else { return "Last sample \(date)" }
        return "\(count.formatted()) saved · \(date)"
    }

    private var status: String? {
        switch connection {
        case .disabled: "Paused"
        case .offline: "Offline"
        case .connecting: "Connecting"
        case .online: nil
        }
    }
}
