import Foundation

/// A battery reading the recorder took at a sleep or wake.
public struct BatterySnapshot: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case willSleep
        case didWake
        case launch
    }

    public var date: Date
    public var kind: Kind
    public var charge: Int?
    public var onAC: Bool?

    public init(date: Date, kind: Kind, charge: Int?, onAC: Bool?) {
        self.date = date
        self.kind = kind
        self.charge = charge
        self.onAC = onAC
    }
}

/// Lidlog's private folder: `~/Library/Application Support/Lidlog`.
public enum LidlogPaths {
    public static func supportDirectory(fileManager: FileManager = .default) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Lidlog", isDirectory: true)
    }
}

/// Append-only JSON Lines file of battery snapshots, trimmed to the last 90 days.
public final class SnapshotStore: @unchecked Sendable {
    public let url: URL
    private let lock = NSLock()
    private let maxAge: TimeInterval = 90 * 86_400
    private let maxBytes = 5 * 1024 * 1024

    public init(directory: URL = LidlogPaths.supportDirectory()) {
        self.url = directory.appendingPathComponent("snapshots.jsonl")
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    public func append(_ snapshot: BatterySnapshot) throws {
        lock.lock()
        defer { lock.unlock() }
        try ensureDirectory()
        var line = try Self.encoder.encode(snapshot)
        line.append(10)
        if FileManager.default.fileExists(atPath: url.path) {
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
        } else {
            try line.write(to: url, options: [.atomic])
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }

    /// Reads all snapshots. Corrupt lines are skipped.
    public func load() -> [BatterySnapshot] {
        lock.lock()
        defer { lock.unlock() }
        return loadUnlocked()
    }

    private func loadUnlocked() -> [BatterySnapshot] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return data.split(separator: 10).compactMap { try? Self.decoder.decode(BatterySnapshot.self, from: $0) }
            .filter { snapshot in
                // Validate: charge in range, date not absurd.
                if let c = snapshot.charge, !(0...100).contains(c) { return false }
                return snapshot.date.timeIntervalSince1970 > 1_000_000_000
            }
    }

    /// Drops entries older than 90 days, or rewrites if the file grew too large.
    public func compact(now: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? Int) ?? 0
        let all = loadUnlocked()
        let kept = all.filter { now.timeIntervalSince($0.date) < maxAge }
        guard kept.count < all.count || size > maxBytes else { return }
        let trimmed = size > maxBytes ? Array(kept.suffix(10_000)) : kept
        var out = Data()
        for s in trimmed {
            if let line = try? Self.encoder.encode(s) {
                out.append(line)
                out.append(10)
            }
        }
        try? out.write(to: url, options: [.atomic])
    }

    private func ensureDirectory() throws {
        let dir = url.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        }
    }
}

/// Saved nights, so history outlives `pmset` log rotation. Kept for 180 days.
public final class NightArchive: @unchecked Sendable {
    public let url: URL
    private let lock = NSLock()
    private let maxAge: TimeInterval = 180 * 86_400

    public init(directory: URL = LidlogPaths.supportDirectory()) {
        self.url = directory.appendingPathComponent("nights.json")
    }

    private struct File: Codable {
        var version: Int
        var nights: [Night]
    }

    public func load() -> [Night] {
        lock.lock()
        defer { lock.unlock() }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url), let file = try? d.decode(File.self, from: data) else { return [] }
        return file.nights
    }

    /// Merges `fresh` into the archive (fresh wins for the same start time) and returns the merged list.
    @discardableResult
    public func merge(_ fresh: [Night], now: Date = Date()) -> [Night] {
        let existing = load()
        let merged = Self.merged(existing: existing, fresh: fresh, now: now, maxAge: maxAge)
        lock.lock()
        defer { lock.unlock() }
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        do {
            let dir = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let data = try e.encode(File(version: 1, nights: merged.filter { $0.endedBy != .ongoing }))
            try data.write(to: url, options: [.atomic])
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            // Archive is a convenience. A write failure must not break the report.
        }
        return merged
    }

    static func merged(existing: [Night], fresh: [Night], now: Date, maxAge: TimeInterval) -> [Night] {
        var byStart: [Int: Night] = [:]
        for n in existing { byStart[Int(n.start.timeIntervalSince1970)] = n }
        for n in fresh {
            let key = Int(n.start.timeIntervalSince1970)
            // Keep recorder readings from the archive if the fresh copy only has log readings.
            if let old = byStart[key] {
                var updated = n
                if updated.startSource == .log, old.startSource == .recorder {
                    updated.startCharge = old.startCharge
                    updated.startSource = .recorder
                }
                if updated.endSource == .log, old.endSource == .recorder {
                    updated.endCharge = old.endCharge
                    updated.endSource = .recorder
                }
                byStart[key] = updated
            } else {
                byStart[key] = n
            }
        }
        return byStart.values
            .filter { now.timeIntervalSince($0.start) < maxAge }
            .sorted { $0.start < $1.start }
    }
}
