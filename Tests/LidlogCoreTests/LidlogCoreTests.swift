import Foundation
import XCTest
@testable import LidlogCore

final class ParserTests: XCTestCase {
    func fixture(_ name: String) throws -> String {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testParsesRealNight() throws {
        let result = PMSetLogParser().parse(try fixture("real-night.log"))
        XCTAssertEqual(result.unparsedLines, 0)
        let sleeps = result.events.filter { if case .sleep = $0 { true } else { false } }
        let darks = result.events.filter { if case .darkWake = $0 { true } else { false } }
        XCTAssertGreaterThan(sleeps.count, 50)
        XCTAssertGreaterThan(darks.count, 50)
        // Assertions lines are skipped.
        XCTAssertFalse(result.events.isEmpty)
    }

    func testRealNightBuildsOneLongNight() throws {
        let events = PMSetLogParser().parse(try fixture("real-night.log")).events
        let nights = NightBuilder().build(events)
        let long = try XCTUnwrap(nights.first { $0.duration > 10 * 3600 })
        XCTAssertEqual(long.darkWakeCount, 80)
        XCTAssertEqual(long.endedBy, .userWake)
        XCTAssertTrue(long.lidClosed)
        XCTAssertEqual(long.startCharge, 95)
        XCTAssertFalse(long.onPower)
        XCTAssertEqual(nights.lastNight?.start, long.start)
        // Scheduled wakes get their requester; Wi-Fi wakes do not.
        let scheduled = long.darkWakes.filter { $0.reason.contains("rtc/SleepService") }
        XCTAssertFalse(scheduled.isEmpty)
        XCTAssertTrue(scheduled.allSatisfy { $0.requestedBy?.request == "SleepService" })
        let maintenance = long.darkWakes.filter { $0.reason.contains("rtc/Maintenance") }
        XCTAssertTrue(maintenance.allSatisfy { $0.requestedBy?.process == "mDNSResponder" })
        let wifi = long.darkWakes.filter { $0.reason.contains("wifibt") }
        XCTAssertTrue(wifi.allSatisfy { $0.requestedBy == nil })
        // Time awake is measured from each dark wake to the next sleep line.
        XCTAssertGreaterThan(long.secondsAwake, 600)
        XCTAssertLessThan(long.secondsAwake, 3600)
        let top = long.topReasons(catalog: .bundled, limit: 3)
        XCTAssertEqual(top.first?.reason.key, "scheduled-task")
    }

    func testDateParsingWithOffsets() {
        let a = PMSetLogParser.parseDate("2026-12-09 18:15:38 -0700")
        let b = PMSetLogParser.parseDate("2026-12-10 01:15:38 +0000")
        XCTAssertNotNil(a)
        XCTAssertEqual(a, b)
        XCTAssertNil(PMSetLogParser.parseDate("2026-13-40 99:99:99 -0700"))
        XCTAssertNil(PMSetLogParser.parseDate("not a date at all, nope"))
        XCTAssertEqual(PMSetLogParser.parseDate("1970-01-01 00:00:00 +0000")?.timeIntervalSince1970, 0)
        XCTAssertEqual(PMSetLogParser.parseDate("2024-02-29 12:00:00 +0000")?.timeIntervalSince1970, 1_709_208_000)
    }

    func testFieldHelpers() {
        XCTAssertEqual(PMSetLogParser.charge("Using Batt (Charge:95%) 828 secs"), 95)
        XCTAssertNil(PMSetLogParser.charge("Using Batt (Charge:250%)"))
        XCTAssertNil(PMSetLogParser.charge("no charge here"))
        XCTAssertEqual(PMSetLogParser.power("Using BATT (Charge:5%)"), .battery)
        XCTAssertEqual(PMSetLogParser.power("Using AC (Charge:5%)"), .ac)
        XCTAssertEqual(PMSetLogParser.power("Using nothing"), .unknown)
        XCTAssertEqual(PMSetLogParser.trailingSeconds("Using BATT (Charge:95%) 45 secs   "), 45)
        XCTAssertNil(PMSetLogParser.trailingSeconds("Using BATT (Charge:95%)"))
        let long = String(repeating: "x", count: 1000)
        XCTAssertLessThanOrEqual(PMSetLogParser.clean(long).count, 301)
        XCTAssertEqual(PMSetLogParser.clean("a\u{0007}b\u{0000}c"), "abc")
    }

    func testWakeRequests() {
        let line = #"[process=dasd request=SleepService deltaSecs=1 wakeAt=x info="com.apple.dasd:501:com.apple.foo"] [*process=mDNSResponder request=Maintenance deltaSecs=7198 wakeAt=y info="upkeep wake"] [process=powerd request=TCPKATurnOff deltaSecs=1 wakeAt=z]"#
        let r = PMSetLogParser.parseRequests(line)
        XCTAssertEqual(r.all.count, 3)
        XCTAssertEqual(r.fired?.process, "mDNSResponder")
        XCTAssertEqual(r.all[0].label, "dasd: com.apple.foo")
        XCTAssertEqual(r.fired?.label, "mDNSResponder (Maintenance)")
        XCTAssertNil(r.all[2].info)
        XCTAssertTrue(PMSetLogParser.parseRequests("garbage [no close").all.isEmpty)
        XCTAssertTrue(PMSetLogParser.parseRequests("").all.isEmpty)
    }

    func testEmptyAndGarbageInput() {
        let p = PMSetLogParser()
        XCTAssertTrue(p.parse("").events.isEmpty)
        XCTAssertTrue(p.parse("\n\n\n").events.isEmpty)
        let junk = (0..<500).map { _ in String((0..<80).map { _ in Character(UnicodeScalar(UInt8.random(in: 32...126))) }) }
        XCTAssertTrue(p.parse(junk.joined(separator: "\n")).events.isEmpty)
        // Binary-ish input must not crash.
        let bytes = (0..<10_000).map { _ in UInt8.random(in: 0...255) }
        _ = p.parse(String(decoding: bytes, as: UTF8.self))
        // A line exactly at the timestamp length.
        _ = p.parse("2026-12-09 18:15:38 -0700 ")
        _ = p.parse("2026-12-09 18:15:38 -0700 Sleep")
    }
}

final class EdgeCaseTests: XCTestCase {
    var nights: [Night] = []
    var unparsed = 0

