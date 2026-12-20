import Charts
import SwiftUI

struct HistoryCharts: View {
    let reports: [MachineReport]

    var body: some View {
        // Keep corresponding metrics aligned even if one machine has a longer verdict.
        VStack(alignment: .leading, spacing: 16) {
            row { DiskChart(report: $0, compact: reports.count > 1,
                            showForecastRange: reports.contains { $0.analysis.forecast != nil }) }
            row { MemoryChart(report: $0, compact: reports.count > 1) }
            row { CPUChart(report: $0, compact: reports.count > 1) }
        }
    }

    private func row<Content: View>(@ViewBuilder _ content: @escaping (MachineReport) -> Content) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(reports) { report in
                content(report)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private extension Verdict.Status {
    var color: Color {
        switch self {
        case .collecting: .secondary
        case .good: .green
        case .watch: .orange
        case .act: .red
        }
    }

    var symbol: String {
        switch self {
        case .collecting: "clock"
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

private struct ChartSection<Content: View>: View {
    let machine: HistoryMachine
    let title: String
    let verdict: Verdict
    let compact: Bool
    let empty: Bool
    let legend: [LegendItem]
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.headline)
                    .accessibilityLabel("\(machine.rawValue), \(title)")
                Spacer(minLength: 4)
                Label(verdict.status.label, systemImage: verdict.status.symbol)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary, verdict.status.color)
            }
            if empty {
                Label("Waiting for \(machine.rawValue) readings", systemImage: "clock")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: compact ? 140 : 190)
            } else {
                Legend(items: legend)
                content.frame(height: compact ? 130 : 180)
                VStack(alignment: .leading, spacing: 3) {
                    if verdict.status != .collecting {
                        Text(verdict.headline).font(.subheadline.weight(.semibold))
                    }
                    Text(verdict.detail).font(.callout).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// A one-hour segment still needs a visible mark even when there is no line to draw.
private func endpoints(_ hours: [HourBucket]) -> [HourBucket] {
    hours.indices.compactMap { index in
        let hour = hours[index]
        return index == hours.count - 1 || hours[index + 1].segment != hour.segment ? hour : nil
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
    let report: MachineReport
    let compact: Bool
    let showForecastRange: Bool
    private var analysis: HistoryAnalysis { report.analysis }
    private var color: Color { report.machine.color }
    @State private var selection: Date?

    var body: some View {
        let hours = analysis.hours.filter { $0.diskFreeGB != nil }
        let selected = nearest(selection, in: hours)
        let horizon = showForecastRange ? analysis.now.addingTimeInterval(HistoryAnalysis.window) : analysis.now
        let upperBound = yMax(hours, horizon: horizon)

        let legend = [LegendItem("Hourly average", color)] + (analysis.forecast == nil ? [] : [
            LegendItem("7-day forecast", color.opacity(0.7), dashed: true)
        ])
        ChartSection(machine: report.machine, title: "Free disk space", verdict: analysis.disk,
                     compact: compact, empty: hours.isEmpty, legend: legend) {
            Chart {
                ForEach(hours) { hour in
                    LineMark(x: .value("Time", hour.time), y: .value("Free", hour.diskFreeGB ?? 0),
                             series: .value("Segment", "history \(hour.segment)"))
                        .foregroundStyle(color)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                }
                ForEach(endpoints(hours)) { hour in
                    PointMark(x: .value("Time", hour.time), y: .value("Free", hour.diskFreeGB ?? 0))
                        .symbolSize(28)
                        .foregroundStyle(color)
                }
                if let forecast = analysis.forecast {
                    ForEach(forecast.line(until: horizon), id: \.date) { point in
                        LineMark(x: .value("Time", point.date),
                                 y: .value("Free", point.free / Double(DiskSpace.gigabyte)),
                                 series: .value("Segment", "forecast"))
                            .foregroundStyle(color.opacity(0.7))
                            .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
                    }
                }
                RuleMark(y: .value("Low", 20))
                    .foregroundStyle(DiskSpace.Level.low.color.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    .annotation(position: .top, alignment: .leading) {
                        Text(upperBound > 50 ? "Low 20 GB · Almost full 10 GB" : "Low · 20 GB")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                RuleMark(y: .value("Almost full", 10))
                    .foregroundStyle(DiskSpace.Level.critical.color.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    .annotation(position: .top, alignment: .leading) {
                        if upperBound <= 50 {
                            Text("Almost full · 10 GB").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                if showForecastRange {
                    RuleMark(x: .value("Now", analysis.now))
                        .foregroundStyle(Color.secondary.opacity(0.5))
                        .annotation(position: .trailing, alignment: .top, spacing: 4) {
                            Text("Now").font(.caption2).foregroundStyle(.secondary)
                        }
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
            .chartYScale(domain: 0...upperBound)
            .chartYAxis { numericAxis }
            .chartXSelection(value: $selection)
            .dailyAxis(stride: (compact ? 2 : 1) * (showForecastRange ? 2 : 1))
        }
    }

    private func yMax(_ hours: [HourBucket], horizon: Date) -> Double {
        let projected = analysis.forecast?.line(until: horizon).map { $0.free / Double(DiskSpace.gigabyte) } ?? []
        let peak = (hours.compactMap(\.diskFreeGB) + projected).max() ?? 0
        return max(30, peak * 1.15)
    }
}

private struct MemoryChart: View {
    let report: MachineReport
    let compact: Bool
    private var analysis: HistoryAnalysis { report.analysis }
    private var color: Color { report.machine.color }
    @State private var selection: Date?

    var body: some View {
        let hours = analysis.hours.filter { $0.memoryGB != nil }
        let selected = nearest(selection, in: hours)
        let total = analysis.records.last(where: { $0.memoryTotal != nil })?.memoryTotal
            .map(HistoryAnalysis.binaryGB)
        let highest = hours.reduce(total ?? 0) { max($0, $1.swapGB ?? 0, $1.memoryPeakGB ?? 0, $1.memoryGB ?? 0) }
        let hasPressure = hours.contains { ($0.pressure ?? .normal) > .normal }

        let hasSwap = hours.contains { $0.swapGB != nil }
        let legend = [LegendItem("In use", color), LegendItem("Peak", color.opacity(0.65), dashed: true)]
            + (hasSwap ? [LegendItem("Swap", .orange)] : [])
            + (hasPressure ? [LegendItem("Pressure", .red.opacity(0.5))] : [])
        ChartSection(machine: report.machine, title: "Memory", verdict: analysis.memory,
                     compact: compact, empty: hours.isEmpty, legend: legend) {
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
                        .foregroundStyle(color.opacity(0.22))
                    LineMark(x: .value("Time", hour.time), y: .value("GB", hour.memoryGB ?? 0),
                             series: .value("Series", "Average \(hour.segment)"))
                        .foregroundStyle(color)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    LineMark(x: .value("Time", hour.time), y: .value("GB", hour.memoryPeakGB ?? 0),
                             series: .value("Series", "Peak \(hour.segment)"))
                        .foregroundStyle(color.opacity(0.65))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    if let swap = hour.swapGB {
                        LineMark(x: .value("Time", hour.time), y: .value("GB", swap),
                                 series: .value("Series", "Swap \(hour.segment)"))
                            .foregroundStyle(.orange)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                    }
                }
                ForEach(endpoints(hours)) { hour in
                    PointMark(x: .value("Time", hour.time), y: .value("GB", hour.memoryGB ?? 0))
                        .symbolSize(28)
                        .foregroundStyle(color)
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
                            ] + (hasSwap ? ["Swap \(gb(selected.swapGB))"] : []))
                        }
                }
            }
            .chartXScale(domain: analysis.chartStart...analysis.now)
            .chartYScale(domain: 0...max(1, highest * 1.12))
            .chartYAxis { numericAxis }
            .chartXSelection(value: $selection)
            .dailyAxis(stride: compact ? 2 : 1)
            .chartLegend(.hidden)
        }
    }
}

private struct CPUChart: View {
    let report: MachineReport
    let compact: Bool
    private var analysis: HistoryAnalysis { report.analysis }
    private var color: Color { report.machine.color }
    @State private var selection: Date?

    var body: some View {
        let hours = analysis.hours.filter { $0.cpuAverage != nil }
        let selected = nearest(selection, in: hours)

        ChartSection(machine: report.machine, title: "CPU", verdict: analysis.cpu,
                     compact: compact, empty: hours.isEmpty,
                     legend: [.init("Hourly average", color), .init("Peak", color.opacity(0.65), dashed: true)]) {
            Chart {
                ForEach(hours) { hour in
                    AreaMark(x: .value("Time", hour.time), y: .value("Load", hour.cpuAverage ?? 0),
                             series: .value("Series", "Average \(hour.segment)"))
                        .foregroundStyle(color.opacity(0.22))
                    LineMark(x: .value("Time", hour.time), y: .value("Load", hour.cpuAverage ?? 0),
                             series: .value("Series", "Average \(hour.segment)"))
                        .foregroundStyle(color)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    LineMark(x: .value("Time", hour.time), y: .value("Load", hour.cpuPeak ?? 0),
                             series: .value("Series", "Peak \(hour.segment)"))
                        .foregroundStyle(color.opacity(0.65))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 2]))
                }
                ForEach(endpoints(hours)) { hour in
                    PointMark(x: .value("Time", hour.time), y: .value("Load", hour.cpuAverage ?? 0))
                        .symbolSize(28)
                        .foregroundStyle(color)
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
                                "Peak \(percent(selected.cpuPeak))",
                            ])
                        }
                }
            }
            .chartXScale(domain: analysis.chartStart...analysis.now)
            .chartYScale(domain: 0...1)
            .chartYAxis {
                AxisMarks(values: [0, 0.25, 0.5, 0.75, 1]) { value in
                    AxisGridLine()
                    AxisValueLabel(anchor: .leading) { Text(percent(value.as(Double.self))) }
                }
            }
            .chartXSelection(value: $selection)
            .dailyAxis(stride: compact ? 2 : 1)
            .chartLegend(.hidden)
        }
    }
}

private var numericAxis: some AxisContent {
    AxisMarks(values: .automatic(desiredCount: 4)) {
        AxisGridLine()
        AxisValueLabel(anchor: .leading)
    }
}

private extension View {
    func dailyAxis(stride: Int) -> some View {
        chartXAxis {
            AxisMarks(values: .stride(by: .day, count: stride)) { _ in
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
        HStack(spacing: 8) {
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
                    Text(item.name).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
    }
}
