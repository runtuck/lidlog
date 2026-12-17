import Foundation

/// One process currently holding a power assertion (from `pmset -g assertions`).
public struct LiveAssertion: Sendable, Equatable, Identifiable, Hashable {
    public enum Effect: Int, Sendable, Comparable {
        case info = 0
        case display = 1
        case idleSleep = 2
        case systemSleep = 3

        public static func < (a: Effect, b: Effect) -> Bool { a.rawValue < b.rawValue }
    }

    public var id: String { "\(pid)-\(type)-\(name)" }
    public var pid: Int
    public var process: String
    public var type: String
    public var name: String
    public var heldSeconds: Int?

    public var effect: Effect {
        switch type {
        case "PreventSystemSleep": .systemSleep
        case "PreventUserIdleSystemSleep", "NoIdleSleepAssertion": .idleSleep
        case "PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion", "InternalPreventDisplaySleep": .display
        default: .info
        }
    }

    /// Assertions macOS itself holds while the display is on. They go away when the lid closes.
    public var isExpectedSystemAssertion: Bool {
        process == "powerd" && (name.localizedCaseInsensitiveContains("display is on")
            || name.localizedCaseInsensitiveContains("delayDisplayOff"))
    }

    public var blocksSleep: Bool { effect >= .idleSleep && !isExpectedSystemAssertion }

    public var plainType: String {
        switch effect {
        case .systemSleep: "Keeps the Mac awake, even on power with the lid closed"
        case .idleSleep: "Stops the Mac from sleeping when idle"
        case .display: "Keeps the display on"
        case .info: type
        }
    }
}

public struct LiveReport: Sendable, Equatable {
    public var date: Date
    public var assertions: [LiveAssertion]

    public var blockers: [LiveAssertion] {
        assertions.filter(\.blocksSleep).sorted { ($0.effect, $0.heldSeconds ?? 0) > ($1.effect, $1.heldSeconds ?? 0) }
    }

    public var canSleep: Bool { blockers.isEmpty }

    /// Plain-English answer to "Can my Mac sleep right now?"
    public var headline: String {
        let b = blockers
        if b.isEmpty { return "Yes. Nothing is keeping your Mac awake." }
        let names = Array(Set(b.map(\.process))).sorted()
        let list = names.count <= 2 ? names.joined(separator: " and ")
            : names.prefix(2).joined(separator: ", ") + " and \(names.count - 2) more"
        return "Not on its own. \(list) \(names.count == 1 ? "is" : "are") keeping it awake."
    }
}

public enum AssertionsParser {
    private static let lineRegex = try! NSRegularExpression(
        pattern: #"^\s*pid (\d+)\((.*)\): \[0x[0-9A-Fa-f]+\] (\d+:\d{2}:\d{2}) (\S+) named: "(.*)"\s*$"#)

    public static func parse(_ text: String, now: Date = Date()) -> LiveReport {
        var out: [LiveAssertion] = []
        var inProcessList = false
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            if line.hasPrefix("Listed by owning process") { inProcessList = true; continue }
            if line.hasPrefix("Kernel Assertions") { inProcessList = false; continue }
            guard inProcessList else { continue }
            let range = NSRange(line.startIndex..., in: line)
            guard let m = lineRegex.firstMatch(in: line, range: range), m.numberOfRanges == 6 else { continue }
            func g(_ i: Int) -> String { Range(m.range(at: i), in: line).map { String(line[$0]) } ?? "" }
            guard let pid = Int(g(1)), pid >= 0 else { continue }
            out.append(LiveAssertion(pid: pid, process: PMSetLogParser.clean(g(2)), type: g(4),
                                     name: PMSetLogParser.clean(g(5)), heldSeconds: parseDuration(g(3))))
        }
        return LiveReport(date: now, assertions: out)
    }

    /// "393:03:22" to seconds.
    public static func parseDuration(_ s: String) -> Int? {
        let parts = s.split(separator: ":").compactMap { $0.count <= 9 ? Int($0) : nil }
        guard parts.count == 3, (0..<1_000_000).contains(parts[0]), parts[1] < 60, parts[2] < 60 else { return nil }
        return parts[0] * 3600 + parts[1] * 60 + parts[2]
    }
}

