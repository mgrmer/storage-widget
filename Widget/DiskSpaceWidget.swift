import SwiftUI
import WidgetKit

private struct DiskEntry: TimelineEntry {
    let date: Date
    let disk: DiskSpace?
    let load: SystemLoad
    var vps: VPSStatus = .disabled

    static func sample() async -> DiskEntry {
        var previousCPU = CPUTicks.read()
        try? await Task.sleep(for: .seconds(1))
        let load = SystemLoad.read(previousCPU: &previousCPU)
        return DiskEntry(date: .now, disk: .read(), load: load, vps: VPSSnapshot.read())
    }
}

private struct DiskProvider: TimelineProvider {
    func placeholder(in context: Context) -> DiskEntry {
        DiskEntry(date: .now, disk: DiskSpace(
            name: "Macintosh HD", freeBytes: 82_700_000_000, totalBytes: 500_000_000_000
        ), load: SystemLoad(cpu: 0.18, memory: 0.62))
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (DiskEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
        } else {
            Task { completion(await DiskEntry.sample()) }
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<DiskEntry>) -> Void) {
        Task {
            let entry = await DiskEntry.sample()
            let delay: TimeInterval = entry.disk?.level == .normal ? 15 * 60 : 5 * 60
            completion(Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(delay))))
        }
    }
}

private struct DiskWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    let entry: DiskEntry

    var body: some View {
        let layout: DiskCard.Layout = family == .systemSmall ? .small : .medium
        let monochrome = mode != .fullColor
        VStack(spacing: 5) {
            DiskCard(disk: entry.disk, load: entry.load, layout: layout,
                     monochrome: monochrome, vps: entry.vps)
            HStack(spacing: 4) {
                Text(entry.date, style: .time)
                    .font(.system(size: layout == .small ? 10 : 12, weight: .medium))
                    .foregroundStyle((monochrome ? Color.primary : .white).opacity(0.7))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Link(destination: WidgetDestination.history.url) {
                    HistoryLabel(layout: layout, monochrome: monochrome)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, layout == .small ? 12 : 16)
            .padding(.bottom, layout == .small ? 8 : 10)
        }
        .containerBackground(for: .widget) { DiskBackground(level: entry.disk?.level) }
        .widgetURL(WidgetDestination.panel.url)
    }
}

@main
struct DiskSpaceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DiskSpace", provider: DiskProvider()) { entry in
            DiskWidgetView(entry: entry)
        }
        .configurationDisplayName("Disk Space")
        .description("See disk, CPU and RAM usage on your Mac and optional Linux VPS. Click History for seven days of Mac readings.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}
