import Foundation

/// Turns a time-ordered list of log events into sleep periods ("nights").
public struct NightBuilder: Sendable {
    /// A full wake not caused by you that goes back to sleep within this many seconds stays inside the night.
    public var fullWakeGrace: TimeInterval = 600
    /// Snapshots within this many seconds of a night's start or end replace the log's charge reading.
    public var snapshotWindow: TimeInterval = 180

    public init() {}

    private static let userWakePattern = try! NSRegularExpression(
        pattern: #"\blid\b|LidOpen|HID|UserActivity|PwrBtn|Power ?Button|multi-touch|keyboard|User Wake Request"#,
        options: [.caseInsensitive])

    public static func isUserWake(_ reason: String) -> Bool {
        userWakePattern.firstMatch(in: reason, range: NSRange(reason.startIndex..., in: reason)) != nil
    }

    private static let backToSleepPattern = try! NSRegularExpression(
        pattern: #"Maintenance Sleep|Back to Sleep|Entering DarkWake|Sleep Service"#, options: [.caseInsensitive])

    /// Sleep lines that only end a dark wake. They never start a night on their own.
    public static func isBackToSleep(_ reason: String) -> Bool {
        backToSleepPattern.firstMatch(in: reason, range: NSRange(reason.startIndex..., in: reason)) != nil
    }

    /// How long after a wake to look for a fresher battery reading when the wake line repeats the old one.
    public var freshReadingWindow: TimeInterval = 600

    private struct Draft {
        var start: Date
        var sleepReason: String
        var startCharge: Int?
        var lastCharge: Int?
        var sawAC = false
        var sawBattery = false
        var firstPower: PowerSource?
        var pluggedInAt: Date?
        var chargeAtPlugIn: Int?
        var darkWakes: [DarkWakeEvent] = []
        var openDarkWake: Int?
        var asleep = true
        var lastEventDate: Date
        var deepest: String?

        mutating func note(power: PowerSource, charge: Int?, date: Date) {
            if firstPower == nil, power != .unknown { firstPower = power }
            if power == .ac, !sawAC, firstPower == .battery {
                pluggedInAt = date
                chargeAtPlugIn = lastCharge
            }
            if power == .ac { sawAC = true }
            if power == .battery { sawBattery = true }
            if let charge { lastCharge = charge }
            lastEventDate = date
        }

        mutating func closeDarkWake(at date: Date, endOfLog: Bool = false) {
            guard let i = openDarkWake else { return }
            let measured = Int(date.timeIntervalSince(darkWakes[i].date).rounded())
            let reported = darkWakes[i].seconds
            if endOfLog && measured <= 0 {
                // Nothing came after this wake; keep the length the log reported.
            } else if measured >= 0, measured <= 3 * 3600 {
                darkWakes[i].seconds = measured
            } else if reported == 0 {
                darkWakes[i].seconds = max(0, min(measured, 3600))
            }
            openDarkWake = nil
        }

        mutating func noteState(_ from: String?) {
            guard let from else { return }
            if NightBuilder.depth(from) > NightBuilder.depth(deepest) { deepest = from }
        }

        func finish(end: Date, wakeReason: String, endedBy: NightEnd, endCharge: Int?) -> Night {
            var n = Night(start: start, end: max(end, start), sleepReason: sleepReason, wakeReason: wakeReason,
                          endedBy: endedBy, startCharge: startCharge, endCharge: endCharge ?? lastCharge,
                          sawAC: sawAC, sawBattery: sawBattery, darkWakes: darkWakes, deepestState: deepest)
            n.pluggedInAt = pluggedInAt
            n.chargeAtPlugIn = pluggedInAt == nil ? nil : chargeAtPlugIn
            return n
        }
    }

    static func depth(_ state: String?) -> Int {
        guard let s = state?.lowercased() else { return 0 }
        if s.contains("hibernate") { return 4 }
        if s.contains("standby") || s.contains("autopoweroff") { return 3 }
        if s.contains("deep idle") { return 2 }
        return 1
    }

    public func build(_ events: [LogEvent]) -> [Night] {
        var nights: [Night] = []
        var draft: Draft?
        var pendingRequests: [WakeRequest] = []
        var pendingFired: WakeRequest?
        func requester(for reason: String) -> WakeRequest? {
            Self.requester(for: reason, requests: pendingRequests, fired: pendingFired)
        }
        func clearRequests() {
            pendingRequests = []
            pendingFired = nil
        }

        for (i, event) in events.enumerated() {
            switch event {
            case let .wakeRequest(_, requests, fired):
                pendingRequests = requests
                pendingFired = fired

            case let .sleep(date, reason, power, charge):
                clearRequests()
                if var d = draft {
                    if d.asleep && Self.isBackToSleep(reason) {
                        // Already asleep: a dark wake line went missing. Stay in the same night.
                        d.note(power: power, charge: charge, date: date)
                        draft = d
                    } else if d.asleep {
                        // Two Sleep lines with no wake in between: the log lost the wake. End the old night.
                        nights.append(d.finish(end: d.lastEventDate, wakeReason: "Missing wake in log",
                                               endedBy: .interrupted, endCharge: nil))
                        draft = Draft(start: date, sleepReason: reason, startCharge: charge, lastCharge: charge,
                                      lastEventDate: date)
                        draft!.note(power: power, charge: charge, date: date)
                    } else {
                        d.closeDarkWake(at: date)
                        d.asleep = true
                        d.note(power: power, charge: charge, date: date)
                        draft = d
                    }
                } else if Self.isBackToSleep(reason) {
                    // The log starts in the middle of a night (it rotates). Without the real start,
                    // a partial night would be wrong and would duplicate the archived copy, so skip it.
                    continue
                } else {
                    var d = Draft(start: date, sleepReason: reason, startCharge: charge, lastCharge: charge,
                                  lastEventDate: date)
                    d.note(power: power, charge: charge, date: date)
                    draft = d
                }

            case let .darkWake(date, from, reason, power, charge, seconds):
                guard var d = draft else { continue }
                d.closeDarkWake(at: date)
                d.darkWakes.append(DarkWakeEvent(date: date, reason: reason,
                                                 requestedBy: requester(for: reason),
                                                 charge: charge, seconds: seconds ?? 0))
                d.openDarkWake = d.darkWakes.count - 1
                d.asleep = false
                d.noteState(from)
                d.note(power: power, charge: charge, date: date)
                clearRequests()
                draft = d

            case let .wake(date, from, reason, power, charge):
                guard var d = draft else { continue }
                d.noteState(from)
                d.note(power: power, charge: charge, date: date)
                if !Self.isUserWake(reason), backToSleepSoon(after: i, in: events, from: date) {
                    // A full wake you did not cause (calendar alarm, update). Count it and keep going.
                    d.closeDarkWake(at: date)
                    d.darkWakes.append(DarkWakeEvent(date: date, reason: reason,
                                                     requestedBy: requester(for: reason),
                                                     charge: charge, seconds: 0, isFullWake: true))
                    d.openDarkWake = d.darkWakes.count - 1
                    d.asleep = false
                    clearRequests()
                    draft = d
                } else {
                    d.closeDarkWake(at: date)
                    let endedBy: NightEnd = Self.isUserWake(reason) ? .userWake : .systemWake
                    let endCharge = freshCharge(after: i, in: events, from: date, wakeCharge: charge)
                    nights.append(d.finish(end: date, wakeReason: reason, endedBy: endedBy, endCharge: endCharge))
                    draft = nil
                    clearRequests()
                }

            case let .boot(date, detail):
                if var d = draft {
                    d.closeDarkWake(at: date)
                    nights.append(d.finish(end: date, wakeReason: detail.isEmpty ? "Restart" : detail,
                                           endedBy: .interrupted, endCharge: nil))
                    draft = nil
                }
                clearRequests()
            }
        }

        if var d = draft {
            d.closeDarkWake(at: d.lastEventDate, endOfLog: true)
            nights.append(d.finish(end: d.lastEventDate, wakeReason: "Still asleep", endedBy: .ongoing,
                                   endCharge: nil))
        }
        return nights
    }

    /// For a timer wake like "rtc/Maintenance", the request of that kind (mDNSResponder). Falls back to the
    /// starred request. Non-timer wakes (Wi-Fi, USB) have no requester.
    static func requester(for reason: String, requests: [WakeRequest], fired: WakeRequest?) -> WakeRequest? {
        guard let r = reason.range(of: "rtc", options: .caseInsensitive) else { return nil }
        let tail = reason[r.upperBound...]
        if tail.hasPrefix("/") {
            let kind = tail.dropFirst().prefix { !$0.isWhitespace && $0 != "/" }
            if !kind.isEmpty {
                let same = requests.filter { $0.request.caseInsensitiveCompare(String(kind)) == .orderedSame }
                if let f = fired, same.contains(f) { return f }
                // No request of that kind: naming another process would be a guess, so name none.
                return same.first
            }
        }
        return fired
    }

    /// The wake line often repeats the charge from before sleep. If the next reading within a few minutes,
    /// still on battery, is lower, it is the truer end-of-night number.
    private func freshCharge(after index: Int, in events: [LogEvent], from date: Date, wakeCharge: Int?) -> Int? {
        guard let wakeCharge else { return nil }
        var j = index + 1
        while j < events.count, events[j].date.timeIntervalSince(date) <= freshReadingWindow {
            if case .boot = events[j] { break }
            if let r = events[j].reading, let c = r.charge {
                return r.power == .battery && c < wakeCharge ? c : wakeCharge
            }
            j += 1
        }
        return wakeCharge
    }

    private func backToSleepSoon(after index: Int, in events: [LogEvent], from date: Date) -> Bool {
        var j = index + 1
        while j < events.count {
            switch events[j] {
            case let .sleep(d, _, _, _):
                return d.timeIntervalSince(date) <= fullWakeGrace
            case .wake, .boot:
                return false
            default:
                if events[j].date.timeIntervalSince(date) > fullWakeGrace { return false }
            }
            j += 1
        }
        return false
    }

    /// Replaces log charge readings with recorder snapshots taken close to a night's start and end.
    public func applying(_ snapshots: [BatterySnapshot], to nights: [Night]) -> [Night] {
        guard !snapshots.isEmpty else { return nights }
        let sleeps = snapshots.filter { $0.kind == .willSleep }.sorted { $0.date < $1.date }
        let wakes = snapshots.filter { $0.kind == .didWake }.sorted { $0.date < $1.date }
        return nights.map { night in
            var n = night
            if let s = Self.nearest(sleeps, to: night.start, within: snapshotWindow), let c = s.charge {
                n.startCharge = c
                n.startSource = .recorder
                if s.onAC == true { n.sawAC = true }
            }
            if night.endedBy == .userWake || night.endedBy == .systemWake,
               let w = Self.nearest(wakes, to: night.end, within: snapshotWindow), let c = w.charge {
                n.endCharge = c
                n.endSource = .recorder
                if w.onAC == true { n.sawAC = true }
            }
            return n
        }
    }

    static func nearest(_ list: [BatterySnapshot], to date: Date, within window: TimeInterval) -> BatterySnapshot? {
        list.filter { abs($0.date.timeIntervalSince(date)) <= window }
            .min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }
}

public extension Array where Element == Night {
    /// Nights worth showing: at least `minimum` long.
    func visible(minimum: TimeInterval = 10 * 60) -> [Night] {
        filter { $0.duration >= minimum }
    }

    /// The most recent finished night of two hours or more, or else the most recent finished one.
    var lastNight: Night? {
        let done = filter { $0.endedBy != .ongoing }.visible().sorted { $0.start < $1.start }
        return done.last { $0.duration >= 2 * 3600 } ?? done.last
    }

    /// Nights that started within `days` days before `now`.
    func within(days: Int, of now: Date = Date()) -> [Night] {
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        return filter { $0.start >= cutoff }
    }
}
