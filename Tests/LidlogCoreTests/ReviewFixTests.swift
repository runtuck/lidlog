import Foundation
import XCTest
@testable import LidlogCore

/// Regression tests for bugs found in the 1.0.0 code and security reviews.
final class ReviewFixTests: XCTestCase {
    /// Builds a pmset log line: "2026-01-01 22:00:00 -0700 Sleep               <tab>message".
    func line(_ time: String, _ domain: String, _ message: String) -> String {
        let pad = domain.padding(toLength: 20, withPad: " ", startingAt: 0)
        return "2026-01-\(time) -0700 \(pad)\t\(message)"
    }

    func build(_ lines: [String]) -> [Night] {
        NightBuilder().build(PMSetLogParser().parse(lines.joined(separator: "\n")).events)
    }

    let sleep = "Entering Sleep state due to 'Clamshell Sleep': Using Batt"
    let maint = "Entering Sleep state due to 'Maintenance Sleep': Using Batt"

    // MARK: Night building

    func testFlatLogChargeIsNoReadingNotZeroDrain() {
        let nights = build([
            line("01 22:00:00", "Sleep", "\(sleep) (Charge:87%) 900 secs"),
            line("01 23:00:00", "DarkWake", "DarkWake from Deep Idle [CDNP] : due to wifibt/ Using BATT (Charge:87%) 30 secs"),
            line("01 23:00:30", "Sleep", "\(maint) (Charge:87%) 900 secs"),
            line("02 00:53:00", "Wake", "Wake from Deep Idle [CDNVA] : due to EC.LidOpen/Lid Open Using BATT (Charge:87%)"),
        ])
        let n = try! XCTUnwrap(nights.first)
        XCTAssertTrue(n.staleLogReading)
        XCTAssertNil(n.batteryLost)
        XCTAssertNil(n.drainPerHour)
        let f = ReportFormatter()
        XCTAssertTrue(f.headline(n).hasPrefix("The power log shows no drop over 2 h 53 min asleep"))
        XCTAssertTrue(f.verdict(n)?.contains("not a real reading") == true)
        XCTAssertNil(WeekSummary(nights: [n]).averageDrainPerHour)
    }

    func testFresherReadingAfterWakeIsUsed() {
        let nights = build([
            line("01 22:00:00", "Sleep", "\(sleep) (Charge:95%) 900 secs"),
            line("02 07:00:00", "Wake", "Wake from Deep Idle [CDNVA] : due to EC.LidOpen/Lid Open Using BATT (Charge:95%)"),
            line("02 07:08:00", "Sleep", "Entering Sleep state due to 'Idle Sleep': Using Batt (Charge:93%) 900 secs"),
        ])
        let n = try! XCTUnwrap(nights.first)
        XCTAssertEqual(n.endCharge, 93)
        XCTAssertEqual(n.batteryLost, 2)
        XCTAssertFalse(n.staleLogReading)
    }

    func testRotatedLogDoesNotInventAPartialNight() {
        let nights = build([
            line("01 03:00:00", "DarkWake", "DarkWake from Deep Idle [CDNP] : due to wifibt/ Using BATT (Charge:50%) 30 secs"),
            line("01 03:00:30", "Sleep", "\(maint) (Charge:50%) 900 secs"),
            line("01 07:00:00", "Wake", "Wake from Deep Idle [CDNVA] : due to lid/HID Activity Using BATT (Charge:49%)"),
        ])
        XCTAssertTrue(nights.isEmpty)
    }

    func testMissingDarkWakeLineDoesNotSplitTheNight() {
        let nights = build([
            line("01 22:00:00", "Sleep", "\(sleep) (Charge:90%) 900 secs"),
            line("02 01:00:30", "Sleep", "\(maint) (Charge:88%) 900 secs"),
            line("02 07:00:00", "Wake", "Wake from Deep Idle [CDNVA] : due to lid/HID Activity Using BATT (Charge:85%)"),
        ])
        XCTAssertEqual(nights.count, 1)
        XCTAssertTrue(nights[0].lidClosed)
        XCTAssertEqual(nights[0].startCharge, 90)
        XCTAssertEqual(nights[0].endedBy, .userWake)
    }

