import Foundation

/// Plain-English text and Markdown for nights and weeks.
public struct ReportFormatter: Sendable {
    public var catalog: ReasonCatalog
    public var timeZone: TimeZone
    public var locale: Locale

    public init(catalog: ReasonCatalog = .bundled, timeZone: TimeZone = .current, locale: Locale = .current) {
        self.catalog = catalog
        self.timeZone = timeZone
        self.locale = locale
    }

    // MARK: - Pieces

    public func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        if h > 0 { return m > 0 ? "\(h) h \(m) min" : "\(h) h" }
        if m > 0 { return "\(m) min" }
        return "\(total) sec"
    }

    public func shortAwake(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) sec" }
        return duration(TimeInterval(seconds))
    }

    public func time(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = timeZone
        f.dateStyle = .none
        f.timeStyle = .short
        return f.string(from: date)
    }

    public func day(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = timeZone
        f.setLocalizedDateFormatFromTemplate("EEE MMM d")
        return f.string(from: date)
    }

    /// The night a sleep period belongs to: one that starts at 1 AM still counts as the night before.
    public func nightOf(_ night: Night) -> String {
        day(night.start.addingTimeInterval(-6 * 3600))
    }

    public func span(_ night: Night) -> String {
        let cal = calendar
        if cal.isDate(night.start, inSameDayAs: night.end) {
            return "\(day(night.start)), \(time(night.start)) to \(time(night.end))"
        }
        return "\(day(night.start)) \(time(night.start)) to \(day(night.end)) \(time(night.end))"
    }

    var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        return c
    }

    public func percent(_ v: Double) -> String {
        v < 10 ? String(format: "%.1f", v) : String(format: "%.0f", v)
    }

    // MARK: - Sentences

    /// The label over the summary. "Last night" only for a sleep of two hours or more that ended in the past
    /// 18 hours and ran through the small hours (it covers 3 AM local time); otherwise "Last sleep" with how long ago
    /// it ended, so an old period or an afternoon nap is never passed off as last night.
    public func periodLabel(_ night: Night, now: Date = Date()) -> String {
        let ago = max(0, now.timeIntervalSince(night.end))
        if night.duration >= 2 * 3600, ago < 18 * 3600, coversSmallHours(night) { return "Last night" }
        if ago < 3600 { return "Last sleep, just now" }
        if ago < 86_400 {
            let h = Int(ago / 3600)
            return h == 1 ? "Last sleep, 1 hour ago" : "Last sleep, \(h) hours ago"
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let days = max(1, cal.dateComponents([.day], from: cal.startOfDay(for: night.end),
                                             to: cal.startOfDay(for: now)).day ?? 1)
        return days == 1 ? "Last sleep, yesterday" : "Last sleep, \(days) days ago"
    }

    /// True when the sleep includes 3 AM local time on the day it ended or the day before.
    func coversSmallHours(_ night: Night) -> Bool {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let endDay = cal.startOfDay(for: night.end)
        for offset in [0, -1] {
            guard let day = cal.date(byAdding: .day, value: offset, to: endDay),
                  let three = cal.date(bySettingHour: 3, minute: 0, second: 0, of: day) else { continue }
            if night.start <= three, night.end >= three { return true }
        }
        return false
    }

    /// One sentence that answers "what happened last night?"
    public func headline(_ night: Night) -> String {
        let length = duration(night.duration)
        let wakes = night.darkWakeCount == 0 ? "no dark wakes"
            : night.darkWakeCount == 1 ? "1 dark wake" : "\(night.darkWakeCount) dark wakes"
        if night.onPowerAllNight {
            return "Plugged in for \(length) of sleep, with \(wakes). Battery drain does not apply."
        }
        if night.onPower && night.batteryLost == nil {
            return "Asleep \(length), on power for part of it, with \(wakes)."
        }
        var s: String
        if night.staleLogReading {
            s = "The power log shows no drop over \(length) asleep"
        } else if let lost = night.batteryLost {
            s = lost == 0 ? "Lost no battery in \(length) asleep" : "Lost \(lost)% in \(length) asleep"
            if night.onPower { s += " before the charger went in" }
        } else {
            return "Asleep \(length) with \(wakes). No battery readings for this one."
        }
        s += ", with \(wakes)"
        if let top = night.topReasons(catalog: catalog, limit: 1).first, night.darkWakeCount > 0 {
            s += ", mostly \(top.reason.title.lowercasedFirst)"
        }
        return s + "."
    }

    /// A one-line verdict on whether the drain is normal.
    public func verdict(_ night: Night) -> String? {
        if night.staleLogReading {
            return "On some Macs the power log stops updating the charge during sleep, so this is not a real reading. Lidlog records its own readings from now on."
        }
        guard let rate = night.drainPerHour else { return nil }
        let base: String
        switch rate {
        case ..<0.5: base = "That is excellent. A MacBook in good health loses about 0.5 to 1% an hour asleep."
        case ..<1.2: base = "That is normal for a MacBook asleep."
        case ..<2.5: base = "That is higher than it should be. Check the wake reasons below."
        default: base = "That is heavy drain for sleep. Something kept waking or holding your Mac awake."
        }
        if night.logOnlyReadings && night.duration >= 4 * 3600 {
            return base + " These numbers come from the power log, which can lag during sleep."
        }
        return base
    }

    // MARK: - Plain text (CLI)

    public func text(for night: Night) -> String {
        var lines: [String] = []
        lines.append("Lidlog report: \(span(night))")
        lines.append(String(repeating: "-", count: 60))
        lines.append(headline(night))
        if let v = verdict(night) { lines.append(v) }
        lines.append("")
        lines.append("  Asleep          \(duration(night.duration))")
        if let s = night.startCharge, let e = night.endCharge {
            let src = night.startSource == .recorder || night.endSource == .recorder ? " (recorded by Lidlog)" : " (from the power log)"
            lines.append("  Battery         \(s)% to \(e)%\(src)")
        }
        if let lost = night.batteryLost { lines.append("  Battery lost    \(lost)%") }
        if let rate = night.drainPerHour { lines.append("  Drain           \(percent(rate))% per hour") }
        if night.onPower { lines.append("  Power           \(night.onPowerAllNight ? "plugged in all night" : "plugged in for part of it")") }
        lines.append("  Dark wakes      \(night.darkWakeCount)")
        lines.append("  Awake in dark   \(shortAwake(night.secondsAwake))")
        if night.reachedDeepSleep { lines.append("  Deep sleep      reached (\(night.deepestState ?? "standby"))") }
        lines.append("  How it ended    \(endText(night))")
        let reasons = night.topReasons(catalog: catalog, limit: 5)
        if !reasons.isEmpty {
            lines.append("")
            lines.append("What woke it")
            for r in reasons {
                lines.append("  \(String(r.count).leftPad(3))x  \(r.reason.title)")
                if let e = r.reason.explanation { lines.append("        \(e)") }
                if !r.requesters.isEmpty { lines.append("        Asked for by: \(r.requesters.joined(separator: ", "))") }
                if let h = r.reason.hint { lines.append("        Try: \(h)") }
            }
        }
        return lines.joined(separator: "\n")
    }

    public func endText(_ night: Night) -> String {
        switch night.endedBy {
        case .userWake: return "You woke it (\(catalog.explain(night.wakeReason).title.lowercasedFirst))"
        case .systemWake: return "Woke on its own (\(catalog.explain(night.wakeReason).title.lowercasedFirst))"
        case .interrupted: return "Cut short (\(night.wakeReason))"
        case .ongoing: return "Still asleep at the end of the log"
        }
    }

    // MARK: - Markdown export

    public func markdown(for night: Night) -> String {
        var md: [String] = []
        md.append("# Lidlog night report")
        md.append("")
        md.append("**\(span(night))**")
        md.append("")
        md.append((headline(night) + (verdict(night).map { " " + $0 } ?? "")).escapedForMarkdown)
        md.append("")
        md.append("| | |")
        md.append("|---|---|")
        md.append("| Asleep | \(duration(night.duration)) |")
        if let s = night.startCharge, let e = night.endCharge { md.append("| Battery | \(s)% to \(e)% |") }
        if let lost = night.batteryLost { md.append("| Battery lost | \(lost)% |") }
        if let rate = night.drainPerHour { md.append("| Drain | \(percent(rate))% per hour |") }
        if night.onPower { md.append("| Power | \(night.onPowerAllNight ? "Plugged in all night" : "Plugged in for part of it") |") }
        md.append("| Dark wakes | \(night.darkWakeCount) |")
        md.append("| Awake in the dark | \(shortAwake(night.secondsAwake)) |")
        md.append("| How it ended | \(endText(night).escapedForTable) |")
        let reasons = night.topReasons(catalog: catalog, limit: 8)
        if !reasons.isEmpty {
            md.append("")
            md.append("## What woke it")
            md.append("")
            for r in reasons {
                md.append("- **\(r.reason.title.escapedForMarkdown)** (\(r.count)x, \(shortAwake(r.seconds)) awake)")
                if let e = r.reason.explanation { md.append("  \(e)") }
                if !r.requesters.isEmpty {
                    md.append("  Asked for by: \(r.requesters.map { "`\($0.replacingOccurrences(of: "`", with: "'"))`" }.joined(separator: ", "))")
                }
                if let h = r.reason.hint { md.append("  *Try:* \(h)") }
            }
        }
        if !night.darkWakes.isEmpty {
            md.append("")
            md.append("## Every wake")
            md.append("")
            md.append("| Time | Awake | Reason | Battery |")
            md.append("|---|---|---|---|")
            for w in night.darkWakes {
                let r = Night.explain(w, catalog: catalog)
                md.append("| \(time(w.date)) | \(shortAwake(w.seconds)) | \(r.title.escapedForTable) | \(w.charge.map { "\($0)%" } ?? "") |")
            }
        }
        md.append("")
        md.append("_Made with Lidlog. Useful apps. Free and open source._")
        return md.joined(separator: "\n") + "\n"
    }

    public func markdown(week nights: [Night], endingAt now: Date = Date()) -> String {
        let week = nights.within(days: 7, of: now).visible().filter { $0.endedBy != .ongoing }.sorted { $0.start < $1.start }
        var md: [String] = ["# Lidlog weekly report", ""]
        guard !week.isEmpty else {
            md.append("No sleep periods in the last 7 days.")
            return md.joined(separator: "\n") + "\n"
        }
        let summary = WeekSummary(nights: week)
        md.append(weekHeadline(summary).escapedForMarkdown)
        md.append("")
        md.append("| Night | Asleep | Lost | Per hour | Dark wakes | Top reason |")
        md.append("|---|---|---|---|---|---|")
        for n in week {
            let top = n.topReasons(catalog: catalog, limit: 1).first?.reason.title ?? ""
            let lost = n.batteryLost.map { "\($0)%" } ?? (n.onPower ? "on power" : n.staleLogReading ? "no reading" : "")
            let rate = n.drainPerHour.map { "\(percent($0))%" } ?? ""
            md.append("| \(span(n).escapedForTable) | \(duration(n.duration)) | \(lost) | \(rate) | \(n.darkWakeCount) | \(top.escapedForTable) |")
        }
        let reasons = Night.countReasons(week.flatMap(\.darkWakes), catalog: catalog, limit: 6)
        if !reasons.isEmpty {
            md.append("")
            md.append("## Top wake reasons this week")
            md.append("")
            for r in reasons {
                md.append("- **\(r.reason.title.escapedForMarkdown)**: \(r.count)x" + (r.reason.hint.map { ". *Try:* \($0)" } ?? ""))
            }
        }
        md.append("")
        md.append("_Made with Lidlog. Useful apps. Free and open source._")
        return md.joined(separator: "\n") + "\n"
    }

    public func weekHeadline(_ s: WeekSummary) -> String {
        var parts = ["\(s.nights.count) sleep period\(s.nights.count == 1 ? "" : "s") in the last 7 days"]
        if let avg = s.averageDrainPerHour { parts.append("average drain \(percent(avg))% per hour on battery") }
        parts.append("\(s.totalDarkWakes) dark wakes in total")
        return parts.joined(separator: ", ") + "."
    }
}

public struct WeekSummary: Sendable {
    public var nights: [Night]
    public init(nights: [Night]) { self.nights = nights }

    public var batteryNights: [Night] { nights.filter { $0.drainPerHour != nil } }

    /// Time-weighted average drain across battery nights.
    public var averageDrainPerHour: Double? {
        let b = batteryNights
        let hours = b.reduce(0) { $0 + $1.hours }
        guard hours > 0 else { return nil }
        return Double(b.reduce(0) { $0 + ($1.batteryLost ?? 0) }) / hours
    }

    public var totalDarkWakes: Int { nights.reduce(0) { $0 + $1.darkWakeCount } }
}

extension String {
    /// "Scheduled task" becomes "scheduled task", but "USB device" and "Wi-Fi chip" keep their capitals.
    var lowercasedFirst: String {
        guard let f = first else { return self }
        let firstWord = prefix { $0 != " " }
        if firstWord.dropFirst().contains(where: \.isUppercase) { return self }
        return f.lowercased() + dropFirst()
    }

    func leftPad(_ n: Int) -> String { count >= n ? self : String(repeating: " ", count: n - count) + self }

    /// Safe inside a Markdown table cell.
    var escapedForTable: String { escapedForMarkdown }

    /// Escapes every character Markdown treats as syntax, and folds line breaks into spaces, so text from the
    /// log can never add links, images, HTML, headings or table columns to an export.
    var escapedForMarkdown: String {
        var out = ""
        out.reserveCapacity(count)
        for ch in self {
            switch ch {
            case "\\", "*", "_", "`", "[", "]", "(", ")", "<", ">", "!", "#", "|", "~":
                out.append("\\"); out.append(ch)
            case "\n", "\r", "\t":
                out.append(" ")
            default:
                if ch.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) { out.append(ch) }
            }
        }
        return out
    }
}
