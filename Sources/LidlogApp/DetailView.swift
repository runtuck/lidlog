import Charts
import LidlogCore
import SwiftUI

struct DetailView: View {
    @Bindable var model: AppModel
    var isSnapshot = false

    var body: some View {
        Group {
            if isSnapshot {
                snapshotBody
            } else {
                tabs
            }
        }
        .tint(.lidlog)
    }

    @ViewBuilder
    private var snapshotBody: some View {
        switch model.detailTab {
        case .nights: NightsTab(model: model)
        case .live: LiveTab(model: model)
        case .settings: SettingsCheckTab(model: model)
        case .about: AboutTab(model: model)
        }
    }

    private var tabs: some View {
        TabView(selection: $model.detailTab) {
            NightsTab(model: model)
                .tabItem { Label("Nights", systemImage: "moon.zzz") }
                .tag(AppModel.DetailTab.nights)
            LiveTab(model: model)
                .tabItem { Label("Right Now", systemImage: "bolt.badge.clock") }
                .tag(AppModel.DetailTab.live)
            SettingsCheckTab(model: model)
                .tabItem { Label("Settings Check", systemImage: "checklist") }
                .tag(AppModel.DetailTab.settings)
            AboutTab(model: model)
                .tabItem { Label("About", systemImage: "info.circle") }
                .tag(AppModel.DetailTab.about)
        }
        .frame(minWidth: 820, minHeight: 560)
    }
}

// MARK: - Nights

struct NightsTab: View {
    @Bindable var model: AppModel

