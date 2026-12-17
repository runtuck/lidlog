import LidlogCore
import SwiftUI

/// Stable colors for the reason families, used in the menu and the charts.
enum ReasonPalette {
    static func color(for key: String) -> Color {
        switch key {
        case "scheduled-task": .indigo
        case "maintenance": .teal
        case "wifi-bluetooth", "centauri", "network-magic", "tcp-keepalive": .blue
        case "bluetooth": .cyan
        case "usb", "thunderbolt": .orange
        case "power-nap", "notification", "proximity": .purple
        case "user-wake-timer": .pink
        case "power-adapter", "battery-event": .green
        default: .gray
        }
    }
}

struct StatTile: View {
    let title: String
    let value: String
    var detail: String?
    var symbol: String
    var tint: Color = .accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
                .labelStyle(TightLabelStyle(tint: tint))
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            // Always reserve the detail line so tiles in a row line up.
            Text(detail ?? " ")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityHidden(detail == nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([value, detail].compactMap { $0 }.joined(separator: ", "))
    }
}

struct TightLabelStyle: LabelStyle {
    var tint: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.foregroundStyle(tint)
            configuration.title
        }
    }
}

struct ReasonRow: View {
    let count: ReasonCount
    var compact = false
    var formatter: ReportFormatter

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle()
                .fill(ReasonPalette.color(for: count.reason.key))
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(count.reason.title)
                    .font(compact ? .callout : .body.weight(.medium))
                    .lineLimit(compact ? 1 : 2)
                if !compact {
                    if let e = count.reason.explanation {
                        Text(e).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if !count.requesters.isEmpty {
                        Text("Asked for by \(count.requesters.joined(separator: ", "))")
                            .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let h = count.reason.hint {
                        Label {
                            Text(h).fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "lightbulb")
                        }
                        .font(.callout)
                        .foregroundStyle(.primary.opacity(0.85))
                        .padding(.top, 2)
                    }
                }
            }
            Spacer(minLength: 4)
            Text("\(count.count)×")
                .font(compact ? .callout.monospacedDigit() : .body.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(count.reason.title), \(count.count) \(count.count == 1 ? "wake" : "wakes")")
    }
}

struct DemoBadge: View {
    var body: some View {
        Text("DEMO DATA")
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.orange.opacity(0.2), in: Capsule())
            .foregroundStyle(.orange)
            .accessibilityLabel("Showing demo data, not from this Mac")
    }
}

extension Color {
    /// Lidlog's accent: the night-sky violet of its icon. Buttons, links and the night summary label use it.
    static let lidlog = Color(nsColor: NSColor(name: "LidlogAccent") { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.62, green: 0.56, blue: 1.00, alpha: 1)
            : NSColor(srgbRed: 0.40, green: 0.33, blue: 0.90, alpha: 1)
    })
}

struct Footer: View {
    var body: some View {
        Text("Useful apps. Free and open source.")
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity)
    }
}

/// A message with an icon, used for empty and error states.
struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title).font(.headline).multilineTextAlignment(.center)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action).padding(.top, 4)
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
    }
}

extension Night {
    func lostText(_ f: ReportFormatter) -> String {
        if onPowerAllNight { return "On power" }
        if let lost = batteryLost { return "\(lost)%" }
        if onPower { return "Part on power" }
        return "No reading"
    }

    func rateText(_ f: ReportFormatter) -> String {
        drainPerHour.map { "\(f.percent($0))%/h" } ?? "n/a"
    }
}
