import AppKit
import Charts
import SwiftUI

final class HistoryWindow: NSWindow {
    init(recorder: HistoryRecorder) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 780, height: 820),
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

struct HistoryView: View {
    let recorder: HistoryRecorder

    var body: some View {
        let analysis = HistoryAnalysis(records: recorder.records)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header(analysis)
                HStack(alignment: .top, spacing: 12) {
                    VerdictCard(title: "Disk", symbol: "internaldrive", verdict: analysis.disk)
                    VerdictCard(title: "Memory", symbol: "memorychip", verdict: analysis.memory)
                    VerdictCard(title: "CPU", symbol: "cpu", verdict: analysis.cpu)
                }
                if analysis.hours.isEmpty {
                    emptyState
                } else {
                    DiskChart(analysis: analysis)
                    MemoryChart(analysis: analysis)
                    CPUChart(analysis: analysis)
                }
            }
            .padding(24)
        }
        .frame(minWidth: 620, minHeight: 520)
    }

    private func header(_ analysis: HistoryAnalysis) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Last 7 days").font(.title2.weight(.semibold))
                Text(coverageText(analysis))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Show Log in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([recorder.fileURL])
            }
            .disabled(recorder.records.isEmpty)
        }
    }

    private func coverageText(_ analysis: HistoryAnalysis) -> String {
        guard let last = analysis.records.last else { return "No readings yet" }
        let days = analysis.coverage / 86_400
        let amount = days >= 1
            ? days.formatted(.number.precision(.fractionLength(0...1))) + (days < 1.05 ? " day" : " days")
            : "\(Int((analysis.coverage / 3600).rounded(.down))) h \(Int(analysis.coverage / 60) % 60) min"
        return "\(amount) of readings · last at \(last.time.formatted(date: .omitted, time: .shortened))"
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Collecting the first readings", systemImage: "clock")
                .font(.headline)
            Text("Disk Space saves a summary every 5 minutes while it runs. Turn on Open at Login "
                 + "so the history covers the whole week, including days you don't open the app.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: Verdicts

private extension Verdict.Status {
    var color: Color {
        switch self {
        case .collecting: .secondary
        case .good: DiskSpace.Level.normal.color
        case .watch: DiskSpace.Level.low.color
        case .act: DiskSpace.Level.critical.color
        }
    }

    var symbol: String {
        switch self {
        case .collecting: "hourglass"
        case .good: "checkmark.circle.fill"
        case .watch: "exclamationmark.circle.fill"
        case .act: "exclamationmark.triangle.fill"
        }
    }

    var label: String {
        switch self {
        case .collecting: "Collecting"
        case .good: "Plenty of room"
        case .watch: "Keep an eye on it"
        case .act: "Act soon"
        }
    }
}

private struct VerdictCard: View {
    let title: String
    let symbol: String
    let verdict: Verdict

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(title, systemImage: symbol).font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                Label(verdict.status.label, systemImage: verdict.status.symbol)
                    .font(.caption.weight(.semibold))
                    .labelStyle(StatusLabelStyle(color: verdict.status.color))
            }
            Text(verdict.headline)
                .font(.title3.weight(.semibold))
            Text(verdict.detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10)
                .fill(verdict.status.color)
                .frame(width: 4)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Colors only the icon; the text stays in the secondary ink.
private struct StatusLabelStyle: LabelStyle {
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.foregroundStyle(color)
            configuration.title.foregroundStyle(.secondary)
        }
        .lineLimit(1)
    }
}

// MARK: Charts

private let seriesBlue = Color.blue
private let seriesOrange = Color.orange

private struct ChartSection<Content: View>: View {
    let title: String
    let subtitle: String
    var legend: [LegendItem] = []
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                if !legend.isEmpty { Legend(items: legend) }
            }
            content.frame(height: 180)
        }
    }
}

/// Snaps a hovered date to the nearest hourly bucket.
private func nearest(_ date: Date?, in hours: [HourBucket]) -> HourBucket? {
    guard let date else { return nil }
    return hours.min { abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date)) }
}