    var body: some View {
        if model.history.isEmpty {
            Group {
                if model.state == nil {
                    EmptyStateView(symbol: "moon.zzz", title: "Reading the power log…", message: "One moment.")
                } else if let e = model.state?.logError {
                    EmptyStateView(symbol: "exclamationmark.triangle", title: "Could not read the power log",
                                   message: e, actionTitle: "Try Again") { model.reload() }
                } else {
                    EmptyStateView(symbol: "moon.zzz", title: "No sleep periods yet",
                                   message: "Close the lid for a while and come back. Lidlog keeps up to 180 days of history.")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HSplitView {
                sidebar.frame(minWidth: 230, idealWidth: 250, maxWidth: 320)
                detail.frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var sidebar: some View {
        List(selection: Binding<Date?>(
            get: { model.showWeek ? nil : model.selectedNight },
            set: { model.selectedNight = $0; if $0 != nil { model.showWeek = false } })) {
            Section {
                Button {
                    model.showWeek = true
                    model.selectedNight = nil
                } label: {
                    Label("Last 7 Days", systemImage: "calendar")
                        .fontWeight(model.showWeek ? .semibold : .regular)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Last 7 Days")
            }
            Section("Sleep periods") {
                ForEach(model.history) { night in
                    NightListRow(night: night, formatter: model.formatter).tag(Optional(night.id))
                }
            }
        }
        .listStyle(.sidebar)
    }

    @ViewBuilder
    private var detail: some View {
        if model.showWeek {
            WeekDetail(model: model)
        } else if let night = model.selected {
            NightDetail(model: model, night: night)
        } else {
            EmptyStateView(symbol: "sidebar.left", title: "Pick a night", message: "Choose a sleep period on the left.")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct NightListRow: View {
    let night: Night
    let formatter: ReportFormatter

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(formatter.nightOf(night)).font(.body.weight(.medium)).foregroundStyle(.primary)
            HStack(spacing: 6) {
                Text("\(formatter.time(night.start)), \(formatter.duration(night.duration))")
                Spacer()
                Text(night.lostText(formatter)).monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

struct NightDetail: View {
    @Bindable var model: AppModel
    let night: Night

    var body: some View {
        let f = model.formatter
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(f.span(night)).font(.subheadline).foregroundStyle(.secondary)
                        Text(f.headline(night)).font(.title2.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        if let v = f.verdict(night) { Text(v).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    if model.isDemo { DemoBadge() }
                    Menu {
                        Button("Save as Markdown…") { model.save(.night, night: night) }
                        Button("Copy as Markdown") { model.copy(.night, night: night) }
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                    .fixedSize()
                    .accessibilityLabel("Export")
                }

                HStack(spacing: 10) {
                    StatTile(title: "Battery lost", value: night.lostText(f),
                             detail: night.startCharge.flatMap { s in night.endCharge.map { "\(s)% to \($0)%" } },
                             symbol: "battery.50", tint: .green)
                    StatTile(title: "Per hour", value: night.rateText(f), detail: f.duration(night.duration),
                             symbol: "speedometer", tint: .orange)
                    StatTile(title: "Dark wakes", value: "\(night.darkWakeCount)",
                             detail: night.reachedDeepSleep ? "Reached deep sleep" : nil,
                             symbol: "moon.stars", tint: .indigo)
                    StatTile(title: "Awake in dark", value: f.shortAwake(night.secondsAwake),
                             detail: f.endText(night), symbol: "eye", tint: .teal)
                }

                if let message = model.exportMessage {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }

                DrainChart(night: night, model: model)

                let reasons = night.topReasons(catalog: model.catalog, limit: 8)
                if !reasons.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("What woke it").font(.headline)
                        ForEach(reasons) { r in
                            ReasonRow(count: r, formatter: f)
                            if r.id != reasons.last?.id { Divider() }
                        }
                    }
                }

                if !night.darkWakes.isEmpty {
                    WakeTable(model: model, night: night)
                }

                sourceNote
            }
            .padding(20)
        }
    }

    private var sourceNote: some View {
        let recorder = night.startSource == .recorder || night.endSource == .recorder
        let text = recorder
            ? "Battery readings recorded by Lidlog at sleep and wake. Wake details from the macOS power log."
            : night.staleLogReading
            ? "The macOS power log showed the same charge all night, so there is no real battery reading for this one. Lidlog records its own readings from now on."
            : "Battery readings from the macOS power log, which can lag by a few percent. Lidlog records its own readings from now on."
        return Text(text)
            .font(.caption)
            .foregroundStyle(.tertiary)
    }
}

/// Battery over the night, with each wake underneath on its own lane.
struct DrainChart: View {
    let night: Night
    @Bindable var model: AppModel

    struct Point: Identifiable {
        var id: Date { date }
        var date: Date
        var charge: Int
    }

    struct WakeMark: Identifiable {
        var id: String
        var date: Date
        var lane: String
        var key: String
        var seconds: Int
    }

    var points: [Point] {
        var p: [Point] = []
        if let s = night.startCharge { p.append(Point(date: night.start, charge: s)) }
        for w in night.darkWakes { if let c = w.charge { p.append(Point(date: w.date, charge: c)) } }
        if let e = night.endCharge { p.append(Point(date: night.end, charge: e)) }
        return p
    }

    var wakes: [WakeMark] {
        let top = night.topReasons(catalog: model.catalog, limit: 4).map(\.reason.key)
        return night.darkWakes.map { w in
            let r = model.explain(w)
            let lane = top.contains(r.key) ? r.title : "Other"
            return WakeMark(id: w.id, date: w.date, lane: lane, key: top.contains(r.key) ? r.key : "other", seconds: w.seconds)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Through the night").font(.headline)
            if !night.onPowerAllNight, points.count >= 2 {
                let lo = max(0, (points.map(\.charge).min() ?? 0) - 3)
                let hi = min(100, (points.map(\.charge).max() ?? 100) + 1)
                Chart(points) { p in
                    AreaMark(x: .value("Time", p.date), yStart: .value("Floor", lo), yEnd: .value("Battery", p.charge))
                        .foregroundStyle(.linearGradient(colors: [.green.opacity(0.25), .green.opacity(0.02)],
                                                         startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Time", p.date), y: .value("Battery", p.charge))
                        .foregroundStyle(.green)
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                }
                .chartYScale(domain: lo...max(hi, lo + 2))
                .chartYAxis { AxisMarks(position: .leading) { v in
                    AxisGridLine()
                    AxisValueLabel { if let n = v.as(Int.self) { Text("\(n)%") } }
                } }
                .chartXScale(domain: night.start...max(night.end, night.start.addingTimeInterval(60)))
                .frame(height: 150)
                .accessibilityLabel("Battery during the night")
                .accessibilityValue(model.formatter.headline(night))
            } else {
                Text(night.onPowerAllNight ? "Plugged in all night, so there is no drain to chart."
                     : "Not enough battery readings to chart this one.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            if !wakes.isEmpty {
                Chart(wakes) { w in
                    PointMark(x: .value("Time", w.date), y: .value("Reason", w.lane))
                        .symbolSize(CGFloat(min(220, 30 + w.seconds * 3)))
                        .foregroundStyle(ReasonPalette.color(for: w.key))
                        .opacity(0.8)
                        .accessibilityLabel(w.lane)
                        .accessibilityValue("\(model.formatter.time(w.date)), awake \(model.formatter.shortAwake(w.seconds))")
                }
                .chartXScale(domain: night.start...max(night.end, night.start.addingTimeInterval(60)))
                .chartYAxis { AxisMarks(position: .leading) }
                .frame(height: CGFloat(max(2, Set(wakes.map(\.lane)).count)) * 30 + 30)
                .accessibilityLabel("Wakes during the night by reason")
                Text("Each dot is one wake. Bigger dots stayed awake longer.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct WakeTable: View {
    @Bindable var model: AppModel
    let night: Night
    @State private var expanded = false

    var body: some View {
        let f = model.formatter
        let rows = expanded ? night.darkWakes : Array(night.darkWakes.prefix(12))
        VStack(alignment: .leading, spacing: 6) {
            Text("Every wake").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                GridRow {
                    Text("Time"); Text("Awake"); Text("Reason"); Text("Battery")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                ForEach(rows) { w in
                    let r = model.explain(w)
                    GridRow {
                        Text(f.time(w.date)).monospacedDigit()
                        Text(f.shortAwake(w.seconds)).monospacedDigit()
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.title + (w.isFullWake ? " (full wake)" : ""))
                            Text(w.requestedBy?.label ?? w.reason)
                                .font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                .textSelection(.enabled)
                        }
                        Text(w.charge.map { "\($0)%" } ?? "").monospacedDigit()
                    }
                    .font(.callout)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(wakeLabel(w, r, f))
                }
            }
            if night.darkWakes.count > 12 {
                Button(expanded ? "Show fewer" : "Show all \(night.darkWakes.count)") { expanded.toggle() }
                    .buttonStyle(.link)
            }
        }
    }
}

/// One spoken line per wake: time, how long it was awake, the reason (with the raw text) and the battery.
private func wakeLabel(_ w: DarkWakeEvent, _ r: ExplainedReason, _ f: ReportFormatter) -> String {
    var parts = [f.time(w.date), "awake \(f.shortAwake(w.seconds))", r.title + (w.isFullWake ? ", full wake" : "")]
    let raw = w.requestedBy?.label ?? w.reason
    if !raw.isEmpty, raw != r.title { parts.append("raw: \(raw)") }
    if let c = w.charge { parts.append("battery \(c)%") }
    return parts.joined(separator: ", ")
}

struct WeekDetail: View {
    @Bindable var model: AppModel

    var body: some View {
        let f = model.formatter
        let week = (model.state?.nights ?? []).within(days: 7, of: model.state?.loadedAt ?? Date()).visible()
            .filter { $0.endedBy != .ongoing }.sorted { $0.start < $1.start }
        let summary = WeekSummary(nights: week)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Last 7 days").font(.subheadline).foregroundStyle(.secondary)
                        Text(week.isEmpty ? "No sleep periods in the last 7 days." : f.weekHeadline(summary))
                            .font(.title2.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if model.isDemo { DemoBadge() }
                    Menu {
                        Button("Save as Markdown…") { model.save(.week) }
                        Button("Copy as Markdown") { model.copy(.week) }
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                    .fixedSize()
                    .accessibilityLabel("Export")
                    .disabled(week.isEmpty)
                }
                if let message = model.exportMessage {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
                let bars = week.filter { $0.drainPerHour != nil }
                if !bars.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Drain per hour, by night").font(.headline)
                        Chart(bars) { n in
                            BarMark(x: .value("Night", f.nightOf(n) + (bars.filter { f.nightOf($0) == f.nightOf(n) }.count > 1 ? " " + f.time(n.start) : "")), y: .value("Percent per hour", n.drainPerHour ?? 0))
                                .foregroundStyle((n.drainPerHour ?? 0) >= 1.2 ? Color.orange : Color.green)
                                .accessibilityValue("\(f.percent(n.drainPerHour ?? 0)) percent per hour, \(n.darkWakeCount) dark wakes")
                        }
                        .chartYAxis { AxisMarks(position: .leading) { v in
                            AxisGridLine()
                            AxisValueLabel { if let d = v.as(Double.self) { Text("\(f.percent(d))%") } }
                        } }
                        .frame(height: 180)
                        Text("Green is normal (under about 1.2% an hour). Orange is worth a look.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                let reasons = Night.countReasons(week.flatMap(\.darkWakes), catalog: model.catalog, limit: 6)
                if !reasons.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Top wake reasons this week").font(.headline)
                        ForEach(reasons) { r in
                            ReasonRow(count: r, formatter: f)
                            if r.id != reasons.last?.id { Divider() }
                        }
                    }
                }
            }
            .padding(20)
        }
    }
}

// MARK: - Live

struct LiveTab: View {
    @Bindable var model: AppModel

    var body: some View {
        content.task {
            // While this tab is showing, refresh the live list every 30 seconds.
            while !Task.isCancelled {
                model.refreshLive()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private var content: some View {
        let f = model.formatter
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: model.isBlocked ? "cup.and.heat.waves.fill" : "checkmark.circle.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(model.isBlocked ? .orange : .green)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Can my Mac sleep right now?").font(.subheadline).foregroundStyle(.secondary)
                        Text(model.live?.headline ?? "Checking…").font(.title2.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Closing the lid on battery always puts a MacBook to sleep. These apps stop idle sleep while the lid is open, and some can keep the Mac awake with the lid closed on power.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if model.isDemo { DemoBadge() }
                    Button {
                        model.refreshLive()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .disabled(model.isRefreshingLive)
                    .accessibilityLabel("Refresh")
                }
                .accessibilityElement(children: .contain)

                if let live = model.live {
                    let blockers = live.blockers
                    if blockers.isEmpty {
                        Text("Nothing is holding your Mac awake.").foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(blockers) { a in
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: a.effect == .systemSleep ? "lock.fill" : "hand.raised.fill")
                                        .foregroundStyle(a.effect == .systemSleep ? .red : .orange)
                                        .frame(width: 18)
                                        .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(a.process)").font(.body.weight(.medium))
                                        Text(a.plainType).font(.callout)
                                        Text(verbatim: "\"\(a.name)\"\(a.heldSeconds.map { ", for \(f.duration(TimeInterval($0)))" } ?? ""). Process \(a.pid).")
                                            .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                                    }
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                    let others = live.assertions.filter { !$0.blocksSleep }
                    if !others.isEmpty {
                        DisclosureGroup("Other assertions (\(others.count)), which do not block sleep") {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(others) { a in
                                    Text("\(a.process): \(a.type), \"\(a.name)\"")
                                        .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                        }
                    }
                    Text("Lidlog never quits or changes these apps. Quit them yourself if you want your Mac to sleep.")
                        .font(.caption).foregroundStyle(.tertiary)
                } else if model.state != nil {
                    Text("Could not read current assertions from pmset.").foregroundStyle(.secondary)
                }
            }
            .padding(20)
        }
    }
}

// MARK: - Settings check

struct SettingsCheckTab: View {
    @Bindable var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Settings check").font(.subheadline).foregroundStyle(.secondary)
                        Text(model.warnings.isEmpty ? "Your power settings look good."
                             : "\(model.warnings.count) \(model.warnings.count == 1 ? "setting" : "settings") may cost you battery overnight.")
                            .font(.title2.weight(.semibold))
                    }
                    Spacer()
                    if model.isDemo { DemoBadge() }
                }
                ForEach(model.findings) { finding in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: finding.severity == .warning ? "exclamationmark.triangle.fill" : "info.circle")
                            .foregroundStyle(finding.severity == .warning ? .yellow : .secondary)
                            .frame(width: 18)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(finding.title).font(.body.weight(.medium))
                            Text(finding.detail).font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if let pane = finding.pane {
                                Button(pane.title) { model.open(pane) }.controlSize(.small).padding(.top, 2)
                                    .disabled(model.isDemo)
                            }
                        }
                    }
                    .accessibilityElement(children: .contain)
                    Divider()
                }
                Text("Lidlog only reads your settings with pmset -g. It never changes them.")
                    .font(.caption).foregroundStyle(.tertiary)

                CommandLineSection(model: model)
            }
            .padding(20)
        }
    }
}

/// Puts `lidlog` on your PATH: a link in ~/.local/bin to the copy inside this app. No admin password.
struct CommandLineSection: View {
    @Bindable var model: AppModel
    @State private var status: CLIInstaller.Status = .notInstalled
    @State private var message: String?
    @State private var copied = false

    private var installer: CLIInstaller { CLIInstaller(appBundle: Bundle.main.bundleURL) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Command-line tool").font(.headline)
            Text("Run the same reports in Terminal: lidlog, lidlog week, lidlog live. Lidlog links the tool into "
                 + "~/.local/bin in your home folder, so no admin password is needed, and it stays current when "
                 + "Lidlog updates.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                switch status {
                case .installed:
                    Label("Installed at ~/.local/bin/lidlog", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Spacer()
                    Button("Remove") { run { try installer.uninstall() } }
                        .disabled(model.isDemo)
                        .accessibilityLabel("Remove the command-line tool")
                case .blocked(let path):
                    Label("\(path) already exists and is not Lidlog's, so Lidlog leaves it alone.",
                          systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                default:
                    Button("Install Command-Line Tool") { run { try installer.install() } }
                        .disabled(model.isDemo)
                        .accessibilityLabel("Install command-line tool")
                    Spacer()
                }
            }
            if status == .installed {
                VStack(alignment: .leading, spacing: 4) {
                    Text("If Terminal says \"command not found\", add this line to ~/.zshrc and open a new window:")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Text(installer.pathLine)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                        Button(copied ? "Copied" : "Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(installer.pathLine, forType: .string)
                            copied = true
                        }
                        .controlSize(.small)
                        .accessibilityLabel("Copy the PATH line")
                    }
                }
            }
            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.top, 8)
        .onAppear { status = installer.status }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = installer.status
        }
    }

    private func run(_ action: () throws -> Void) {
        do {
            try action()
            message = nil
        } catch {
            message = error.localizedDescription
        }
        status = installer.status
        copied = false
    }
}

// MARK: - About

struct AboutTab: View {
    @Bindable var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "moon.zzz.fill").font(.system(size: 40)).foregroundStyle(.indigo)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading) {
                        Text("Lidlog").font(.largeTitle.weight(.semibold))
                        Text("Version \(model.currentVersion.description)")
                            .foregroundStyle(.secondary)
                    }
                }
                Text("Lidlog tells you how much battery your Mac lost while the lid was closed, how many times it woke in the dark, and what woke it.")
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Private by design").font(.headline)
                    Label("No accounts, no analytics. The only network request is the update check to GitHub, which you can turn off below.", systemImage: "wifi.slash")
                    Label("No admin password and no helper tools. It only reads pmset and the battery level.", systemImage: "lock.shield")
                    Label("History stays on this Mac in ~/Library/Application Support/Lidlog.", systemImage: "internaldrive")
                    Label("It never changes settings or quits apps.", systemImage: "hand.raised")
                }
                .font(.callout)
                UpdatesSection(model: model)
                HStack {
                    Button("Show Data Folder in Finder") {
                        let url = LidlogPaths.supportDirectory()
                        try? LidlogPaths.ensurePrivateDirectory(url)
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                    .disabled(model.isDemo)
                }
                if let n = model.state?.unparsedLines, n > 0 {
                    Text("\(n) power log lines could not be read and were skipped.").font(.caption).foregroundStyle(.secondary)
                }
                Text("MIT License. Not affiliated with Apple.").font(.caption).foregroundStyle(.secondary)
                Footer().padding(.top, 8)
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
        }
    }
}

