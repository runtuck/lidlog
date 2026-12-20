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
    private var updateTimer: Timer?
    /// One network session for all update requests.
    private let updateTransport = URLSessionTransport()

    // MARK: Updates (see Updater.swift)
    private(set) var latestRelease: ReleaseInfo?
    private(set) var isCheckingForUpdate = false
    private(set) var isInstallingUpdate = false
    private(set) var updateMessage: String?
    private(set) var lastUpdateCheck: Date?
    var autoCheckUpdates: Bool {
        didSet { UserDefaults.standard.set(autoCheckUpdates, forKey: "autoCheckUpdates") }
    }
    let currentVersion = AppVersion(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
        ?? AppVersion(LidlogVersion.current)!
    /// Screenshots only: pretend a newer release is out (demo models make no network requests).
    func showUpdateForScreenshot() {
        guard isDemo else { return }
        let major = Int(currentVersion.description.split(separator: ".").first ?? "1") ?? 1
        let next = AppVersion("\(major + 1).0.0")!
        let base = "https://github.com/runtuck/lidlog/releases/"
        latestRelease = ReleaseInfo(version: next, pageURL: URL(string: base + "latest")!,
                                    appZip: URL(string: base + "latest")!, appZipName: "",
                                    appZipSize: 0, checksums: URL(string: base + "latest")!)
    }

    /// The new version is installed but this copy could not restart itself; don't offer the same update again.
    private(set) var restartPending = false
    private var isSaving = false
    var updateAvailable: Bool { !restartPending && (latestRelease.map { currentVersion < $0.version } ?? false) }

    var firstRunDismissed: Bool {
        didSet { UserDefaults.standard.set(firstRunDismissed, forKey: "firstRunDismissed") }
    }

    init(demo: Bool) {
        isDemo = demo
        formatter = ReportFormatter(catalog: .bundled)
        firstRunDismissed = demo || UserDefaults.standard.bool(forKey: "firstRunDismissed")
        // On by default, like Desk Deck. Off in Details > About.
        autoCheckUpdates = UserDefaults.standard.object(forKey: "autoCheckUpdates") as? Bool ?? true
        lastUpdateCheck = UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date
        if demo {
            state = DemoData.snapshot()
            hasRecorderData = true
            selectedNight = state?.history.lastNight?.id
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
        // The automatic update check runs at most once a day; this timer only asks whether a day has passed.
        updateTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.maybeCheckForUpdates() }
        }
        updateTimer?.tolerance = 600
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(20))
            self.maybeCheckForUpdates()
        }
    }

    // MARK: - Updates

    func maybeCheckForUpdates() {
        guard !isDemo, autoCheckUpdates, !isCheckingForUpdate else { return }
        // A check time in the future (the clock moved back) counts as due.
        if let last = lastUpdateCheck, last <= Date(), Date().timeIntervalSince(last) < UpdatePolicy.checkInterval { return }
        checkForUpdates(userInitiated: false)
    }

    func checkForUpdates(userInitiated: Bool = true) {
        guard !isDemo else {
            updateMessage = "Updates are not checked in demo mode."
            return
        }
        guard !isCheckingForUpdate else { return }
        isCheckingForUpdate = true
        if userInitiated { updateMessage = nil }
        let updater = Updater(transport: updateTransport, currentVersion: currentVersion)
        Task {
            do {
                let release = try await updater.latest()
                self.latestRelease = release
                self.lastUpdateCheck = Date()
                // Background checks stay silent: they only surface when an update exists.
                if userInitiated { self.updateMessage = updater.isNewer(release) ? nil : "Lidlog is up to date." }
            } catch {
                // Try again in an hour rather than a day.
                self.lastUpdateCheck = Date().addingTimeInterval(UpdatePolicy.retryAfterFailure - UpdatePolicy.checkInterval)
                if userInitiated {
                    self.updateMessage = (error as? URLError) != nil ? "Could not reach GitHub."
                        : "Could not check: \(error.localizedDescription)"
                }
            }
            UserDefaults.standard.set(self.lastUpdateCheck, forKey: "lastUpdateCheck")
            self.isCheckingForUpdate = false
        }
    }

    /// Downloads, verifies and installs the latest release, then relaunches. Opens the release page if anything fails.
    func installUpdate() {
        guard !isDemo, let release = latestRelease, updateAvailable, !isInstallingUpdate else { return }
        isInstallingUpdate = true
        updateMessage = "Downloading Lidlog \(release.version)…"
        let updater = Updater(transport: updateTransport, currentVersion: currentVersion)
        let target = Bundle.main.bundleURL
        Task {
            let installed: URL
            do {
                installed = try await Task.detached(priority: .userInitiated) {
                    try await updater.install(release, replacing: target)
                }.value
            } catch {
                self.isInstallingUpdate = false
                self.updateMessage = "\(error.localizedDescription) Opening the release page instead."
                NSWorkspace.shared.open(release.pageURL)
                return
            }
            do {
                self.updateMessage = "Restarting…"
                try Updater.relaunch(installed, afterPID: ProcessInfo.processInfo.processIdentifier)
                NSApp.terminate(nil)
            } catch {
                // The new version is already in place; only the automatic restart failed.
                self.isInstallingUpdate = false
                self.restartPending = true
                self.updateMessage = "Updated to \(release.version). Quit Lidlog and open it again to finish."
            }
        }
    }

    // MARK: - Derived

    var history: [Night] { state?.history ?? [] }
    /// The period the menu summarizes. Details opens on the same one, so both always agree.
    var lastNight: Night? { history.lastNight }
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
        let update = updateAvailable ? " Update available." : ""
        guard let live else { return "Lidlog." + update }
        return "Lidlog. " + live.headline + update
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
            if self.selectedNight == nil { self.selectedNight = self.lastNight?.id }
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
        guard !isSaving, let md = markdown(scope, night: night) else { return }
        isSaving = true
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText]
        let dayDate = scope == .week ? Date() : (night ?? selected ?? lastNight)?.start ?? Date()
        let day = ISO8601DateFormatter.string(from: dayDate,
                                              timeZone: .current, formatOptions: [.withFullDate])
        panel.nameFieldStringValue = scope == .week ? "Lidlog week \(day).md" : "Lidlog night \(day).md"
        panel.canCreateDirectories = true
        panel.collectionBehavior = [.managed, .fullScreenNone]
        // Like the details window: open on a desktop Space, not over a full-screen app.
        DockPresence.acquire()
        DispatchQueue.main.async { [weak self] in
            defer {
                DockPresence.release()
                self?.isSaving = false
            }
            NSApp.activate(ignoringOtherApps: true)
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do {
                try Data(md.utf8).write(to: url, options: [.atomic])
                self?.flash("Saved \(url.lastPathComponent).")
            } catch {
                self?.flash("Could not save: \(error.localizedDescription)")
            }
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