private func tooltip(_ time: Date, _ lines: [String]) -> some View {
    VStack(alignment: .leading, spacing: 2) {
        Text(time.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
            .font(.caption.weight(.semibold))
        ForEach(lines, id: \.self) { Text($0).font(.caption).monospacedDigit() }
    }
    .padding(8)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
}

private func gb(_ value: Double?) -> String {
    value.map { HistoryAnalysis.gbText($0) } ?? "–"
}

private func percent(_ value: Double?) -> String {
    value.map { HistoryAnalysis.percentText($0) } ?? "–"
}

private struct DiskChart: View {
    let analysis: HistoryAnalysis
    @State private var selection: Date?

    var body: some View {
        let hours = analysis.hours.filter { $0.diskFreeGB != nil }
        let selected = nearest(selection, in: hours)
        let horizon = analysis.now.addingTimeInterval(HistoryAnalysis.window)

        ChartSection(title: "Free disk space",
                     subtitle: "Hourly average in GB. The dashed line projects this week's trend 7 days ahead.") {
            Chart {
                ForEach(hours) { hour in
                    LineMark(x: .value("Time", hour.time), y: .value("Free", hour.diskFreeGB ?? 0),
                             series: .value("Segment", "history \(hour.segment)"))
                        .foregroundStyle(seriesBlue)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                }
                if let forecast = analysis.forecast {
                    ForEach(forecast.line(until: horizon), id: \.date) { point in
                        LineMark(x: .value("Time", point.date),
                                 y: .value("Free", point.free / Double(DiskSpace.gigabyte)),
                                 series: .value("Segment", "forecast"))
                            .foregroundStyle(seriesBlue.opacity(0.7))
                            .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
                    }
                }
                RuleMark(y: .value("Low", 20))
                    .foregroundStyle(DiskSpace.Level.low.color.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("Low · 20 GB").font(.caption2).foregroundStyle(.secondary)
                    }
                RuleMark(y: .value("Almost full", 10))
                    .foregroundStyle(DiskSpace.Level.critical.color.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    .annotation(position: .bottom, alignment: .leading) {
                        Text("Almost full · 10 GB").font(.caption2).foregroundStyle(.secondary)
                    }
                RuleMark(x: .value("Now", analysis.now))
                    .foregroundStyle(Color.secondary.opacity(0.5))
                    .annotation(position: .trailing, alignment: .top, spacing: 4) {
                        Text("Now").font(.caption2).foregroundStyle(.secondary)
                    }
                if let selected {
                    RuleMark(x: .value("Selected", selected.time))
                        .foregroundStyle(Color.secondary)
                        .annotation(position: .top, overflowResolution: .init(x: .fit, y: .disabled)) {
                            tooltip(selected.time, ["\(gb(selected.diskFreeGB)) free"])
                        }
                }
            }
            .chartXScale(domain: analysis.chartStart...horizon)
            .chartYScale(domain: 0...yMax(hours, horizon: horizon))
            .chartXSelection(value: $selection)
            .dailyAxis()
        }
    }

    private func yMax(_ hours: [HourBucket], horizon: Date) -> Double {
        let projected = analysis.forecast?.line(until: horizon).map { $0.free / Double(DiskSpace.gigabyte) } ?? []
        let peak = (hours.compactMap(\.diskFreeGB) + projected).max() ?? 0
        return max(30, peak * 1.15)
    }
}

private struct MemoryChart: View {
    let analysis: HistoryAnalysis
    @State private var selection: Date?

    var body: some View {
        let hours = analysis.hours.filter { $0.memoryGB != nil }
        let selected = nearest(selection, in: hours)
        let total = analysis.records.last(where: { $0.memoryTotal != nil })?.memoryTotal
            .map(HistoryAnalysis.binaryGB)
        let hasPressure = hours.contains { ($0.pressure ?? .normal) > .normal }

        ChartSection(title: "Memory",
                     subtitle: "Hourly average and peak memory in use, plus swap, in GB."
                        + (hasPressure ? " Shaded hours had elevated memory pressure." : ""),
                     legend: [.init("In use", seriesBlue), .init("Peak", seriesBlue.opacity(0.55), dashed: true),
                              .init("Swap", seriesOrange)]) {
            Chart {
                ForEach(hours) { hour in
                    if let pressure = hour.pressure, pressure > .normal {
                        RectangleMark(xStart: .value("Time", hour.time),
                                      xEnd: .value("Time", min(analysis.now, hour.time.addingTimeInterval(3600))))
                            .foregroundStyle((pressure == .critical ? DiskSpace.Level.critical : .low)
                                .color.opacity(0.16))
                    }
                }
                ForEach(hours) { hour in
                    AreaMark(x: .value("Time", hour.time), y: .value("GB", hour.memoryGB ?? 0),
                             series: .value("Series", "Average \(hour.segment)"))
                        .foregroundStyle(seriesBlue.opacity(0.22))
                    LineMark(x: .value("Time", hour.time), y: .value("GB", hour.memoryGB ?? 0),
                             series: .value("Series", "Average \(hour.segment)"))
                        .foregroundStyle(seriesBlue)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    LineMark(x: .value("Time", hour.time), y: .value("GB", hour.memoryPeakGB ?? 0),
                             series: .value("Series", "Peak \(hour.segment)"))
                        .foregroundStyle(seriesBlue.opacity(0.55))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    if let swap = hour.swapGB {
                        LineMark(x: .value("Time", hour.time), y: .value("GB", swap),
                                 series: .value("Series", "Swap \(hour.segment)"))
                            .foregroundStyle(seriesOrange)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                    }
                }
                if let total {
                    RuleMark(y: .value("Installed", total))
                        .foregroundStyle(Color.secondary.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                        .annotation(position: .top, alignment: .leading) {
                            Text("Installed · \(HistoryAnalysis.gbText(total, digits: 0))")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                }
                if let selected {
                    RuleMark(x: .value("Selected", selected.time))
                        .foregroundStyle(Color.secondary)
                        .annotation(position: .top, overflowResolution: .init(x: .fit, y: .disabled)) {
                            tooltip(selected.time, [
                                "Average \(gb(selected.memoryGB))",
                                "Peak \(gb(selected.memoryPeakGB))",
                                "Swap \(gb(selected.swapGB))",
                            ])
                        }
                }
            }
            .chartXScale(domain: analysis.chartStart...analysis.now)
            .chartXSelection(value: $selection)
            .dailyAxis()
            .chartLegend(.hidden)
        }
    }
}

private struct CPUChart: View {
    let analysis: HistoryAnalysis
    @State private var selection: Date?

    var body: some View {
        let hours = analysis.hours.filter { $0.cpuAverage != nil }
        let selected = nearest(selection, in: hours)

        ChartSection(title: "CPU",
                     subtitle: "Share of all cores in use: hourly average and busiest minute.",
                     legend: [.init("Average", seriesBlue),
                              .init("Busiest minute", seriesBlue.opacity(0.55), dashed: true)]) {
            Chart {
                ForEach(hours) { hour in
                    AreaMark(x: .value("Time", hour.time), y: .value("Load", hour.cpuAverage ?? 0),
                             series: .value("Series", "Average \(hour.segment)"))
                        .foregroundStyle(seriesBlue.opacity(0.22))
                    LineMark(x: .value("Time", hour.time), y: .value("Load", hour.cpuAverage ?? 0),
                             series: .value("Series", "Average \(hour.segment)"))
                        .foregroundStyle(seriesBlue)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    LineMark(x: .value("Time", hour.time), y: .value("Load", hour.cpuPeak ?? 0),
                             series: .value("Series", "Peak \(hour.segment)"))
                        .foregroundStyle(seriesBlue.opacity(0.55))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 2]))
                }
                RuleMark(y: .value("Busy", 0.8))
                    .foregroundStyle(DiskSpace.Level.low.color.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("Busy · 80%").font(.caption2).foregroundStyle(.secondary)
                    }
                if let selected {
                    RuleMark(x: .value("Selected", selected.time))
                        .foregroundStyle(Color.secondary)
                        .annotation(position: .top, overflowResolution: .init(x: .fit, y: .disabled)) {
                            tooltip(selected.time, [
                                "Average \(percent(selected.cpuAverage))",
                                "Busiest minute \(percent(selected.cpuPeak))",
                            ])
                        }
                }
            }
            .chartXScale(domain: analysis.chartStart...analysis.now)
            .chartYScale(domain: 0...1)
            .chartYAxis {
                AxisMarks(values: [0, 0.25, 0.5, 0.75, 1]) { value in
                    AxisGridLine()
                    AxisValueLabel { Text(percent(value.as(Double.self))) }
                }
            }
            .chartXSelection(value: $selection)
            .dailyAxis()
            .chartLegend(.hidden)
        }
    }
}

private extension View {
    func dailyAxis() -> some View {
        chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisGridLine()
                AxisTick()
                AxisValueLabel(format: .dateTime.weekday(.abbreviated).day())
            }
        }
    }
}

private struct LegendItem {
    let name: String
    let color: Color
    let dashed: Bool

    init(_ name: String, _ color: Color, dashed: Bool = false) {
        self.name = name
        self.color = color
        self.dashed = dashed
    }
}

private struct Legend: View {
    let items: [LegendItem]

    var body: some View {
        HStack(spacing: 10) {
            ForEach(items, id: \.name) { item in
                HStack(spacing: 4) {
                    Canvas { context, size in
                        var path = Path()
                        path.move(to: CGPoint(x: 0, y: size.height / 2))
                        path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                        context.stroke(path, with: .color(item.color),
                                       style: StrokeStyle(lineWidth: 2, dash: item.dashed ? [3, 2] : []))
                    }
                    .frame(width: 14, height: 6)
                    Text(item.name).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }
}