    override func setUpWithError() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "synthetic-edge-cases.log", withExtension: nil,
                                                  subdirectory: "Fixtures"))
        let result = PMSetLogParser().parse(try String(contentsOf: url, encoding: .utf8))
        unparsed = result.unparsedLines
        nights = NightBuilder().build(result.events)
    }

    func night(startingAt s: String) throws -> Night {
        let date = try XCTUnwrap(PMSetLogParser.parseDate(s))
        return try XCTUnwrap(nights.first { $0.start == date }, "no night at \(s)")
    }

    func testCountsUnparsedLines() {
        // The garbled DarkWake and the impossible date.
        XCTAssertEqual(unparsed, 2)
    }

    func testACAllNight() throws {
        let n = try night(startingAt: "2026-01-05 22:00:00 -0700")
        XCTAssertTrue(n.onPowerAllNight)
        XCTAssertNil(n.batteryLost)
        XCTAssertNil(n.drainPerHour)
        XCTAssertEqual(n.darkWakeCount, 1)
        XCTAssertEqual(n.darkWakes.first?.seconds, 45)
        XCTAssertTrue(ReportFormatter().headline(n).contains("Plugged in"))
    }

    func testRestartMidNight() throws {
        let n = try night(startingAt: "2026-01-06 22:00:00 -0700")
        XCTAssertEqual(n.endedBy, .interrupted)
        XCTAssertEqual(n.endCharge, 79)
        XCTAssertEqual(n.batteryLost, 1)
        XCTAssertFalse(n.lidClosed)
    }

    func testStandbyAndScheduledFullWake() throws {
        let n = try night(startingAt: "2026-01-07 22:00:00 -0700")
        // The calendar full wake went back to sleep within 2 minutes, so it stays inside the night.
        XCTAssertEqual(n.endedBy, .userWake)
        XCTAssertEqual(n.darkWakeCount, 2)
        let full = try XCTUnwrap(n.darkWakes.first { $0.isFullWake })
        XCTAssertEqual(full.requestedBy?.request, "UserWake")
        XCTAssertEqual(full.seconds, 120)
        XCTAssertTrue(n.reachedDeepSleep)
        XCTAssertEqual(n.deepestState, "Hibernate")
        XCTAssertEqual(n.batteryLost, 4)
        XCTAssertTrue(n.lidClosed)
    }

    func testTimeZoneChangeAndChargingDuringSleep() throws {
        let n = try night(startingAt: "2026-01-09 22:00:00 +0100")
        XCTAssertEqual(n.duration, 8 * 3600, accuracy: 1)
        // Charge went up (70 to 75): clamps to zero, never negative.
        XCTAssertEqual(n.batteryLost, 0)
        XCTAssertEqual(n.endedBy, .userWake)
    }

    func testMissingWakeAndBadCharge() throws {
        let first = try night(startingAt: "2026-01-10 22:00:00 -0700")
        XCTAssertEqual(first.endedBy, .interrupted)
        let second = try night(startingAt: "2026-01-10 23:00:00 -0700")
        // Charge:200% is rejected, so the end reading falls back to the last valid one.
        XCTAssertEqual(second.endCharge, 59)
        XCTAssertEqual(second.endedBy, .userWake)
    }

    func testUserWakeDetection() {
        XCTAssertTrue(NightBuilder.isUserWake("smc.sysState.Wake(0x70070000) lid SMC.OutboxNotEmpty RTP.multi-touch/HID Activity"))
        XCTAssertTrue(NightBuilder.isUserWake("UserActivity Assertion"))
        XCTAssertTrue(NightBuilder.isUserWake("EC.LidOpen/Lid Open"))
        XCTAssertFalse(NightBuilder.isUserWake("rtc/UserWake"))
        XCTAssertFalse(NightBuilder.isUserWake("NUB.SPMI0.SW3 nub-spmi0.0x02 rtc/SleepService"))
    }

    func testLogStartsMidNight() {
        // Dark wakes before any Sleep line are ignored rather than crashing or inventing a night.
        let text = """
        2026-01-01 03:00:00 -0700 DarkWake            \tDarkWake from Deep Idle [CDNP] : due to wifibt/ Using BATT (Charge:50%) 30 secs
        2026-01-01 07:00:00 -0700 Wake                \tWake from Deep Idle [CDNVA] : due to lid/HID Activity Using BATT (Charge:49%)
        """
        let nights = NightBuilder().build(PMSetLogParser().parse(text).events)
        XCTAssertTrue(nights.isEmpty)
    }

    func testOngoingNightAtEndOfLog() {
        let text = "2026-01-01 22:00:00 -0700 Sleep               \tEntering Sleep state due to 'Clamshell Sleep': Using Batt (Charge:90%) 900 secs"
        let nights = NightBuilder().build(PMSetLogParser().parse(text).events)
        XCTAssertEqual(nights.first?.endedBy, .ongoing)
        XCTAssertNil(nights.lastNight)
    }
}

