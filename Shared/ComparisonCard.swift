import SwiftUI

struct ComparisonCard: View {
    let disk: DiskSpace?
    let load: SystemLoad
    let vps: VPSStatus
    let layout: DiskCard.Layout
    let date: Date?
    let ink: Color
    let accent: Color
    let monochrome: Bool

    private var compact: Bool { layout == .small }
    private var serverColor: Color { monochrome ? ink : Color(red: 0.53, green: 0.79, blue: 1) }
    private var separator: some View { Rectangle().fill(ink.opacity(0.16)) }

    var body: some View {
        let columns = compact ? AnyLayout(VStackLayout(spacing: 7)) : AnyLayout(HStackLayout(spacing: 13))
        columns {
            machine(remote: false, disk: disk, load: load, color: accent)
            if compact { separator.frame(height: 1) } else { separator.frame(width: 1) }
            if case let .online(reading) = vps {
                machine(remote: true, disk: reading.disk, load: reading.load, color: serverColor)
            } else {
                machine(remote: true, disk: nil, load: nil, color: ink.opacity(0.65))
            }
        }
        .lineLimit(1)
        .foregroundStyle(ink)
        .monospacedDigit()
        .padding(.horizontal, compact ? 12 : 16)
        .padding(.vertical, compact ? 11 : 14)
    }

    private func machine(remote: Bool, disk: DiskSpace?, load: SystemLoad?, color: Color) -> some View {
        let warning = remote ? nil : disk?.level.warning
        let icon = remote ? "server.rack" : "laptopcomputer"
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: warning == nil ? icon : "exclamationmark.triangle.fill")
                    .foregroundStyle(color)
                Text(remote ? "VPS" : "Mac")
                Spacer(minLength: 0)
                if compact, let disk {
                    Text("\(disk.freeText) GB free").foregroundStyle(color).minimumScaleFactor(0.65)
                } else if remote, layout == .medium, let date {
                    Text(date, style: .time).font(.caption).foregroundStyle(ink.opacity(0.65))
                }
            }
            .font(.system(size: compact ? 12 : 14, weight: .semibold))
            Spacer(minLength: 2)
            if let disk {
                if !compact {
                    Text(disk.freeText)
                        .font(.system(size: layout == .floating ? 34 : 29, weight: .semibold, design: .rounded))
                        .foregroundStyle(color)
                        .minimumScaleFactor(0.5)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 4) {
                            Text("GB free")
                            if let warning { Text("· \(warning)").foregroundStyle(color) }
                        }
                        Text("GB free")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ink.opacity(0.78))
                    Spacer(minLength: 2)
                }
                UsageMeter(fraction: disk.usedFraction, color: color, ink: ink)
                    .frame(height: compact ? 7 : 10)
            } else {
                Text(remote ? connectionStatus : "Disk unavailable")
                    .font(.system(size: compact ? 12 : 15, weight: .medium))
                    .foregroundStyle(ink.opacity(0.75))
                    .minimumScaleFactor(0.65)
            }
            Spacer(minLength: 4)
            if let load {
                if compact {
                    HStack(spacing: 3) {
                        metric("CPU", value: load.cpuText)
                        Spacer(minLength: 0)
                        metric("RAM", value: load.memoryText)
                    }
                } else {
                    metric("CPU", value: load.cpuText)
                        .padding(.bottom, 4)
                    metric("RAM", value: load.memoryText)
                }
            } else {
                if case .offline = vps {
                    Text("Will retry").font(.caption).foregroundStyle(ink.opacity(0.65))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(remote ? vps.summary : "Mac, \(disk?.summary ?? "Disk unavailable"), \(self.load.summary)")
        .accessibilityValue(warning ?? "")
    }

    private var connectionStatus: String {
        if case .connecting = vps { return "Connecting" }
        return "Offline"
    }

    private func metric(_ name: String, value: String) -> some View {
        HStack(spacing: 2) {
            Text(name)
                .font(.system(size: compact ? 10 : 12, weight: .medium))
                .foregroundStyle(ink.opacity(0.75))
                .fixedSize()
            if !compact { Spacer(minLength: 0) }
            Text(value)
                .font(.system(size: compact ? 12 : 14, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.65)
        }
    }
}
