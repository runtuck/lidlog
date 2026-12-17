import Foundation

/// How the Mac was powered when a log line was written.
public enum PowerSource: String, Codable, Sendable, Equatable {
    case battery
    case ac
    case unknown
}

/// A process that scheduled a wake, from a `Wake Requests` line. The entry marked with `*` is the one that fired.
public struct WakeRequest: Codable, Sendable, Equatable, Hashable {
    public var process: String
    public var request: String
    public var info: String?

    public init(process: String, request: String, info: String? = nil) {
        self.process = process
        self.request = request
        self.info = info
    }

    /// Short human label, for example "dasd: com.apple.filevault.healthanalytics".
    public var label: String {
        if let info, !info.isEmpty {
            // dasd infos look like "com.apple.dasd:501:com.apple.foo.bar"; keep the last component.
            let last = info.split(separator: ":").last.map(String.init) ?? info
            if last.contains(".") { return "\(process): \(last)" }
        }
        return "\(process) (\(request))"
    }
}

/// One meaningful event from `pmset -g log`.
public enum LogEvent: Sendable, Equatable {
    /// "Entering Sleep state due to 'Clamshell Sleep' ... Using Batt (Charge:95%)"
    case sleep(date: Date, reason: String, power: PowerSource, charge: Int?)
    /// "DarkWake from Deep Idle [CDNP] : due to ... Using BATT (Charge:95%) 45 secs"
    case darkWake(date: Date, from: String?, reason: String, power: PowerSource, charge: Int?, seconds: Int?)
    /// "Wake from Deep Idle [CDNVA] : due to ... lid ... /HID Activity" or "DarkWake to FullWake ..."
    case wake(date: Date, from: String?, reason: String, power: PowerSource, charge: Int?)
    /// "[*process=dasd request=SleepService ...] [process=mDNSResponder request=Maintenance ...]".
    /// `fired` is the entry marked with `*` (the next one due).
    case wakeRequest(date: Date, requests: [WakeRequest], fired: WakeRequest?)
    /// Start, Shutdown, Restart or Failure lines.
    case boot(date: Date, detail: String)

    /// The battery charge on this line, if it has one.
    public var reading: (power: PowerSource, charge: Int?)? {
        switch self {
        case let .sleep(_, _, p, c), let .darkWake(_, _, _, p, c, _), let .wake(_, _, _, p, c): return (p, c)
        default: return nil
        }
    }

    public var date: Date {
        switch self {
        case let .sleep(date, _, _, _): date
        case let .darkWake(date, _, _, _, _, _): date
        case let .wake(date, _, _, _, _): date
        case let .wakeRequest(date, _, _): date
        case let .boot(date, _): date
        }
    }
}