final class CatalogTests: XCTestCase {
    let catalog = ReasonCatalog.bundled

    func testCatalogLoadsAndIsValid() {
        XCTAssertGreaterThanOrEqual(catalog.entries.count, 25)
        XCTAssertEqual(Set(catalog.entries.map(\.id)).count, catalog.entries.count, "ids must be unique")
        for e in catalog.entries {
            XCTAssertFalse(e.patterns.isEmpty, e.id)
            for p in e.patterns {
                XCTAssertNoThrow(try NSRegularExpression(pattern: p), "\(e.id): \(p)")
            }
            XCTAssertFalse(e.explanation.contains("\u{2014}"), "no em dashes in \(e.id)")
            XCTAssertFalse(e.hint.contains("\u{2014}"), "no em dashes in \(e.id)")
        }
    }

    func testExplainsCommonReasons() {
        XCTAssertEqual(catalog.explain("smc.sysState.Wake(0x70070000) wifibt SMC.OutboxNotEmpty/").key, "wifi-bluetooth")
        XCTAssertEqual(catalog.explain("NUB.SPMI0.SW3 nub-spmi0.0x02 rtc/SleepService").key, "scheduled-task")
        XCTAssertEqual(catalog.explain("NUB.SPMI0.SW3 nub-spmi0.0x02 rtc/Maintenance").key, "maintenance")
        XCTAssertEqual(catalog.explain("smc.sysState.Wake(0x70070000) wifibt SMC.OutboxNotEmpty bluetooth-pcie/").key, "bluetooth")
        XCTAssertEqual(catalog.explain("EC.LidOpen/Lid Open").key, "lid-open")
        XCTAssertEqual(catalog.explain("UserActivity Assertion").key, "user-activity")
        XCTAssertEqual(catalog.explain("XHC1 USB/").key, "usb")
        XCTAssertEqual(catalog.explain("rtc/UserWake").key, "user-wake-timer")
        XCTAssertEqual(catalog.explain("centauri/").key, "centauri")
    }

    func testUnknownReasonShowsRawText() {
        let r = catalog.explain("zzqx.unknown.thing")
        XCTAssertFalse(r.isKnown)
        XCTAssertEqual(r.title, "zzqx.unknown.thing")
        XCTAssertEqual(catalog.explain("   ").title, "Unknown reason")
    }