/// A System Settings pane Lidlog can open. Read-only: opening a pane changes nothing.
public enum SettingsPane: String, Sendable {
    case battery = "x-apple.systempreferences:com.apple.Battery-Settings.extension"
    case energy = "x-apple.systempreferences:com.apple.Energy-Saver-Settings.extension"
    case bluetooth = "x-apple.systempreferences:com.apple.BluetoothSettings"
    case focus = "x-apple.systempreferences:com.apple.Focus-Settings.extension"
    case sharing = "x-apple.systempreferences:com.apple.Sharing-Settings.extension"

    public var url: URL { URL(string: rawValue)! }

    public var title: String {
        switch self {
        case .battery: "Open Battery Settings"
        case .energy: "Open Energy Settings"
        case .bluetooth: "Open Bluetooth Settings"
        case .focus: "Open Focus Settings"
        case .sharing: "Open Sharing Settings"
        }
    }
}

public struct SettingFinding: Sendable, Equatable, Identifiable, Hashable {
    public enum Severity: Int, Sendable, Comparable {
        case info = 0
        case warning = 1
        public static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
    }

    public var id: String { key }
    public var key: String
    public var title: String
    public var detail: String
    public var severity: Severity
    public var pane: SettingsPane?
}

public enum SettingsChecker {
    private static let lineRegex = try! NSRegularExpression(pattern: #"^\s*(.+?)\s+(\S+)(?:\s+\((.*)\))?\s*$"#)

    /// Parses `pmset -g` into name to (value, note).
    public static func parse(_ text: String) -> [String: (value: String, note: String?)] {
        var result: [String: (String, String?)] = [:]
        var lines = text.split(whereSeparator: \.isNewline).map(String.init)
        if let i = lines.firstIndex(where: { $0.contains("Currently in use") }) {
            lines = Array(lines[(i + 1)...])
        }
        for line in lines {
            guard line.hasPrefix(" ") else { continue }
            let range = NSRange(line.startIndex..., in: line)
            guard let m = lineRegex.firstMatch(in: line, range: range) else { continue }
            func g(_ i: Int) -> String? { Range(m.range(at: i), in: line).map { String(line[$0]) } }
            guard let name = g(1), let value = g(2) else { continue }
            result[name.trimmingCharacters(in: .whitespaces).lowercased()] = (value, g(3))
        }
        return result
    }

    public static func check(_ text: String) -> [SettingFinding] {
        let s = parse(text)
        var out: [SettingFinding] = []
        func on(_ k: String) -> Bool { s[k]?.value == "1" }

        if on("powernap") {
            out.append(SettingFinding(
                key: "powernap", title: "Power Nap is on",
                detail: "Your Mac wakes on its own to check mail, iCloud and backups while asleep. Turning it off is the single biggest fix for overnight drain.",
                severity: .warning, pane: .battery))
        }
        if on("womp") {
            out.append(SettingFinding(
                key: "womp", title: "Wake for network access is on",
                detail: "Network traffic can wake your Mac. Turn it off unless you use screen sharing or file sharing to this Mac while it sleeps. It is under Battery > Options.",
                severity: .warning, pane: .battery))
        }
        if on("proximitywake") {
            out.append(SettingFinding(
                key: "proximitywake", title: "Wake when your devices are nearby is on",
                detail: "Your iPhone or Apple Watch nearby can wake the Mac.",
                severity: .warning, pane: .battery))
        }
        if on("tcpkeepalive") {
            out.append(SettingFinding(
                key: "tcpkeepalive", title: "TCP keepalive is on",
                detail: "Keeps some network connections alive during sleep for Find My and iCloud. There is no switch for it in System Settings, and leaving it on is normal.",
                severity: .info, pane: nil))
        }
        if s["standby"]?.value == "0" {
            out.append(SettingFinding(
                key: "standby", title: "Standby is off",
                detail: "Without standby your Mac never drops into its lowest power sleep, so a long night costs more battery.",
                severity: .warning, pane: nil))
        }
        if let sleep = s["sleep"], sleep.value == "0", !(sleep.note ?? "").contains("prevented") {
            out.append(SettingFinding(
                key: "sleep", title: "Computer sleep is set to never",
                detail: "Your Mac will not sleep on its own when idle with the lid open.",
                severity: .warning, pane: .battery))
        }
        if on("ttyskeepawake") {
            out.append(SettingFinding(
                key: "ttyskeepawake", title: "Remote sessions keep the Mac awake",
                detail: "An open SSH or remote terminal session stops idle sleep. This is the macOS default.",
                severity: .info, pane: nil))
        }
        return out.sorted { ($0.severity, $1.key) > ($1.severity, $0.key) }
    }
}
