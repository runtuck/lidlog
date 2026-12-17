import Foundation

/// One time the Mac woke in the dark (or briefly fully woke without you) during a sleep period.
public struct DarkWakeEvent: Codable, Sendable, Equatable, Identifiable, Hashable {
    /// Unique within a night, even when two wakes share a second.
    public var id: String { "\(date.timeIntervalSinceReferenceDate)|\(isFullWake)|\(seconds)|\(reason)" }
    public var date: Date
    /// Raw reason text from the log, for example "smc.sysState.Wake(0x70070000) wifibt SMC.OutboxNotEmpty/".
    public var reason: String
    /// The process that scheduled it, when the log says so.
    public var requestedBy: WakeRequest?
    public var charge: Int?
    public var seconds: Int
    /// True for a full wake that was not caused by you (for example a calendar alarm).
    public var isFullWake: Bool

    public init(date: Date, reason: String, requestedBy: WakeRequest? = nil, charge: Int? = nil, seconds: Int,
                isFullWake: Bool = false) {
        self.date = date
        self.reason = reason
        self.requestedBy = requestedBy
        self.charge = charge
        self.seconds = seconds
        self.isFullWake = isFullWake
    }
}

/// Where a battery reading came from.
public enum ReadingSource: String, Codable, Sendable {
    case log
    case recorder
}

/// How a sleep period ended.
public enum NightEnd: String, Codable, Sendable {
    /// You opened the lid, pressed a key or touched the trackpad.
    case userWake
    /// The Mac woke fully on its own (for example a calendar alarm) and stayed awake.
    case systemWake
    /// A restart, shutdown or a missing wake line cut it short.
    case interrupted
    /// Still asleep at the end of the log (only seen when reading a saved log).
    case ongoing
}

/// One sleep period: from going to sleep until you woke the Mac.
public struct Night: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: Date { start }
    public var start: Date
    public var end: Date
    public var sleepReason: String
    public var wakeReason: String
    public var endedBy: NightEnd
    public var startCharge: Int?
    public var endCharge: Int?
    public var startSource: ReadingSource
    public var endSource: ReadingSource
    /// True if any line in the period said "Using AC".
    public var sawAC: Bool
    /// True if any line in the period said "Using Batt".
    public var sawBattery: Bool
    public var darkWakes: [DarkWakeEvent]
    /// Deepest sleep state reported, for example "Deep Idle", "Standby" or "Hibernate".
    public var deepestState: String?
    /// When the night started on battery and the charger went in before you woke it: when, and the last
    /// battery reading before that. Drain is measured up to that point.
    public var pluggedInAt: Date?
    public var chargeAtPlugIn: Int?

    public init(start: Date, end: Date, sleepReason: String, wakeReason: String, endedBy: NightEnd,
                startCharge: Int?, endCharge: Int?, startSource: ReadingSource = .log,
                endSource: ReadingSource = .log, sawAC: Bool, sawBattery: Bool, darkWakes: [DarkWakeEvent],
                deepestState: String? = nil) {
        self.start = start
        self.end = end
        self.sleepReason = sleepReason
        self.wakeReason = wakeReason
        self.endedBy = endedBy
        self.startCharge = startCharge
        self.endCharge = endCharge
        self.startSource = startSource
        self.endSource = endSource
        self.sawAC = sawAC
        self.sawBattery = sawBattery
        self.darkWakes = darkWakes
        self.deepestState = deepestState
    }

    public var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
    public var hours: Double { duration / 3600 }

    /// On the power adapter for at least part of the period.
    public var onPower: Bool { sawAC }
    /// On the power adapter the whole time, so drain figures mean nothing.
    public var onPowerAllNight: Bool { sawAC && !sawBattery }

    /// Time spent on battery: the whole night, or up to the moment the charger went in.
    public var batteryDuration: TimeInterval {
        guard let p = pluggedInAt else { return duration }
        return max(0, min(duration, p.timeIntervalSince(start)))
    }

    /// Percentage points lost on battery. Never negative (charging during sleep counts as zero).
    /// Nil when the night was on power from the start, or when the power log never moved (see `staleLogReading`).
    public var batteryLost: Int? {
        guard !staleLogReading, let s = startCharge else { return nil }
        if !onPower {
            guard let e = endCharge else { return nil }
            return max(0, s - e)
        }
        guard let p = chargeAtPlugIn else { return nil }
        return max(0, s - p)
    }

    /// Percent per hour on battery. Nil for very short stretches where the number would be noise.
    public var drainPerHour: Double? {
        guard let lost = batteryLost, batteryDuration >= 15 * 60 else { return nil }
        return Double(lost) / (batteryDuration / 3600)
    }

    /// Both readings came from the power log, which can lag during sleep.
    public var logOnlyReadings: Bool { startSource == .log && endSource == .log }

    /// The power log showed the same charge from start to end for an hour or more, through every dark wake.
    /// Many Macs stop updating the charge in the log during sleep, so this is "no reading", not "no drain".
    public var staleLogReading: Bool {
        guard logOnlyReadings, !sawAC, duration >= 3600, let s = startCharge, endCharge == s else { return false }
        return darkWakes.allSatisfy { $0.charge == nil || $0.charge == s }
    }

    public var darkWakeCount: Int { darkWakes.count }
    public var secondsAwake: Int { darkWakes.reduce(0) { $0 + $1.seconds } }

    public var lidClosed: Bool { sleepReason.localizedCaseInsensitiveContains("clamshell") }
    public var reachedDeepSleep: Bool {
        guard let s = deepestState?.lowercased() else { return false }
        return s.contains("standby") || s.contains("hibernate")
    }
}

/// Counted wake reasons for a night or a week.
public struct ReasonCount: Sendable, Equatable, Identifiable, Hashable {
    public var id: String { reason.key }
    public var reason: ExplainedReason
    public var count: Int
    public var seconds: Int
    /// Up to three example requesters, for example "dasd: com.apple.photoanalysisd".
    public var requesters: [String]
}

public extension Night {
    /// Explanation for one dark wake. Scheduled wakes get the requesting process folded in.
    static func explain(_ wake: DarkWakeEvent, catalog: ReasonCatalog) -> ExplainedReason {
        var text = wake.reason
        if let r = wake.requestedBy { text += " [\(r.process) \(r.request)]" }
        return catalog.explain(text)
    }

    func topReasons(catalog: ReasonCatalog = .bundled, limit: Int = 5) -> [ReasonCount] {
        Night.countReasons(darkWakes, catalog: catalog, limit: limit)
    }

    static func countReasons(_ wakes: [DarkWakeEvent], catalog: ReasonCatalog, limit: Int) -> [ReasonCount] {
        var byKey: [String: ReasonCount] = [:]
        var order: [String] = []
        for w in wakes {
            let r = explain(w, catalog: catalog)
            if byKey[r.key] == nil {
                byKey[r.key] = ReasonCount(reason: r, count: 0, seconds: 0, requesters: [])
                order.append(r.key)
            }
            byKey[r.key]!.count += 1
            byKey[r.key]!.seconds += w.seconds
            if let req = w.requestedBy?.label, !byKey[r.key]!.requesters.contains(req),
               byKey[r.key]!.requesters.count < 3 {
                byKey[r.key]!.requesters.append(req)
            }
        }
        return order.compactMap { byKey[$0] }
            .sorted { ($0.count, $0.seconds) > ($1.count, $1.seconds) }
            .prefix(limit)
            .map { $0 }
    }
}
