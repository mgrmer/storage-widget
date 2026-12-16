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
    let layout: Layout
    var date: Date?
    var monochrome = false

    private var compact: Bool { layout == .small }
    private var ink: Color { monochrome ? .primary : .white }
    private var accent: Color { monochrome ? .primary : disk?.level.color ?? .gray }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Spacer(minLength: 4)
            if let disk {
                HStack(alignment: .firstTextBaseline, spacing: compact ? 4 : 7) {
                    Text(disk.freeText)
                        .font(.system(size: compact ? 38 : 50, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .tracking(-1.5)
                        .foregroundStyle(accent)
                        .minimumScaleFactor(0.48)
                    Text("GB free")
                        .font(.system(size: compact ? 12 : 17, weight: .medium, design: .rounded))
                        .foregroundStyle(ink.opacity(0.84))
                        .fixedSize()
                }
                Spacer(minLength: 6)
                UsageMeter(fraction: disk.usedFraction, color: accent, ink: ink)
                    .frame(height: compact ? 15 : 17)
                footer(disk)
                    .padding(.top, 8)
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
        .lineLimit(1)
        .foregroundStyle(ink)
        .padding(.horizontal, compact ? 15 : 19)
        .padding(.vertical, compact ? 15 : 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(disk?.summary ?? "Disk unavailable")
        .accessibilityValue(disk?.level.warning ?? "")
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "externaldrive.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(accent, ink.opacity(0.9))
            Text(disk?.name ?? "Startup Disk")
                .truncationMode(.middle)
            Spacer(minLength: 0)
            if layout == .floating {
                // Leave room for the panel's native menu button.
                Color.clear.frame(width: 24, height: 1)
            } else if layout == .medium, let date {
                Text(date, style: .time)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ink.opacity(0.65))
            }
        }
        .font(.system(size: compact ? 13 : 14, weight: .semibold))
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

private struct UsageMeter: View {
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
