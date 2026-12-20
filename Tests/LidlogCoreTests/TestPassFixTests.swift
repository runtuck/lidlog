import Foundation
import XCTest
@testable import LidlogCore

/// Regression tests for the issues found in the Dec 19 test pass.
final class TestPassFixTests: XCTestCase {
    let f = ReportFormatter(timeZone: TimeZone(secondsFromGMT: -7 * 3600)!, locale: Locale(identifier: "en_US"))

    func mixedNight() throws -> Night {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "mixed-wakes.log", withExtension: nil,
                                                  subdirectory: "Fixtures"))
        let parsed = PMSetLogParser().parse(data: try Data(contentsOf: url))
        let nights = NightBuilder().build(parsed.events).visible()
        XCTAssertEqual(nights.count, 1)
        return try XCTUnwrap(nights.first)
    }

    /// Dec 16, 1:25 PM: five scheduled background tasks and three Wi-Fi/Bluetooth wakes.
    func testSummaryBreakdownAndRowsAgree() throws {
        let night = try mixedNight()
        XCTAssertEqual(night.darkWakeCount, 8)
        let reasons = night.topReasons(catalog: f.catalog, limit: 8)
        XCTAssertEqual(reasons.map(\.reason.key), ["scheduled-task", "wifi-bluetooth"])
        XCTAssertEqual(reasons.map(\.count), [5, 3])
        // The breakdown covers every wake, and the headline names its first row.
        XCTAssertEqual(reasons.reduce(0) { $0 + $1.count }, night.darkWakeCount)
        XCTAssertTrue(f.headline(night).contains("8 dark wakes, mostly \(reasons[0].reason.title.lowercased())"),
                      f.headline(night))
        // Every wake row has a reason to show.
        for w in night.darkWakes {
            let r = Night.explain(w, catalog: f.catalog)
            XCTAssertFalse(r.title.isEmpty)
            XCTAssertNotEqual(r.title, "Unknown reason")
        }
        // The Markdown export agrees too.
        let md = f.markdown(for: night)
        XCTAssertTrue(md.contains("5"))
    }

    func testUnknownWakeShowsRawText() {
        let r = ReasonCatalog.bundled.explain("zz.someNewDriver 0x1")
        XCTAssertEqual(r.title, "zz.someNewDriver 0x1")
        XCTAssertEqual(ReasonCatalog.bundled.explain("   ").title, "Unknown reason")
    }

    func night(endingHoursAgo h: Double, length: Double, now: Date) -> Night {
        let end = now.addingTimeInterval(-h * 3600)
        return Night(start: end.addingTimeInterval(-length * 3600), end: end, sleepReason: "Clamshell Sleep",
                     wakeReason: "lid", endedBy: .userWake, startCharge: 90, endCharge: 88, sawAC: false,
                     sawBattery: true, darkWakes: [])
    }

    /// A local (UTC-7) date.
    func local(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        var c = DateComponents(year: y, month: m, day: d, hour: h, minute: min)
        c.timeZone = TimeZone(secondsFromGMT: -7 * 3600)
        return Calendar(identifier: .gregorian).date(from: c)!
    }

    func testPeriodLabelIsHonest() {
        // Morning, the day after a normal night.
        let morning = local(2026, 12, 17, 9)
        XCTAssertEqual(f.periodLabel(night(endingHoursAgo: 2, length: 8, now: morning), now: morning), "Last night")
        // Late evening, same night (ended 7 AM, now 11 PM).
        let evening = local(2026, 12, 17, 23)
        XCTAssertEqual(f.periodLabel(night(endingHoursAgo: 16, length: 8, now: evening), now: evening), "Last night")
        // Ended 20 hours ago: too old for "last night".
        XCTAssertEqual(f.periodLabel(night(endingHoursAgo: 20, length: 8, now: evening), now: evening),
                       "Last sleep, 20 hours ago")
        // A long afternoon nap is not last night.
        XCTAssertEqual(f.periodLabel(night(endingHoursAgo: 3, length: 2.5, now: evening), now: evening),
                       "Last sleep, 3 hours ago")
        XCTAssertEqual(f.periodLabel(night(endingHoursAgo: 0.2, length: 0.5, now: evening), now: evening),
                       "Last sleep, just now")
        XCTAssertEqual(f.periodLabel(night(endingHoursAgo: 1, length: 0.5, now: evening), now: evening),
                       "Last sleep, 1 hour ago")
        // Calendar days, not 24 hour blocks: ended Dec 16 at 1 AM, now Dec 17 at 11 PM is yesterday; Dec 15 is 2 days.
        XCTAssertEqual(f.periodLabel(night(endingHoursAgo: 46, length: 8, now: evening), now: evening),
                       "Last sleep, yesterday")
        XCTAssertEqual(f.periodLabel(night(endingHoursAgo: 50, length: 8, now: evening), now: evening),
                       "Last sleep, 2 days ago")
        // The Dec 19 case: a 15 hour sleep that ended Dec 16, 12:42 PM, seen on Dec 19.
        let dec19 = local(2026, 12, 19, 16)
        let old = Night(start: local(2026, 12, 15, 21, 37), end: local(2026, 12, 16, 12, 42),
                        sleepReason: "Clamshell Sleep", wakeReason: "lid", endedBy: .userWake, startCharge: 90,
                        endCharge: 88, sawAC: false, sawBattery: true, darkWakes: [])
        XCTAssertEqual(f.periodLabel(old, now: dec19), "Last sleep, 3 days ago")
        XCTAssertEqual(f.periodLabel(old, now: local(2026, 12, 16, 18)), "Last night")
        // An end time in the future (clock change) does not crash.
        XCTAssertFalse(f.periodLabel(old, now: local(2026, 12, 15, 0)).isEmpty)
    }

    /// The menu and Details pick the same "latest" period: the most recent long sleep, else the most recent one.
    func testLatestPeriodIsTheSameEverywhere() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let long = night(endingHoursAgo: 72, length: 15, now: now)
        let nap = night(endingHoursAgo: 70, length: 1.9, now: now)
        let state = LidlogState(nights: [long, nap], live: nil, findings: [], battery: BatteryState(hasBattery: true, charge: 80, onAC: false))
        XCTAssertEqual(state.nights.lastNight?.id, long.id)
        XCTAssertEqual(state.history.lastNight?.id, long.id)
        XCTAssertEqual(state.history.first?.id, nap.id)  // the list is newest first; the default selection is not
    }
}