    func testBadCatalogData() {
        XCTAssertThrowsError(try ReasonCatalog(data: Data("not json".utf8)))
        let c = ReasonCatalog(entries: [ReasonEntry(id: "x", title: "X", patterns: ["(unclosed"], priority: 1,
                                                    explanation: "", hint: "")])
        XCTAssertFalse(c.explain("(unclosed").isKnown, "invalid patterns are dropped, not crashed on")
    }
}

final class LiveAndSettingsTests: XCTestCase {
    func fixture(_ name: String) throws -> String {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testAssertionsFromThisMac() throws {
        let report = AssertionsParser.parse(try fixture("assertions.txt"))
        XCTAssertGreaterThan(report.assertions.count, 5)
        // powerd's display-on assertion is expected and does not count.
        XCTAssertFalse(report.blockers.contains { $0.process == "powerd" })
        XCTAssertTrue(report.blockers.contains { $0.type == "NoIdleSleepAssertion" })
        XCTAssertFalse(report.canSleep)
        XCTAssertTrue(report.headline.hasPrefix("Not on its own."))
    }

    func testAssertionEdgeCases() {
        let text = """
        Listed by owning process:
           pid 12(Google Chrome Helper (Renderer)): [0x00ab] 1:02:03 PreventUserIdleSystemSleep named: "Playing "video""
           pid 99(caffeinate): [0x01] 00:00:10 PreventSystemSleep named: "caffeinate command-line tool"
           pid x(bad): [0x01] 00:00:10 PreventSystemSleep named: "bad pid"
           pid 5(odd): [0x01] 00:99:10 UserIsActive named: "bad duration"
        Kernel Assertions: 0x4=USB
           id=1 level=255 0x4=USB description=foo owner=bar
        """
        let r = AssertionsParser.parse(text)
        XCTAssertEqual(r.assertions.count, 3)
        XCTAssertEqual(r.assertions[0].process, "Google Chrome Helper (Renderer)")
        XCTAssertEqual(r.assertions[0].heldSeconds, 3723)
        XCTAssertEqual(r.assertions[0].name, "Playing \"video\"")
        XCTAssertNil(r.assertions[2].heldSeconds)
        XCTAssertEqual(r.blockers.first?.process, "caffeinate", "system sleep blockers sort first")
        XCTAssertTrue(AssertionsParser.parse("").canSleep)
        XCTAssertEqual(AssertionsParser.parse("").headline, "Yes. Nothing is keeping your Mac awake.")
    }

    func testSettingsFromThisMac() throws {
        let findings = SettingsChecker.check(try fixture("settings.txt"))
        let keys = Set(findings.map(\.key))
        XCTAssertTrue(keys.contains("powernap"))
        XCTAssertTrue(keys.contains("womp"))
        // "sleep 0 (sleep prevented by ...)" is a live block, not a setting problem.
        XCTAssertFalse(keys.contains("sleep"))
        XCTAssertEqual(findings.first?.severity, .warning)
    }

    func testSettingsParsing() {
        let s = SettingsChecker.parse("""
        System-wide power settings:
        Currently in use:
         Sleep On Power Button 1
         sleep                0 (sleep prevented by ExampleApp, powerd)
         hibernatefile        /var/vm/sleepimage
         standby              0
        """)
        XCTAssertEqual(s["sleep on power button"]?.value, "1")
        XCTAssertEqual(s["sleep"]?.value, "0")
        XCTAssertEqual(s["sleep"]?.note, "sleep prevented by ExampleApp, powerd")
        XCTAssertEqual(s["hibernatefile"]?.value, "/var/vm/sleepimage")
        let f = SettingsChecker.check("Currently in use:\n standby 0\n sleep 0\n")
        XCTAssertEqual(Set(f.map(\.key)), ["standby", "sleep"])
        XCTAssertTrue(SettingsChecker.check("").isEmpty)
    }
}

final class StorageTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("lidlog-tests-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testSnapshotRoundTripAndCorruptLines() throws {
        let store = SnapshotStore(directory: dir)
        XCTAssertTrue(store.load().isEmpty)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        try store.append(BatterySnapshot(date: now, kind: .willSleep, charge: 90, onAC: false))
        try store.append(BatterySnapshot(date: now.addingTimeInterval(3600), kind: .didWake, charge: 88, onAC: false))
        // Corrupt and out-of-range lines are skipped.
        let handle = try FileHandle(forWritingTo: store.url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("{nonsense\n{\"date\":\"2027-01-15T08:00:00Z\",\"kind\":\"didWake\",\"charge\":500}\n".utf8))
        try handle.close()
        let loaded = store.load()
        XCTAssertEqual(loaded.count, 2)
        XCTAssertEqual(loaded.first?.charge, 90)
        let attrs = try FileManager.default.attributesOfItem(atPath: store.url.path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)
    }

