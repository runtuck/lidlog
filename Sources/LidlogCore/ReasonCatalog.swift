import Foundation

/// One plain-English explanation for a family of wake or sleep reasons.
public struct ReasonEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var patterns: [String]
    public var priority: Int
    public var explanation: String
    public var hint: String
}

/// The result of explaining a raw reason string.
public struct ExplainedReason: Sendable, Equatable, Hashable {
    /// Catalog id, or `raw:<text>` when nothing matched.
    public var key: String
    public var title: String
    public var explanation: String?
    public var hint: String?
    public var raw: String

    public var isKnown: Bool { !key.hasPrefix("raw:") }
}

/// Maps raw `pmset` reason text to explanations, loaded from the bundled `ReasonCatalog.json`.
public struct ReasonCatalog: Sendable {
    public let entries: [ReasonEntry]
    private let compiled: [(entry: ReasonEntry, regexes: [NSRegularExpression])]

    struct File: Codable {
        var version: Int
        var entries: [ReasonEntry]
    }

    public init(entries: [ReasonEntry]) {
        self.entries = entries
        self.compiled = entries.map { entry in
            (entry, entry.patterns.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) })
        }
    }

    public init(data: Data) throws {
        let file = try JSONDecoder().decode(File.self, from: data)
        self.init(entries: file.entries)
    }

    /// The catalog shipped with Lidlog. Looks in the app bundle first, then the SwiftPM resource bundle.
    public static let bundled: ReasonCatalog = {
        for url in candidateURLs() {
            if let data = try? Data(contentsOf: url), let catalog = try? ReasonCatalog(data: data) {
                return catalog
            }
        }
        if let url = Bundle.module.url(forResource: "ReasonCatalog", withExtension: "json"),
           let data = try? Data(contentsOf: url), let catalog = try? ReasonCatalog(data: data) {
            return catalog
        }
        return ReasonCatalog(entries: [])
    }()

    private static func candidateURLs() -> [URL] {
        var urls: [URL] = []
        if let res = Bundle.main.resourceURL {
            urls.append(res.appendingPathComponent("ReasonCatalog.json"))
            urls.append(res.appendingPathComponent("Lidlog_LidlogCore.bundle/ReasonCatalog.json"))
            urls.append(res.appendingPathComponent("Lidlog_LidlogCore.bundle/Contents/Resources/ReasonCatalog.json"))
        }
        if let exe = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent() {
            urls.append(exe.appendingPathComponent("Lidlog_LidlogCore.bundle/ReasonCatalog.json"))
            urls.append(exe.appendingPathComponent("../Resources/ReasonCatalog.json").standardized)
        }
        return urls
    }

    /// Every catalog entry that matches, highest priority first.
    public func matches(_ raw: String) -> [ReasonEntry] {
        let range = NSRange(raw.startIndex..., in: raw)
        return compiled
            .filter { item in item.regexes.contains { $0.firstMatch(in: raw, range: range) != nil } }
            .map(\.entry)
            .sorted { $0.priority > $1.priority }
    }

    /// The single best explanation for a raw reason.
    public func explain(_ raw: String) -> ExplainedReason {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let best = matches(trimmed).first {
            return ExplainedReason(key: best.id, title: best.title, explanation: best.explanation, hint: best.hint,
                                   raw: trimmed)
        }
        let display = trimmed.isEmpty ? "Unknown reason" : trimmed
        return ExplainedReason(key: "raw:\(display)", title: display, explanation: nil, hint: nil, raw: trimmed)
    }

    public func entry(id: String) -> ReasonEntry? { entries.first { $0.id == id } }
}