    func testFullWakeThatStaysAwakeIsNotYourWake() {
        let nights = build([
            line("01 22:00:00", "Sleep", "\(sleep) (Charge:90%) 900 secs"),
            line("02 06:00:00", "Wake", "Wake from Deep Idle [CDNVA] : due to rtc/UserWake Using BATT (Charge:85%)"),
        ])
        XCTAssertEqual(nights.first?.endedBy, .systemWake)
        XCTAssertTrue(ReportFormatter().endText(nights[0]).hasPrefix("Woke on its own"))
    }

    func testChargerPluggedInBeforeWakeStillMeasuresDrain() {
        let nights = build([
            line("01 22:00:00", "Sleep", "\(sleep) (Charge:90%) 900 secs"),
            line("02 02:00:00", "DarkWake", "DarkWake from Deep Idle [CDNP] : due to wifibt/ Using BATT (Charge:86%) 30 secs"),
            line("02 02:00:30", "Sleep", "\(maint) (Charge:86%) 900 secs"),
            line("02 06:00:00", "DarkWake", "DarkWake from Deep Idle [CDNP] : due to smc.sysState.Wake(0x70070000) USB-C_plug SMC.OutboxNotEmpty/ Using AC (Charge:84%) 30 secs"),
            line("02 06:01:00", "Wake", "Wake from Deep Idle [CDNVA] : due to lid/HID Activity Using AC (Charge:84%)"),
        ])
        let n = try! XCTUnwrap(nights.first)
        XCTAssertTrue(n.onPower)
        XCTAssertEqual(n.chargeAtPlugIn, 86)
        XCTAssertEqual(n.batteryLost, 4)
        XCTAssertEqual(try XCTUnwrap(n.drainPerHour), 0.5, accuracy: 0.001)
        XCTAssertTrue(ReportFormatter().headline(n).contains("before the charger went in"))
        let plug = try! XCTUnwrap(n.darkWakes.last)
        XCTAssertEqual(Night.explain(plug, catalog: .bundled).title, "Power adapter change")
    }

    func testDarkWakeAtEndOfLogKeepsReportedLength() {
        let nights = build([
            line("01 22:00:00", "Sleep", "\(sleep) (Charge:90%) 900 secs"),
            line("01 23:00:00", "DarkWake", "DarkWake from Deep Idle [CDNP] : due to wifibt/ Using BATT (Charge:89%) 45 secs"),
        ])
        XCTAssertEqual(nights.first?.darkWakes.first?.seconds, 45)
    }

    func testSameSecondEventsKeepLogOrder() {
        let events = PMSetLogParser().parse([
            line("01 22:00:00", "Sleep", "\(sleep) (Charge:90%) 900 secs"),
            line("02 06:00:00", "Wake", "Wake from Deep Idle [CDNVA] : due to lid/HID Activity Using BATT (Charge:85%)"),
            line("02 06:00:00", "Sleep", "\(sleep) (Charge:85%) 900 secs"),
        ].joined(separator: "\n")).events
        guard events.count == 3, case .wake = events[1], case .sleep = events[2] else {
            return XCTFail("order changed: \(events)")
        }
    }

    func testTimerWakeWithoutMatchingRequestNamesNoProcess() {
        let fired = WakeRequest(process: "dasd", request: "SleepService", info: nil)
        XCTAssertNil(NightBuilder.requester(for: "rtc/Maintenance", requests: [fired], fired: fired))
        XCTAssertEqual(NightBuilder.requester(for: "rtc/SleepService", requests: [fired], fired: fired), fired)
    }

    func testWakeIDsAreUniqueWithinASecond() {
        let d = Date(timeIntervalSince1970: 1_800_000_000)
        let a = DarkWakeEvent(date: d, reason: "wifibt/", seconds: 3)
        let b = DarkWakeEvent(date: d, reason: "rtc/UserWake", seconds: 0, isFullWake: true)
        XCTAssertNotEqual(a.id, b.id)
    }