    func testCompactDropsOldSnapshots() throws {
        let store = SnapshotStore(directory: dir)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        try store.append(BatterySnapshot(date: now.addingTimeInterval(-200 * 86_400), kind: .willSleep, charge: 1, onAC: nil))
        try store.append(BatterySnapshot(date: now, kind: .willSleep, charge: 2, onAC: nil))
        store.compact(now: now)
        XCTAssertEqual(store.load().map(\.charge), [2])
    }

    func testSnapshotsReplaceLogReadings() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let night = Night(start: start, end: start.addingTimeInterval(8 * 3600), sleepReason: "Clamshell Sleep",
                          wakeReason: "lid", endedBy: .userWake, startCharge: 95, endCharge: 95, sawAC: false,
                          sawBattery: true, darkWakes: [])
        let snaps = [
            BatterySnapshot(date: start.addingTimeInterval(-5), kind: .willSleep, charge: 93, onAC: false),
            BatterySnapshot(date: start.addingTimeInterval(8 * 3600 + 3), kind: .didWake, charge: 89, onAC: false),
            BatterySnapshot(date: start.addingTimeInterval(4 * 3600), kind: .didWake, charge: 50, onAC: false),
        ]
        let n = NightBuilder().applying(snaps, to: [night])[0]
        XCTAssertEqual(n.startCharge, 93)
        XCTAssertEqual(n.endCharge, 89)
        XCTAssertEqual(n.batteryLost, 4)
        XCTAssertEqual(n.startSource, .recorder)
        XCTAssertEqual(n.drainPerHour ?? 0, 0.5, accuracy: 0.001)
    }

    func testArchiveMergeKeepsRecorderReadings() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let now = start.addingTimeInterval(86_400)
        let archive = NightArchive(directory: dir)
        var recorded = Night(start: start, end: start.addingTimeInterval(3600), sleepReason: "x", wakeReason: "lid",
                             endedBy: .userWake, startCharge: 90, endCharge: 85, startSource: .recorder,
                             endSource: .recorder, sawAC: false, sawBattery: true, darkWakes: [])
        archive.merge([recorded], now: now)
        recorded.startCharge = 95
        recorded.startSource = .log
        recorded.endSource = .log
        let merged = archive.merge([recorded], now: now)
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].startCharge, 90)
        XCTAssertEqual(archive.load().count, 1)
        // Old nights age out.
        XCTAssertTrue(archive.merge([], now: start.addingTimeInterval(400 * 86_400)).isEmpty)
    }

    func testCorruptArchiveIsIgnored() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("garbage".utf8).write(to: dir.appendingPathComponent("nights.json"))
        XCTAssertTrue(NightArchive(directory: dir).load().isEmpty)
    }
}

final class ReportTests: XCTestCase {
    let f = ReportFormatter(timeZone: TimeZone(identifier: "America/Denver")!, locale: Locale(identifier: "en_US"))

    func testDemoReportsHaveNoEmDashes() {
        let nights = DemoData.nights(now: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(nights.count, 7)
        for n in nights {
            let all = f.text(for: n) + f.markdown(for: n) + f.headline(n)
            XCTAssertFalse(all.contains("\u{2014}"))
        }
        let week = f.markdown(week: nights, endingAt: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertTrue(week.contains("| Night |"))
        XCTAssertFalse(week.contains("\u{2014}"))
    }

    func testHeadlines() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let n = Night(start: start, end: start.addingTimeInterval(9 * 3600), sleepReason: "Clamshell Sleep",
                      wakeReason: "lid", endedBy: .userWake, startCharge: 90, endCharge: 84, sawAC: false,
                      sawBattery: true,
                      darkWakes: [DarkWakeEvent(date: start.addingTimeInterval(60), reason: "wifibt/", seconds: 30)])
        XCTAssertEqual(f.headline(n), "Lost 6% in 9 h asleep, with 1 dark wake, mostly Wi-Fi or Bluetooth chip.")
        XCTAssertEqual(f.verdict(n), "That is normal for a MacBook asleep. These numbers come from the power log, which can lag during sleep.")
        XCTAssertEqual(f.duration(59), "59 sec")
        XCTAssertEqual(f.duration(3600 + 120), "1 h 2 min")
    }

    func testMarkdownEscapesTableCells() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let n = Night(start: start, end: start.addingTimeInterval(3600), sleepReason: "x", wakeReason: "a|b",
                      endedBy: .interrupted, startCharge: 50, endCharge: 49, sawAC: false, sawBattery: true,
                      darkWakes: [DarkWakeEvent(date: start, reason: "weird|reason*`", seconds: 3)])
        let md = f.markdown(for: n)
        XCTAssertTrue(md.contains("weird\\|reason"))
        XCTAssertFalse(md.contains("| weird|reason"))
    }

