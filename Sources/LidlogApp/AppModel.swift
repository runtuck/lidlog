import AppKit
import Foundation
import LidlogCore
import Observation
import ServiceManagement

/// App state. Everything slow (running pmset, parsing the log) happens off the main thread.
@MainActor
@Observable
final class AppModel {
    enum DetailTab: Hashable {
        case nights, live, settings, about
    }

    private(set) var state: LidlogState?
    private(set) var isLoading = false
    private(set) var isRefreshingLive = false
    var selectedNight: Night.ID?
    var showWeek = false
    var detailTab: DetailTab = .nights
    private(set) var loginItemMessage: String?
    private(set) var exportMessage: String?
    private(set) var hasRecorderData = false
    private(set) var loginItemStatus: SMAppService.Status = .notRegistered

    let isDemo: Bool
    let catalog = ReasonCatalog.bundled
    let formatter: ReportFormatter
    private let snapshotStore = SnapshotStore()
    private var watcher: SleepWatcher?
    private var liveTimer: Timer?
    private var fullTimer: Timer?
    private var pendingWakeRefresh: Task<Void, Never>?
    private var loadGeneration = 0
    private var wakeObserver: NSObjectProtocol?

    var firstRunDismissed: Bool {
        didSet { UserDefaults.standard.set(firstRunDismissed, forKey: "firstRunDismissed") }
    }

    init(demo: Bool) {
        isDemo = demo
        formatter = ReportFormatter(catalog: .bundled)
        firstRunDismissed = demo || UserDefaults.standard.bool(forKey: "firstRunDismissed")
        if demo {
            state = DemoData.snapshot()
            hasRecorderData = true
            selectedNight = state?.history.first?.id
            return
        }
        loginItemStatus = SMAppService.mainApp.status
        startRecorder()
        reload()
        // Icon and live list: every 60 seconds is plenty and costs almost nothing.
        liveTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshLive() }
        }
        liveTimer?.tolerance = 15
        // Full reload every 2 hours in case the app missed a wake notification.
        fullTimer = Timer.scheduledTimer(withTimeInterval: 2 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.reload() }
        }
        fullTimer?.tolerance = 600
    }

    // MARK: - Derived

    var history: [Night] { state?.history ?? [] }
    var lastNight: Night? { state?.nights.lastNight }
    var live: LiveReport? { state?.live }
    var findings: [SettingFinding] { state?.findings ?? [] }
    var warnings: [SettingFinding] { findings.filter { $0.severity == .warning } }
    var hasBattery: Bool { state?.battery.hasBattery ?? true }
    var isBlocked: Bool { !(live?.canSleep ?? true) }

    var selected: Night? {
        guard let id = selectedNight else { return nil }
        return history.first { $0.id == id }
    }

    var showFirstRunNote: Bool { !firstRunDismissed && !hasRecorderData }

    var menuBarSymbol: String { isBlocked ? "cup.and.heat.waves.fill" : "moon.zzz" }

    var menuBarHelp: String {
        guard let live else { return "Lidlog" }
        return "Lidlog. " + live.headline
    }

    // MARK: - Loading

    func reload() {
        guard !isDemo else {
            state = DemoData.snapshot()
            return
        }
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        let store = snapshotStore
        Task {
            let result = await Task.detached(priority: .utility) { () -> (LidlogState, Bool) in
                store.compact()
                let s = Loader(snapshots: store).loadAll()
                // Launch readings alone do not count: the first-run note stays until a real sleep is recorded.
                return (s, store.load().contains { $0.kind != .launch })
            }.value
            guard generation == self.loadGeneration else { return }
            self.state = result.0
            self.hasRecorderData = result.1
            self.isLoading = false
            if let id = self.selectedNight, !self.history.contains(where: { $0.id == id }) {
                self.selectedNight = nil
            }
            if self.selectedNight == nil { self.selectedNight = self.history.first?.id }
        }
    }

    func refreshLive() {
        guard !isDemo, !isRefreshingLive, state != nil else { return }
        isRefreshingLive = true
        Task {
            let live = await Task.detached(priority: .utility) { Loader().loadLive() }.value
            self.isRefreshingLive = false
            if let live { self.state?.live = live }
        }
    }

    // MARK: - Recorder

    private func startRecorder() {
        let watcher = SleepWatcher(store: snapshotStore)
        if watcher.start() {
            self.watcher = watcher
            watcher.record(.launch)
        }
        // Full wakes only. Dark wakes do not post this, so Lidlog stays idle through them.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.watcher?.record(.didWake)
                self?.scheduleWakeRefresh()
            }
        }
    }

    /// After a wake, give powerd a moment to write its log lines, then reload.
    private func scheduleWakeRefresh() {
        hasRecorderData = true
        pendingWakeRefresh?.cancel()
        pendingWakeRefresh = Task {
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            self.reload()
        }
    }

    // MARK: - Open at login

    var opensAtLogin: Bool {
        get { loginItemStatus == .enabled }
        set { setOpensAtLogin(newValue) }
    }

    var loginItemNeedsApproval: Bool { loginItemStatus == .requiresApproval }

    /// Re-reads the login item state, which can change in System Settings while Lidlog runs.
    func refreshLoginItemStatus() {
        guard !isDemo else { return }
        loginItemStatus = SMAppService.mainApp.status
    }

    func setOpensAtLogin(_ on: Bool) {
        guard !isDemo else { return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginItemMessage = SMAppService.mainApp.status == .requiresApproval
                ? "Approve Lidlog in System Settings > General > Login Items." : nil
        } catch {
            loginItemMessage = "Could not change Open at login: \(error.localizedDescription)"
        }
        refreshLoginItemStatus()
    }

    func openLoginItemsSettings() { SMAppService.openSystemSettingsLoginItems() }

    // MARK: - Export

    enum ExportScope { case night, week }

    func markdown(_ scope: ExportScope, night: Night? = nil) -> String? {
        switch scope {
        case .night:
            guard let n = night ?? selected ?? lastNight else { return nil }
            return formatter.markdown(for: n)
        case .week:
            return formatter.markdown(week: state?.nights ?? [])
        }
    }

    func copy(_ scope: ExportScope, night: Night? = nil) {
        guard let md = markdown(scope, night: night) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(md, forType: .string)
        flash("Copied to the clipboard.")
    }

    func save(_ scope: ExportScope, night: Night? = nil) {
        guard let md = markdown(scope, night: night) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText]
        let dayDate = scope == .week ? Date() : (night ?? selected ?? lastNight)?.start ?? Date()
        let day = ISO8601DateFormatter.string(from: dayDate,
                                              timeZone: .current, formatOptions: [.withFullDate])
        panel.nameFieldStringValue = scope == .week ? "Lidlog week \(day).md" : "Lidlog night \(day).md"
        panel.canCreateDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(md.utf8).write(to: url, options: [.atomic])
            flash("Saved \(url.lastPathComponent).")
        } catch {
            flash("Could not save: \(error.localizedDescription)")
        }
    }

    private func flash(_ message: String) {
        exportMessage = message
        Task {
            try? await Task.sleep(for: .seconds(3))
            if self.exportMessage == message { self.exportMessage = nil }
        }
    }

    func open(_ pane: SettingsPane) {
        NSWorkspace.shared.open(pane.url)
    }

    // MARK: - Lookups

    func explain(_ wake: DarkWakeEvent) -> ExplainedReason { Night.explain(wake, catalog: catalog) }
}
