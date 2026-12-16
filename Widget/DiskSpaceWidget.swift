import SwiftUI
import WidgetKit

private struct DiskEntry: TimelineEntry {
    let date: Date
    let disk: DiskSpace?
}

private struct DiskProvider: TimelineProvider {
    func placeholder(in context: Context) -> DiskEntry {
        DiskEntry(date: .now, disk: DiskSpace(
            name: "Macintosh HD", freeBytes: 82_700_000_000, totalBytes: 500_000_000_000
        ))
    }

    func getSnapshot(in context: Context, completion: @escaping (DiskEntry) -> Void) {
        completion(DiskEntry(date: .now, disk: .read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DiskEntry>) -> Void) {
        let entry = DiskEntry(date: .now, disk: .read())
        let delay: TimeInterval = entry.disk?.level == .normal ? 15 * 60 : 5 * 60
        completion(Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(delay))))
    }
}

private struct DiskWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    let entry: DiskEntry

    var body: some View {
        DiskCard(
            disk: entry.disk,
            layout: family == .systemSmall ? .small : .medium,
            date: entry.date,
            monochrome: mode != .fullColor
        )
        .containerBackground(for: .widget) { DiskBackground(level: entry.disk?.level) }
        .widgetURL(URL(string: "diskspace-widget://show"))
    }
}

@main
struct DiskSpaceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DiskSpace", provider: DiskProvider()) { entry in
            DiskWidgetView(entry: entry)
        }
        .configurationDisplayName("Disk Space")
        .description("See free space on your startup disk and warnings below 20 GB and 10 GB.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}