    func testNightOfCountsEarlyMorningAsPreviousNight() {
        let start = PMSetLogParser.parseDate("2026-01-08 00:30:00 -0700")!
        let n = Night(start: start, end: start.addingTimeInterval(3600), sleepReason: "", wakeReason: "",
                      endedBy: .userWake, startCharge: nil, endCharge: nil, sawAC: false, sawBattery: true,
                      darkWakes: [])
        XCTAssertEqual(f.nightOf(n), "Wed, Jan 7")
    }

    func testWeekSummary() {
        let nights = DemoData.nights(now: Date(timeIntervalSince1970: 1_800_000_000))
        let s = WeekSummary(nights: nights)
        XCTAssertEqual(s.batteryNights.count, 6, "the AC night is excluded from drain averages")
        XCTAssertNotNil(s.averageDrainPerHour)
        XCTAssertNil(WeekSummary(nights: []).averageDrainPerHour)
    }

    func testParsePerformance() throws {
        // About 30 MB of mostly Assertions lines, like a real log, should parse quickly.
        let assertion = "2026-12-09 16:24:59 -0700 Assertions          \tPID 432(coreaudiod) Released PreventUserIdleSystemSleep \"com.apple.audio.context100508.preventuseridlesleep\" 00:05:08  id:0x0x1000092f0 [System: PrevIdle PrevDisp DeclUser kDisp]\n"
        let big = String(repeating: assertion, count: 150_000)
        let t0 = Date()
        let r = PMSetLogParser().parse(big)
        let elapsed = Date().timeIntervalSince(t0)
        XCTAssertEqual(r.events.count, 0)
        XCTAssertLessThan(elapsed, 10, "parsing took \(elapsed) s")
    }
}

final class FailurePathTests: XCTestCase {
    func testPMSetMissingFailingAndEmpty() {
        XCTAssertThrowsError(try PMSet.run(.log, executable: "/nonexistent/pmset")) {
            XCTAssertEqual($0 as? LidlogError, .pmsetMissing)
        }
        XCTAssertThrowsError(try PMSet.run(.log, executable: "/usr/bin/false")) {
            XCTAssertEqual($0 as? LidlogError, .pmsetFailed(status: 1))
        }
        XCTAssertThrowsError(try PMSet.run(.log, executable: "/usr/bin/true")) {
            XCTAssertEqual($0 as? LidlogError, .emptyOutput)
        }
    }

    func testRealPMSetSettingsRuns() throws {
        // pmset -g is cheap and exists on every Mac.
        let text = try PMSet.run(.settings)
        XCTAssertTrue(text.contains("sleep"))
    }

    func testLoaderWithEmptyLogReportsCleanly() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lidlog-loader-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let loader = Loader(snapshots: SnapshotStore(directory: dir), archive: NightArchive(directory: dir),
                            useArchive: false)
        let r = loader.loadNights(logText: "PM ASL data store: /var/log/powermanagement\n")
        XCTAssertTrue(r.nights.isEmpty)
        XCTAssertNotNil(r.error)
    }

    func testBatteryStateDoesNotCrash() {
        let s = BatteryState.current()
        if let c = s.charge { XCTAssertTrue((0...100).contains(c)) }
        if !s.hasBattery { XCTAssertNil(s.charge) }
    }

    func testNoBatteryNightReadsCleanly() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let n = Night(start: start, end: start.addingTimeInterval(8 * 3600), sleepReason: "Idle Sleep",
                      wakeReason: "HID", endedBy: .userWake, startCharge: nil, endCharge: nil, sawAC: false,
                      sawBattery: false, darkWakes: [])
        XCTAssertNil(n.batteryLost)
        XCTAssertEqual(ReportFormatter().headline(n), "Asleep 8 h with no dark wakes. No battery readings for this one.")
    }
}
