import Foundation

/// Everything the UI and CLI need in one value.
public struct LidlogState: Sendable {
    public var nights: [Night]
    public var live: LiveReport?
    public var findings: [SettingFinding]
    public var battery: BatteryState
    public var unparsedLines: Int
    public var logError: String?
    public var isDemo: Bool
    public var loadedAt: Date

    public init(nights: [Night], live: LiveReport?, findings: [SettingFinding], battery: BatteryState,
                unparsedLines: Int = 0, logError: String? = nil, isDemo: Bool = false, loadedAt: Date = Date()) {
        self.nights = nights
        self.live = live
        self.findings = findings
        self.battery = battery
        self.unparsedLines = unparsedLines
        self.logError = logError
        self.isDemo = isDemo
        self.loadedAt = loadedAt
    }

    /// Visible, finished nights, newest first.
    public var history: [Night] {
        nights.visible().filter { $0.endedBy != .ongoing }.sorted { $0.start > $1.start }
    }
}

/// Reads the power log and live state from the system. Blocking: call it off the main thread.
public struct Loader: Sendable {
    public var snapshots: SnapshotStore
    public var archive: NightArchive
    public var useArchive: Bool

    public init(snapshots: SnapshotStore = SnapshotStore(), archive: NightArchive = NightArchive(),
                useArchive: Bool = true) {
        self.snapshots = snapshots
        self.archive = archive
        self.useArchive = useArchive
    }

    public func loadNights(logText: String? = nil) -> (nights: [Night], unparsed: Int, error: String?) {
        loadNights(logData: logText.map { Data($0.utf8) })
    }

    /// `logData` is a saved `pmset -g log`; nil reads this Mac's log.
    public func loadNights(logData: Data?) -> (nights: [Night], unparsed: Int, error: String?) {
        var error: String?
        let parsed: PMSetLogParser.Result
        if let logData {
            parsed = PMSetLogParser().parse(data: logData)
        } else {
            do { parsed = PMSetLogParser().parse(data: try PMSet.runData(.log)) } catch { return fallback(error) }
        }
        let builder = NightBuilder()
        var nights = builder.build(parsed.events)
        // Lidlog's own readings belong to this Mac. Never lay them over a log read from a file.
        if logData == nil { nights = builder.applying(snapshots.load(), to: nights) }
        if useArchive { nights = archive.merge(nights) }
        if parsed.events.isEmpty { error = "The power log had no sleep or wake entries yet." }
        return (nights, parsed.unparsedLines, error)
    }

    private func fallback(_ error: Error) -> (nights: [Night], unparsed: Int, error: String?) {
        let archived = useArchive ? archive.load() : []
        return (archived, 0, errorText(error))
    }

    private func errorText(_ error: Error) -> String? {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    public func loadLive() -> LiveReport? {
        guard let text = try? PMSet.run(.assertions) else { return nil }
        return AssertionsParser.parse(text)
    }

    public func loadFindings() -> [SettingFinding] {
        guard let text = try? PMSet.run(.settings) else { return [] }
        return SettingsChecker.check(text)
    }

    public func loadAll() -> LidlogState {
        let n = loadNights()
        return LidlogState(nights: n.nights, live: loadLive(), findings: loadFindings(), battery: .current(),
                        unparsedLines: n.unparsed, logError: n.error)
    }
}
