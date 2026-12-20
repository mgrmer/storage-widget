import SwiftUI

extension DiskSpace.Level {
    var color: Color {
        switch self {
        case .normal: Color(red: 0.39, green: 0.94, blue: 0.79)
        case .low: Color(red: 1.00, green: 0.73, blue: 0.24)
        case .critical: Color(red: 1.00, green: 0.38, blue: 0.38)
        }
    }

    var warning: String? {
        switch self {
        case .normal: nil
        case .low: "Low space"
        case .critical: "Almost full"
        }
    }
}

struct DiskBackground: View {
    let level: DiskSpace.Level?

    var body: some View {
        LinearGradient(
            colors: [Color(white: 0.135), Color(white: 0.075)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
        .overlay {
            RadialGradient(
                colors: [(level?.color ?? .white).opacity(0.13), .clear],
                center: .topTrailing, startRadius: 0, endRadius: 200
            )
        }
    }
}

struct DiskCard: View {
    enum Layout { case floating, small, medium }

    let disk: DiskSpace?
    let load: SystemLoad
    let layout: Layout
    var monochrome = false
    var vps: VPSStatus = .disabled

    private var compact: Bool { layout == .small }
    private var ink: Color { monochrome ? .primary : .white }
    private var accent: Color { monochrome ? .primary : disk?.level.color ?? .gray }

    var body: some View {
        if vps.enabled {
            ComparisonCard(disk: disk, load: load, vps: vps, layout: layout,
                           ink: ink, accent: accent, monochrome: monochrome)
        } else {
            localCard
        }
    }

    private var localCard: some View {
        VStack(alignment: .leading, spacing: compact ? 3 : 6) {
            header
            if layout == .medium {
                HStack(spacing: 16) {
                    diskDetails
                    rule.frame(width: 1)
                    VStack(alignment: .leading, spacing: 8) {
                        metric("CPU", image: "cpu", value: load.cpuText)
                        metric("RAM", image: "memorychip", value: load.memoryText)
                    }
                    .frame(width: 72)
                }
            } else {
                diskDetails
                rule.frame(height: 1).padding(.vertical, compact ? 1 : 2)
                HStack(spacing: compact ? 3 : 6) {
                    metric("CPU", image: "cpu", value: load.cpuText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    metric("RAM", image: "memorychip", value: load.memoryText)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .lineLimit(1)
        .foregroundStyle(ink)
        .padding(.horizontal, compact ? 13 : 19)
        .padding(.top, compact ? 10 : 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(disk?.summary ?? "Disk unavailable")
        .accessibilityValue([disk?.level.warning, load.summary]
            .compactMap { $0 }.joined(separator: ", "))
    }

    private var rule: some View {
        Rectangle().fill(ink.opacity(0.16))
    }

    @ViewBuilder private func metric(_ label: String, image: String, value: String) -> some View {
        let title = HStack(spacing: 4) {
            if !compact { Image(systemName: image) }
            Text(label)
        }
        .font(.system(size: compact ? 11 : 12, weight: .semibold))
        .foregroundStyle(ink.opacity(0.74))
        .fixedSize()
        let number = Text(value)
            .font(.system(size: layout == .medium ? 23 : compact ? 13 : 16,
                          weight: .semibold, design: .rounded))
            .monospacedDigit()
            .minimumScaleFactor(0.65)

        if layout == .medium {
            VStack(alignment: .leading, spacing: 1) {
                title
                number
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: compact ? 3 : 5) {
                title
                number
            }
        }
    }

    private var diskDetails: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)
            if let disk {
                HStack(alignment: .firstTextBaseline, spacing: compact ? 4 : 7) {
                    Text(disk.freeText)
                        .font(.system(size: compact ? 30 : 44, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .tracking(-1.5)
                        .foregroundStyle(accent)
                        .minimumScaleFactor(0.48)
                    Text("GB free")
                        .font(.system(size: compact ? 12 : 17, weight: .medium, design: .rounded))
                        .foregroundStyle(ink.opacity(0.84))
                        .fixedSize()
                }
                Spacer(minLength: compact ? 3 : 5)
                UsageMeter(fraction: disk.usedFraction, color: accent, ink: ink)
                    .frame(height: compact ? 10 : 16)
                footer(disk)
                    .padding(.top, compact ? 4 : 7)
            } else {
                Label("Disk unavailable", systemImage: "questionmark.circle")
                    .font(.headline)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 5)
                Text("Will retry automatically")
                    .font(.caption)
                    .foregroundStyle(ink.opacity(0.75))
                    .minimumScaleFactor(0.75)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "externaldrive.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(accent, ink.opacity(0.9))
            ViewThatFits(in: .horizontal) {
                Text(disk?.name ?? "Startup Disk")
                Text(compact ? "Disk" : "Startup Disk")
            }
            Spacer(minLength: 0)
            if layout == .floating {
                // Leave room for the panel's native menu button.
                Color.clear.frame(width: 24, height: 1)
            }
        }
        .font(.system(size: compact ? 12 : 14, weight: .semibold))
    }

    private func footer(_ disk: DiskSpace) -> some View {
        HStack(spacing: 4) {
            if let warning = disk.level.warning {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(warning)
                }
                .fontWeight(.semibold)
                .foregroundStyle(accent)
            } else {
                Text(disk.usedText)
            }
            Spacer(minLength: 0)
            if disk.level.warning == nil {
                Text(compact ? disk.totalText : "\(disk.totalText) total")
            } else if !compact {
                Text(disk.usedText)
            }
        }
        .font(.system(size: compact ? 11 : 12, weight: .medium))
        .foregroundStyle(ink.opacity(0.76))
        .minimumScaleFactor(0.8)
    }
}

struct UsageMeter: View {
    let fraction: Double
    let color: Color
    let ink: Color

    var body: some View {
        GeometryReader { proxy in
            let count = max(1, Int(proxy.size.width / 5))
            let marks = HStack(spacing: 2) {
                ForEach(0..<count, id: \.self) { _ in
                    Capsule()
                }
            }
            marks.foregroundStyle(ink.opacity(0.18))
                .overlay(alignment: .leading) {
                    LinearGradient(
                        colors: [color.opacity(0.58), color],
                        startPoint: .leading, endPoint: .trailing
                    )
                    .frame(width: proxy.size.width * fraction)
                    .mask(alignment: .leading) { marks.frame(width: proxy.size.width) }
                }
        }
    }
}

struct HistoryLabel: View {
    let layout: DiskCard.Layout
    var monochrome = false

    var body: some View {
        let ink: Color = monochrome ? .primary : .white
        HStack(spacing: 4) {
            Image(systemName: "chart.xyaxis.line")
            Text("History")
        }
        .font(.system(size: layout == .small ? 11 : 12, weight: .semibold))
        .foregroundStyle(ink.opacity(0.92))
        .padding(.horizontal, 9)
        .frame(maxWidth: layout == .floating ? .infinity : nil)
        .frame(height: layout == .floating ? 26 : 22)
        .background(ink.opacity(0.11), in: Capsule())
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("History")
        .accessibilityHint("Show seven days of Mac disk, memory and CPU usage")
    }
}
