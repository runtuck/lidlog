import Foundation

/// Parses the text of `pmset -g log`.
///
/// The log is large (tens of megabytes, mostly `Assertions` lines), so the parser works on UTF-8 bytes, drops lines
/// it does not need with a cheap check, and only builds strings for the few lines it keeps.
public struct PMSetLogParser: Sendable {
    public struct Result: Sendable {
        public var events: [LogEvent]
        /// Timestamped lines in a domain we read that could not be understood.
        public var unparsedLines: Int
        /// Total lines seen.
        public var totalLines: Int
    }

    public init() {}

    public func parse(_ text: String) -> Result {
        parse(data: Data(text.utf8))
    }

    /// Parses raw bytes without making extra copies of a large log.
    public func parse(data: Data) -> Result {
        var events: [LogEvent] = []
        var unparsed = 0
        var total = 0
        data.withUnsafeBytes { raw in
            let buf = raw.bindMemory(to: UInt8.self)
            var lineStart = 0
            func handle(_ end: Int) {
                let line = UnsafeBufferPointer(rebasing: buf[lineStart..<end])
                total += 1
                switch parseLine(line) {
                case .event(let e): events.append(e)
                case .unparsed: unparsed += 1
                case .ignored: break
                }
            }
            for i in 0..<buf.count where buf[i] == 10 {
                handle(i)
                lineStart = i + 1
            }
            if lineStart < buf.count { handle(buf.count) }
        }
        // The log is already in time order. Only fix lines that are out of order, and keep the original
        // order for lines in the same second (a Wake and a Sleep can share one).
        if zip(events, events.dropFirst()).contains(where: { $0.date > $1.date }) {
            events = events.enumerated().sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }.map(\.element)
        }
        return Result(events: events, unparsedLines: unparsed, totalLines: total)
    }

    // MARK: - Line level

    enum LineResult {
        case event(LogEvent)
        case unparsed
        case ignored
    }

    /// Timestamp layout: `2026-12-09 18:15:38 -0700 ` (25 characters plus a space), then a padded domain, a tab and
    /// the message.
    func parseLine(_ line: UnsafeBufferPointer<UInt8>) -> LineResult {
        guard line.count > 27, isDigit(line[0]), line[4] == 45 /* - */, line[10] == 32 else { return .ignored }
        // Cheap reject of the very common Assertions lines before any allocation.
        if startsWith(line, at: 26, "Assertions") || startsWith(line, at: 26, "Kernel Client")
            || startsWith(line, at: 26, "PM Client") || startsWith(line, at: 26, "Notification")
            || startsWith(line, at: 26, "HibernateStats") || startsWith(line, at: 26, "WakeTime")
            || startsWith(line, at: 26, "WakeDetails") || startsWith(line, at: 26, "com.apple.") {
            return .ignored
        }
        guard let date = Self.parseDate(line) else { return .unparsed }
        guard let raw = String(bytes: line[26...], encoding: .utf8) else { return .unparsed }
        let domain: String
        let message: String
        if let tab = raw.firstIndex(of: "\t") {
            domain = raw[..<tab].trimmingCharacters(in: .whitespaces)
            message = raw[raw.index(after: tab)...].trimmingCharacters(in: .whitespaces)
        } else {
            // Some builds pad with spaces only. Split on the first run of two or more spaces.
            guard let r = raw.range(of: "  ") else { return .unparsed }
            domain = raw[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
            message = raw[r.upperBound...].trimmingCharacters(in: .whitespaces)
        }

        switch domain {
        case "Sleep":
            return parseSleep(message, date: date).map(LineResult.event) ?? .unparsed
        case "DarkWake":
            return parseWake(message, date: date, dark: true).map(LineResult.event) ?? .unparsed
        case "Wake":
            return parseWake(message, date: date, dark: false).map(LineResult.event) ?? .unparsed
        case "Wake Requests":
            let parsed = Self.parseRequests(message)
            if parsed.all.isEmpty { return .ignored }
            return .event(.wakeRequest(date: date, requests: parsed.all, fired: parsed.fired))
        default:
            if domain.hasPrefix("Start") || domain.hasPrefix("Shutdown") || domain.hasPrefix("Restart") {
                return .event(.boot(date: date, detail: Self.clean(String(message.prefix(200)))))
            }
            return .ignored
        }
    }

    func parseSleep(_ message: String, date: Date) -> LogEvent? {
        // "Entering Sleep state due to 'Clamshell Sleep':TCPKeepAlive=active Using Batt (Charge:95%) 828 secs"
        // Also "Entering DarkWake state due to 'Notification Wake Back to Sleep': ..."
        guard message.hasPrefix("Entering") else { return nil }
        let reason = Self.between(message, "due to '", "'") ?? "Unknown"
        return .sleep(date: date, reason: Self.clean(reason), power: Self.power(message), charge: Self.charge(message))
    }

    func parseWake(_ message: String, date: Date, dark: Bool) -> LogEvent? {
        guard message.contains("Wake") else { return nil }
        let from = Self.between(message, "from ", " [") ?? Self.between(message, "from ", " :")
        var reason = Self.between(message, "due to ", " Using ") ?? Self.after(message, "due to ") ?? ""
        reason = Self.clean(reason)
        let power = Self.power(message)
        let charge = Self.charge(message)
        if dark {
            return .darkWake(date: date, from: from.map(Self.clean), reason: reason, power: power, charge: charge,
                             seconds: Self.trailingSeconds(message))
        }
        return .wake(date: date, from: from.map(Self.clean), reason: reason, power: power, charge: charge)
    }

    // MARK: - Field helpers (internal for tests)

    static func power(_ s: String) -> PowerSource {
        if s.range(of: "Using Batt", options: .caseInsensitive) != nil { return .battery }
        if s.contains("Using AC") { return .ac }
        return .unknown
    }

    static func charge(_ s: String) -> Int? {
        guard let r = s.range(of: "Charge:") else { return nil }
        let digits = s[r.upperBound...].prefix { $0.isASCII && $0.isNumber }
        guard let v = Int(digits), (0...100).contains(v) else { return nil }
        return v
    }

    static func trailingSeconds(_ s: String) -> Int? {
        guard let r = s.range(of: " secs", options: .backwards) else { return nil }
        let head = s[..<r.lowerBound]
        let digits = String(head.reversed().prefix { $0.isASCII && $0.isNumber }.reversed())
        guard let v = Int(digits), (0...604_800).contains(v) else { return nil }
        return v
    }

    /// Parses every `[process=... request=... info="..."]` entry. The one starting with `*` is returned as `fired`.
    static func parseRequests(_ s: String) -> (all: [WakeRequest], fired: WakeRequest?) {
        var all: [WakeRequest] = []
        var fired: WakeRequest?
        var rest = Substring(s)
        while let open = rest.firstIndex(of: "["), all.count < 32 {
            let afterOpen = rest[rest.index(after: open)...]
            // info="..." can contain "]" in theory, so find the closing bracket after any quoted part.
            var close: Substring.Index?
            var inQuote = false
            var i = afterOpen.startIndex
            while i < afterOpen.endIndex {
                let c = afterOpen[i]
                if c == "\"" { inQuote.toggle() }
                if c == "]" && !inQuote { close = i; break }
                i = afterOpen.index(after: i)
            }
            guard let close else { break }
            var body = String(afterOpen[..<close])
            rest = afterOpen[afterOpen.index(after: close)...]
            let starred = body.hasPrefix("*")
            if starred { body.removeFirst() }
            guard body.hasPrefix("process="), let process = field(body, "process"),
                  let request = field(body, "request") else { continue }
            var info: String?
            if let r = body.range(of: "info=\"") {
                let tail = body[r.upperBound...]
                if let q = tail.firstIndex(of: "\"") { info = clean(String(tail[..<q])) }
            }
            let req = WakeRequest(process: clean(process), request: clean(request), info: info)
            all.append(req)
            if starred { fired = req }
        }
        return (all, fired)
    }

    static func parseFiredRequest(_ s: String) -> WakeRequest? { parseRequests(s).fired }

    private static func field(_ s: String, _ name: String) -> String? {
        guard let r = s.range(of: name + "=") else { return nil }
        let v = s[r.upperBound...].prefix { !$0.isWhitespace && $0 != "]" }
        return v.isEmpty ? nil : String(v)
    }

    static func between(_ s: String, _ a: String, _ b: String) -> String? {
        guard let ra = s.range(of: a) else { return nil }
        guard let rb = s.range(of: b, range: ra.upperBound..<s.endIndex) else { return nil }
        return String(s[ra.upperBound..<rb.lowerBound])
    }

    static func after(_ s: String, _ a: String) -> String? {
        guard let ra = s.range(of: a) else { return nil }
        return String(s[ra.upperBound...])
    }

    /// Trims, drops control characters and caps length so odd input cannot blow up the UI.
    static func clean(_ s: String) -> String {
        let scalars = s.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        var out = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespaces)
        if out.count > 300 { out = String(out.prefix(300)) + "…" }
        return out
    }

    // MARK: - Dates

    /// Parses `YYYY-MM-DD HH:MM:SS +HHMM` from the first 25 bytes without a DateFormatter.
    static func parseDate(_ b: UnsafeBufferPointer<UInt8>) -> Date? {
        guard b.count >= 25 else { return nil }
        func num(_ from: Int, _ len: Int) -> Int? {
            var v = 0
            for i in from..<(from + len) {
                let c = b[i]
                guard c >= 48, c <= 57 else { return nil }
                v = v * 10 + Int(c - 48)
            }
            return v
        }
        guard let y = num(0, 4), let mo = num(5, 2), let d = num(8, 2),
              let h = num(11, 2), let mi = num(14, 2), let s = num(17, 2),
              b[20] == 43 || b[20] == 45, let oh = num(21, 2), let om = num(23, 2),
              (1...12).contains(mo), (1...31).contains(d), h < 24, mi < 60, s < 61, oh < 24, om < 60
        else { return nil }
        let sign = b[20] == 45 ? -1 : 1
        let days = daysFromCivil(y, mo, d)
        let local = days * 86_400 + h * 3_600 + mi * 60 + s
        let utc = local - sign * (oh * 3_600 + om * 60)
        return Date(timeIntervalSince1970: TimeInterval(utc))
    }

    public static func parseDate(_ string: String) -> Date? {
        let bytes = Array(string.utf8)
        return bytes.withUnsafeBufferPointer { parseDate($0) }
    }

    /// Howard Hinnant's days_from_civil.
    static func daysFromCivil(_ y0: Int, _ m: Int, _ d: Int) -> Int {
        let y = m <= 2 ? y0 - 1 : y0
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (m + 9) % 12
        let doy = (153 * mp + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    private func isDigit(_ c: UInt8) -> Bool { c >= 48 && c <= 57 }

    private func startsWith(_ b: UnsafeBufferPointer<UInt8>, at offset: Int, _ s: StaticString) -> Bool {
        let n = s.utf8CodeUnitCount
        guard b.count >= offset + n else { return false }
        let p = s.utf8Start
        for i in 0..<n where b[offset + i] != p[i] { return false }
        return true
    }
}
