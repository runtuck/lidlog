import Foundation

/// Clearly fake data for screenshots and videos (launch with `--demo`). Nothing here comes from this Mac.
public enum DemoData {
    /// Deterministic pseudo-random numbers so screenshots are the same every run.
    struct Rand {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state >> 33
        }
        mutating func int(_ range: ClosedRange<Int>) -> Int {
            range.lowerBound + Int(next() % UInt64(range.count))
        }
    }

    static let reasons: [(String, WakeRequest?, Int)] = [
        ("NUB.SPMI0.SW3 nub-spmi0.0x02 rtc/SleepService",
         WakeRequest(process: "dasd", request: "SleepService", info: "com.apple.dasd:501:com.apple.photoanalysisd.background"), 2),
        ("smc.sysState.Wake(0x70070000) wifibt SMC.OutboxNotEmpty/", nil, 45),
        ("NUB.SPMI0.SW3 nub-spmi0.0x02 rtc/Maintenance",
         WakeRequest(process: "mDNSResponder", request: "Maintenance", info: "upkeep wake"), 45),
        ("smc.sysState.Wake(0x70070000) wifibt SMC.OutboxNotEmpty bluetooth-pcie/", nil, 40),
        ("NUB.SPMI0.SW3 nub-spmi0.0x02 rtc/SleepService",
         WakeRequest(process: "dasd", request: "SleepService", info: "com.apple.dasd:501:com.example.DemoSync.refresh"), 3),
        ("XHC1 USB/", nil, 20),
    ]

    public static func nights(now: Date = Date()) -> [Night] {
        var rng = Rand(state: 42)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let today = cal.startOfDay(for: now)
        // (nights ago, start hour, minute, hours asleep, start charge, wake count, mix, on AC)
        let plan: [(Int, Int, Int, Double, Int, Int, Int, Bool)] = [
            (7, 22, 40, 8.5, 92, 18, 0, false),
            (6, 23, 15, 7.75, 88, 14, 0, false),
            (5, 21, 50, 9.0, 100, 22, 1, true),
            (4, 23, 5, 8.25, 95, 52, 2, false),
            (3, 22, 30, 8.0, 90, 31, 1, false),
            (2, 0, 10, 7.0, 84, 12, 0, false),
            (1, 22, 55, 8.6, 97, 41, 2, false),
        ]
        var out: [Night] = []
        for (ago, hour, minute, hours, startCharge, wakeCount, mix, onAC) in plan {
            guard let day = cal.date(byAdding: .day, value: -ago + (hour < 12 ? 1 : 0), to: today),
                  let start = cal.date(bySettingHour: hour, minute: minute, second: 0, of: day) else { continue }
            let end = start.addingTimeInterval(hours * 3600)
            let lostTotal = onAC ? 0 : Int((Double(wakeCount) * 0.09 + hours * 0.45).rounded())
            var wakes: [DarkWakeEvent] = []
            let step = hours * 3600 / Double(wakeCount + 1)
            for i in 0..<wakeCount {
                let pick: Int
                switch mix {
                case 0: pick = [0, 0, 2, 1, 4][rng.int(0...4)]
                case 1: pick = [0, 1, 1, 2, 3][rng.int(0...4)]
                default: pick = [1, 1, 3, 1, 0, 5, 2][rng.int(0...6)]
                }
                let (reason, req, secs) = reasons[pick]
                let jitter = Double(rng.int(-120...120))
                let date = start.addingTimeInterval(step * Double(i + 1) + jitter)
                let charge = startCharge - Int((Double(lostTotal) * Double(i + 1) / Double(wakeCount + 1)).rounded())
                wakes.append(DarkWakeEvent(date: date, reason: reason, requestedBy: req, charge: charge,
                                           seconds: secs + rng.int(0...8)))
            }
            out.append(Night(start: start, end: end, sleepReason: "Clamshell Sleep",
                             wakeReason: "smc.sysState.Wake(0x70070000) lid SMC.OutboxNotEmpty/HID Activity",
                             endedBy: .userWake, startCharge: startCharge,
                             endCharge: startCharge - lostTotal, startSource: .recorder, endSource: .recorder,
                             sawAC: onAC, sawBattery: !onAC, darkWakes: wakes,
                             deepestState: wakeCount < 15 ? "Standby" : "Deep Idle"))
        }
        return out
    }

    public static func live(now: Date = Date()) -> LiveReport {
        LiveReport(date: now, assertions: [
            LiveAssertion(pid: 4242, process: "DemoPlayer", type: "PreventUserIdleSystemSleep",
                          name: "Playing audio (demo)", heldSeconds: 1_520),
            LiveAssertion(pid: 4310, process: "ExampleSync", type: "NoIdleSleepAssertion",
                          name: "Uploading files (demo)", heldSeconds: 312),
            LiveAssertion(pid: 358, process: "powerd", type: "PreventUserIdleSystemSleep",
                          name: "Powerd - Prevent sleep while display is on", heldSeconds: 3_600),
        ])
    }

    public static func findings() -> [SettingFinding] {
        SettingsChecker.check("""
        System-wide power settings:
        Currently in use:
         standby              1
         powernap             1
         sleep                1
         tcpkeepalive         1
         womp                 1
        """)
    }

    public static func snapshot(now: Date = Date()) -> LidlogState {
        LidlogState(nights: nights(now: now), live: live(now: now), findings: findings(),
                 battery: BatteryState(hasBattery: true, charge: 81, onAC: false), isDemo: true, loadedAt: now)
    }
}