    // MARK: Output safety

    func testMarkdownCannotBeInjectedFromTheLog() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let evil = "[click](https://example.com) <img src=x> # heading\nnew line"
        let n = Night(start: start, end: start.addingTimeInterval(3 * 3600), sleepReason: "Clamshell Sleep",
                      wakeReason: evil, endedBy: .interrupted, startCharge: 80, endCharge: 77, sawAC: false,
                      sawBattery: true, darkWakes: [DarkWakeEvent(date: start, reason: evil, seconds: 3)])
        let md = ReportFormatter().markdown(for: n)
        XCTAssertFalse(md.contains("[click](https"))
        XCTAssertFalse(md.replacingOccurrences(of: "\\<", with: "").contains("<img"))
        XCTAssertFalse(md.contains("\nnew line"))
        XCTAssertTrue(md.contains("\\[click\\]\\(https://example.com\\)"))
    }

    func testBootDetailIsCleaned() {
        let text = line("01 02:00:00", "Start", "Restart due to \u{1B}[31mred\u{07} text")
        let events = PMSetLogParser().parse(text).events
        guard case let .boot(_, detail) = try! XCTUnwrap(events.first) else { return XCTFail() }
        XCTAssertFalse(detail.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) })
    }

    func testHugeAssertionDurationIsRejected() {
        XCTAssertNil(AssertionsParser.parseDuration("99999999999999999999:00:00"))
        XCTAssertEqual(AssertionsParser.parseDuration("01:02:03"), 3723)
    }

    // MARK: Storage

    func testArchiveDropsOverlappingPartialNight() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func night(_ offset: TimeInterval, _ hours: Double) -> Night {
            Night(start: start.addingTimeInterval(offset), end: start.addingTimeInterval(offset + hours * 3600),
                  sleepReason: "x", wakeReason: "lid", endedBy: .userWake, startCharge: 90, endCharge: 80,
                  sawAC: false, sawBattery: true, darkWakes: [])
        }
        let merged = NightArchive.merged(existing: [night(0, 9)], fresh: [night(3 * 3600, 6)],
                                         now: start.addingTimeInterval(86_400), maxAge: 180 * 86_400)
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.start, start)
    }

    func testCompactKeepsFilePrivate() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lidlog-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SnapshotStore(directory: dir)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        try store.append(BatterySnapshot(date: now.addingTimeInterval(-200 * 86_400), kind: .willSleep, charge: 1, onAC: nil))
        try store.append(BatterySnapshot(date: now, kind: .willSleep, charge: 2, onAC: nil))
        store.compact(now: now)
        let fileMode = try FileManager.default.attributesOfItem(atPath: store.url.path)[.posixPermissions] as? Int
        let dirMode = try FileManager.default.attributesOfItem(atPath: dir.path)[.posixPermissions] as? Int
        XCTAssertEqual(fileMode, 0o600)
        XCTAssertEqual(dirMode, 0o700)
    }

    func testSavedLogIgnoresThisMacsReadings() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lidlog-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SnapshotStore(directory: dir)
        let start = try XCTUnwrap(PMSetLogParser.parseDate("2026-01-01 22:00:00 -0700"))
        try store.append(BatterySnapshot(date: start, kind: .willSleep, charge: 42, onAC: false))
        let text = [
            line("01 22:00:00", "Sleep", "\(sleep) (Charge:90%) 900 secs"),
            line("02 06:00:00", "Wake", "Wake from Deep Idle [CDNVA] : due to lid/HID Activity Using BATT (Charge:85%)"),
        ].joined(separator: "\n")
        let result = Loader(snapshots: store, archive: NightArchive(directory: dir), useArchive: false)
            .loadNights(logText: text)
        XCTAssertEqual(result.nights.first?.startCharge, 90)
        XCTAssertEqual(result.nights.first?.startSource, .log)
    }
}