final class PanelPlacementTests: XCTestCase {
    // A 1512x982 laptop screen with a 37 pt menu bar (AppKit coordinates: origin bottom left).
    let laptop = PanelPlacement.Screen(frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                       visible: CGRect(x: 0, y: 0, width: 1512, height: 945))
    let external = PanelPlacement.Screen(frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
                                         visible: CGRect(x: 1512, y: 0, width: 2560, height: 1415))
    let size = CGSize(width: 360, height: 620)

    func inside(_ r: CGRect, _ s: PanelPlacement.Screen, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(s.visible.contains(r), "\(r) not inside \(s.visible)", file: file, line: line)
    }

    func testUnderTheIcon() {
        let icon = CGRect(x: 1200, y: 945, width: 30, height: 37)
        let r = PanelPlacement.frame(size: size, anchor: icon, screens: [laptop], mouse: .zero)
        XCTAssertEqual(r.midX, icon.midX, accuracy: 1)
        XCTAssertEqual(r.maxY, 945 - 4, accuracy: 1)
        inside(r, laptop)
    }

    func testIconAtTheRightEdgeIsClamped() {
        let icon = CGRect(x: 1490, y: 945, width: 22, height: 37)
        let r = PanelPlacement.frame(size: size, anchor: icon, screens: [laptop], mouse: .zero)
        inside(r, laptop)
        XCTAssertEqual(r.maxX, 1512 - 8, accuracy: 1)
    }

    /// The Dec 19 case: the icon hidden by a menu bar manager. Never bottom left, never off screen.
    func testHiddenIconFallsBackToTopRight() {
        for anchor in [CGRect(x: -3000, y: -40, width: 30, height: 37),   // pushed off screen
                       CGRect(x: 8, y: 0, width: 30, height: 37),          // parked at the bottom
                       CGRect(x: 0, y: 0, width: 0, height: 0), nil] {
            let r = PanelPlacement.frame(size: size, anchor: anchor, screens: [laptop],
                                         mouse: CGPoint(x: 700, y: 500))
            inside(r, laptop)
            XCTAssertEqual(r.maxY, 945 - 4, accuracy: 1, "\(String(describing: anchor))")
            XCTAssertEqual(r.maxX, 1512 - 8, accuracy: 1, "\(String(describing: anchor))")
        }
    }

    func testHiddenIconUsesTheScreenWithThePointer() {
        let r = PanelPlacement.frame(size: size, anchor: nil, screens: [laptop, external],
                                     mouse: CGPoint(x: 2000, y: 700))
        inside(r, external)
    }

    /// Auto-hiding menu bar or a full-screen app: the visible area reaches the top, the icon still counts.
    func testIconWithAutoHidingMenuBar() {
        let full = PanelPlacement.Screen(frame: laptop.frame, visible: laptop.frame)
        let icon = CGRect(x: 1200, y: 945, width: 30, height: 37)
        let r = PanelPlacement.frame(size: size, anchor: icon, screens: [full], mouse: .zero)
        XCTAssertEqual(r.midX, icon.midX, accuracy: 1)
        XCTAssertEqual(r.maxY, 945 - 4, accuracy: 1)  // under the menu bar that slid in, not over it
        inside(r, full)
    }

    func testTallContentShrinksToFit() {
        let r = PanelPlacement.frame(size: CGSize(width: 360, height: 5000),
                                     anchor: CGRect(x: 600, y: 945, width: 30, height: 37), screens: [laptop],
                                     mouse: .zero)
        inside(r, laptop)
    }
}