/// Version, update check (automatic or on request) and one-click update, like Desk Deck's Updates section.
struct UpdatesSection: View {
    @Bindable var model: AppModel
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Updates").font(.headline)
            HStack(spacing: 10) {
                if let r = model.latestRelease, model.updateAvailable {
                    Label("Lidlog \(r.version.description) is available.", systemImage: "arrow.down.circle.fill")
                        .foregroundStyle(.tint)
                } else if let last = model.lastUpdateCheck, model.latestRelease != nil {
                    Text("Up to date. Last checked \(last.formatted(.relative(presentation: .named))).")
                        .foregroundStyle(.secondary)
                } else {
                    Text("You have version \(model.currentVersion.description).").foregroundStyle(.secondary)
                }
                Spacer()
                if model.isCheckingForUpdate || model.isInstallingUpdate { ProgressView().controlSize(.small) }
                Button("Check for Updates") { model.checkForUpdates() }
                    .disabled(model.isDemo || model.isCheckingForUpdate || model.isInstallingUpdate)
                if model.updateAvailable, let r = model.latestRelease {
                    Button("Update to \(r.version.description)…") { confirming = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.isInstallingUpdate)
                }
            }
            if let note = model.updateMessage {
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Toggle("Check for updates automatically (once a day)", isOn: $model.autoCheckUpdates)
                .disabled(model.isDemo)
            Text("A check is one request to GitHub for the latest release of runtuck/lidlog. Nothing about you or your Mac is sent. Updates are checked against their published SHA-256 before Lidlog replaces itself.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .confirmationDialog("Update Lidlog to \(model.latestRelease?.version.description ?? "")?", isPresented: $confirming) {
            Button("Update and Restart") { model.installUpdate() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Lidlog downloads the new version from GitHub, checks it, replaces itself and opens again.")
        }
    }
}
