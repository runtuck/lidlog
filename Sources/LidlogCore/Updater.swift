import CryptoKit
import Foundation

// Update check and one-click update, modelled on Desk Deck's.
//
// Check: one HTTPS request to GitHub's public API for runtuck/lidlog's latest release, with a generic User-Agent and
// nothing else about this Mac. Automatic checks run at most once a day and can be switched off.
//
// Update: downloads Lidlog-<version>.zip and SHA256SUMS.txt from that release (github.com only, HTTPS only), checks
// the zip's SHA-256 against the published sum, unzips it with /usr/bin/ditto, checks the new app's bundle id,
// version and code signature, then swaps it in for the running copy in one step and relaunches. Nothing downloaded
// is ever run as a script. Any failure leaves the installed app untouched.

/// A release version like 1.2.3. Pre-release tags (1.2.0-beta) are not treated as updates.
public struct AppVersion: Comparable, Sendable, CustomStringConvertible {
    public let parts: [Int]

    public init?(_ text: String) {
        var s = text.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        let fields = s.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(fields.count) else { return nil }
        var parts: [Int] = []
        for f in fields {
            guard !f.isEmpty, f.count <= 6, f.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(f) else { return nil }
            parts.append(n)
        }
        while parts.count < 3 { parts.append(0) }
        self.parts = parts
    }

    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        let n = max(a.parts.count, b.parts.count)
        for i in 0..<n {
            let x = i < a.parts.count ? a.parts[i] : 0
            let y = i < b.parts.count ? b.parts[i] : 0
            if x != y { return x < y }
        }
        return false
    }

    public static func == (a: AppVersion, b: AppVersion) -> Bool { !(a < b) && !(b < a) }

    public var description: String { parts.prefix(3).map(String.init).joined(separator: ".") }
}

public enum UpdateError: LocalizedError, Equatable {
    case badResponse(String)
    case noAsset
    case untrustedURL
    case tooLarge
    case checksumMissing
    case checksumMismatch
    case badBundle(String)
    case notWritable
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .badResponse(let s): return "GitHub sent an answer Lidlog did not understand (\(s))."
        case .noAsset: return "The release has no app download."
        case .untrustedURL: return "The download is not on github.com/runtuck/lidlog, so Lidlog will not use it."
        case .tooLarge: return "The download is larger than expected."
        case .checksumMissing: return "The release has no checksum for the download."
        case .checksumMismatch: return "The download does not match its published checksum."
        case .badBundle(let s): return "The downloaded app did not pass its checks (\(s))."
        case .notWritable: return "Lidlog cannot replace itself in this folder. Download the update from GitHub instead."
        case .failed(let s): return s
        }
    }
}

/// What GitHub says about the latest release, after every field has been checked.
public struct ReleaseInfo: Equatable, Sendable {
    public var version: AppVersion
    public var pageURL: URL
    public var appZip: URL
    public var appZipName: String
    public var appZipSize: Int
    public var checksums: URL

    public init(version: AppVersion, pageURL: URL, appZip: URL, appZipName: String, appZipSize: Int, checksums: URL) {
        self.version = version
        self.pageURL = pageURL
        self.appZip = appZip
        self.appZipName = appZipName
        self.appZipSize = appZipSize
        self.checksums = checksums
    }

    public static func == (a: ReleaseInfo, b: ReleaseInfo) -> Bool {
        a.version == b.version && a.pageURL == b.pageURL && a.appZip == b.appZip && a.checksums == b.checksums
    }
}

public enum UpdatePolicy {
    public static let repo = "runtuck/lidlog"
    public static let bundleID = "com.runtuck.lidlog"
    public static let apiURL = URL(string: "https://api.github.com/repos/runtuck/lidlog/releases/latest")!
    public static let releasesPage = URL(string: "https://github.com/runtuck/lidlog/releases/latest")!
    public static let userAgent = "Lidlog-update-check"
    public static let maxAPIBytes = 512 * 1024
    public static let maxZipBytes = 64 * 1024 * 1024
    public static let maxSumsBytes = 16 * 1024
    public static let checkInterval: TimeInterval = 86_400
    public static let retryAfterFailure: TimeInterval = 3600

    /// Release pages and downloads must be on github.com under this repo.
    public static func isTrustedReleaseURL(_ url: URL, download: Bool) -> Bool {
        guard url.scheme == "https", url.host?.lowercased() == "github.com", url.user == nil, url.port == nil
        else { return false }
        let prefix = download ? "/\(repo)/releases/download/" : "/\(repo)/releases/"
        let path = url.path
        return path.hasPrefix(prefix) && !path.contains("..") && !path.contains("%")
    }

    /// GitHub serves release files from its own storage hosts after a redirect.
    public static func isTrustedRedirect(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.port == nil, let host = url.host?.lowercased() else { return false }
        return ["github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com"].contains(host)
    }
}

public enum ReleaseParser {
    /// Reads GitHub's "latest release" JSON. Rejects anything outside runtuck/lidlog or not https.
    public static func parse(_ data: Data) throws -> ReleaseInfo {
        guard data.count <= UpdatePolicy.maxAPIBytes,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UpdateError.badResponse("not JSON")
        }
        if obj["draft"] as? Bool == true || obj["prerelease"] as? Bool == true {
            throw UpdateError.badResponse("not a final release")
        }
        guard let tag = obj["tag_name"] as? String, let version = AppVersion(tag) else {
            throw UpdateError.badResponse("no version number")
        }
        guard let page = (obj["html_url"] as? String).flatMap(URL.init(string:)),
              UpdatePolicy.isTrustedReleaseURL(page, download: false) else { throw UpdateError.untrustedURL }
        let assets = obj["assets"] as? [[String: Any]] ?? []
        let zipName = "Lidlog-\(version).zip"
        func asset(_ name: String) -> (URL, Int)? {
            guard let a = assets.first(where: { $0["name"] as? String == name }),
                  let s = a["browser_download_url"] as? String, let url = URL(string: s) else { return nil }
            return (url, a["size"] as? Int ?? 0)
        }
        guard let zip = asset(zipName) else { throw UpdateError.noAsset }
        guard let sums = asset("SHA256SUMS.txt") else { throw UpdateError.checksumMissing }
        guard UpdatePolicy.isTrustedReleaseURL(zip.0, download: true),
              UpdatePolicy.isTrustedReleaseURL(sums.0, download: true) else { throw UpdateError.untrustedURL }
        guard zip.1 >= 0, zip.1 <= UpdatePolicy.maxZipBytes else { throw UpdateError.tooLarge }
        return ReleaseInfo(version: version, pageURL: page, appZip: zip.0, appZipName: zipName, appZipSize: zip.1,
                           checksums: sums.0)
    }
}

public enum Checksums {
    /// The SHA-256 listed for `name` in a SHA256SUMS.txt ("<64 hex>  <name>" lines). Nil when absent or malformed.
    public static func expected(for name: String, in text: String) -> String? {
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: " ", omittingEmptySubsequences: true)
            guard fields.count == 2 else { continue }
            var file = String(fields[1])
            if file.hasPrefix("*") { file.removeFirst() }      // binary-mode marker from shasum -b
            let hex = fields[0].lowercased()
            if file == name, hex.count == 64, hex.allSatisfy({ $0.isHexDigit }) { return hex }
        }
        return nil
    }

    public static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Constant-time comparison of two hex digests.
    public static func matches(_ a: String, _ b: String) -> Bool {
        let x = Array(a.lowercased().utf8), y = Array(b.lowercased().utf8)
        guard x.count == y.count, x.count == 64 else { return false }
        var diff: UInt8 = 0
        for i in 0..<x.count { diff |= x[i] ^ y[i] }
        return diff == 0
    }
}

/// Network access for the updater. The real one is HTTPS-only with no cookies, cache or credentials.
public protocol UpdateTransport: Sendable {
    func data(from url: URL, limit: Int) async throws -> Data
    /// Downloads to a file inside `directory` and returns it.
    func download(from url: URL, limit: Int, into directory: URL) async throws -> URL
}

public final class URLSessionTransport: NSObject, UpdateTransport, URLSessionTaskDelegate, @unchecked Sendable {
    private var session: URLSession!

    public override init() {
        super.init()
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 300
        config.tlsMinimumSupportedProtocolVersion = .TLSv12
        // Fixed headers only: a generic User-Agent and a fixed language, so nothing about this Mac is sent.
        config.httpAdditionalHeaders = ["User-Agent": UpdatePolicy.userAgent, "Accept-Language": "en"]
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    deinit { session.finishTasksAndInvalidate() }

    private func request(_ url: URL) throws -> URLRequest {
        guard url.scheme == "https" else { throw UpdateError.untrustedURL }
        var r = URLRequest(url: url)
        r.setValue(url.host == "api.github.com" ? "application/vnd.github+json" : "application/octet-stream",
                   forHTTPHeaderField: "Accept")
        return r
    }

    public func data(from url: URL, limit: Int) async throws -> Data {
        var out = Data()
        try await stream(url, limit: limit) { out.append(contentsOf: $0) }
        return out
    }

    public func download(from url: URL, limit: Int, into directory: URL) async throws -> URL {
        let dest = directory.appendingPathComponent(UUID().uuidString + ".download")
        guard FileManager.default.createFile(atPath: dest.path, contents: nil,
                                             attributes: [.posixPermissions: 0o600]),
              let handle = try? FileHandle(forWritingTo: dest) else { throw UpdateError.failed("Could not save the download.") }
        defer { try? handle.close() }
        do {
            try await stream(url, limit: limit) { try handle.write(contentsOf: $0) }
        } catch {
            try? FileManager.default.removeItem(at: dest)
            throw error
        }
        return dest
    }

    /// Streams the body in chunks and stops as soon as it passes `limit`, so a bad host cannot fill memory or disk.
    private func stream(_ url: URL, limit: Int, _ sink: (Data) throws -> Void) async throws {
        // A per-task delegate guarantees the redirect check below runs for this request.
        let (bytes, response) = try await session.bytes(for: request(url), delegate: self)
        try check(response, for: url)
        if response.expectedContentLength > Int64(limit) { throw UpdateError.tooLarge }
        var buffer = Data()
        buffer.reserveCapacity(64 * 1024)
        var total = 0
        for try await byte in bytes {
            buffer.append(byte)
            if buffer.count == 64 * 1024 {
                total += buffer.count
                guard total <= limit else { bytes.task.cancel(); throw UpdateError.tooLarge }
                try sink(buffer)
                buffer.removeAll(keepingCapacity: true)
            }
        }
        total += buffer.count
        guard total <= limit else { throw UpdateError.tooLarge }
        if !buffer.isEmpty { try sink(buffer) }
    }

    private func check(_ response: URLResponse, for requested: URL) throws {
        guard let http = response as? HTTPURLResponse else { throw UpdateError.badResponse("no HTTP status") }
        if let final = http.url {
            let ok = requested.host == "api.github.com" ? final.host == "api.github.com" && final.port == nil
                : UpdatePolicy.isTrustedRedirect(final)
            guard ok else { throw UpdateError.untrustedURL }
        }
        guard http.statusCode == 200 else {
            throw http.statusCode == 403 || http.statusCode == 429
                ? UpdateError.failed("GitHub is limiting requests right now. Try again later.")
                : UpdateError.badResponse("HTTP \(http.statusCode)")
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest) async -> URLRequest? {
        guard let url = request.url, UpdatePolicy.isTrustedRedirect(url),
              task.originalRequest?.url?.host != "api.github.com" else { return nil }
        return request
    }
}

/// Checks, downloads, verifies and installs updates. Blocking file work runs on the caller's task.
public struct Updater: Sendable {
    public var transport: UpdateTransport
    public var currentVersion: AppVersion
    /// Runs codesign; tests can replace it.
    public var verifySignature: @Sendable (URL) -> Bool = Updater.codesignVerify

    public init(transport: UpdateTransport = URLSessionTransport(), currentVersion: AppVersion) {
        self.transport = transport
        self.currentVersion = currentVersion
    }

    public func latest() async throws -> ReleaseInfo {
        try ReleaseParser.parse(try await transport.data(from: UpdatePolicy.apiURL, limit: UpdatePolicy.maxAPIBytes))
    }

    public func isNewer(_ release: ReleaseInfo) -> Bool { currentVersion < release.version }

    /// Downloads and checks the release, then replaces the app at `target`. Returns the installed app's URL.
    /// On any error nothing at `target` has changed.
    public func install(_ release: ReleaseInfo, replacing target: URL) async throws -> URL {
        let fm = FileManager.default
        let parent = target.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: parent.path), fm.isWritableFile(atPath: target.path) else {
            throw UpdateError.notWritable
        }
        let work = fm.temporaryDirectory.appendingPathComponent("lidlog-update-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: work) }

        let sumsData = try await transport.data(from: release.checksums, limit: UpdatePolicy.maxSumsBytes)
        guard let expected = Checksums.expected(for: release.appZipName, in: String(decoding: sumsData, as: UTF8.self))
        else { throw UpdateError.checksumMissing }
        let zip = try await transport.download(from: release.appZip, limit: UpdatePolicy.maxZipBytes, into: work)
        if release.appZipSize > 0 {
            let size = (try? fm.attributesOfItem(atPath: zip.path)[.size] as? Int) ?? -1
            guard size == release.appZipSize else { throw UpdateError.badResponse("download size does not match") }
        }
        guard Checksums.matches(try Checksums.sha256(of: zip), expected) else { throw UpdateError.checksumMismatch }
        try Self.checkZipEntries(zip)

        let unpacked = work.appendingPathComponent("unpacked")
        try fm.createDirectory(at: unpacked, withIntermediateDirectories: false)
        try Self.run("/usr/bin/ditto", ["-x", "-k", "--noqtn", zip.path, unpacked.path])
        let items = try fm.contentsOfDirectory(atPath: unpacked.path).filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
        guard items == ["Lidlog.app"] else { throw UpdateError.badBundle("unexpected files in the zip") }
        let newApp = unpacked.appendingPathComponent("Lidlog.app")
        try checkBundle(newApp, expecting: release.version)

        // Copy next to the target first, so the final swap is a same-volume rename.
        let staged = parent.appendingPathComponent(".Lidlog-update-\(UUID().uuidString).app")
        do {
            try Self.run("/usr/bin/ditto", [newApp.path, staged.path])
            try checkBundle(staged, expecting: release.version)
            _ = try fm.replaceItemAt(target, withItemAt: staged, backupItemName: nil, options: [])
        } catch {
            try? fm.removeItem(at: staged)
            throw error
        }
        return target
    }

    /// Lists the zip before extracting it: every entry must sit inside Lidlog.app, with no absolute paths, no ".."
    /// and no symbolic links (release builds have none), so extraction cannot write anywhere else.
    static func checkZipEntries(_ zip: URL) throws {
        let names = try output("/usr/bin/zipinfo", ["-1", zip.path]).split(separator: "\n").map(String.init)
        guard !names.isEmpty, names.count < 10_000 else { throw UpdateError.badBundle("empty or huge zip") }
        for name in names {
            let parts = name.split(separator: "/", omittingEmptySubsequences: false)
            // AppleDouble entries ("._x", "__MACOSX/") hold extended attributes; ditto turns them back into xattrs.
            let inside = name.hasPrefix("Lidlog.app/") || name.hasPrefix("__MACOSX/Lidlog.app/") || name == "._Lidlog.app"
            guard inside, !name.hasPrefix("/"), !parts.contains(".."), !name.contains("\\")
            else { throw UpdateError.badBundle("unexpected files in the zip") }
        }
        let long = try output("/usr/bin/zipinfo", ["-l", zip.path]).split(separator: "\n")
        if long.contains(where: { $0.hasPrefix("l") }) { throw UpdateError.badBundle("links in the zip") }
    }

    static func output(_ tool: String, _ args: [String]) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.environment = ["PATH": "/usr/bin:/bin", "LANG": "C"]
        p.standardInput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        p.standardOutput = pipe
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0, data.count < 4 * 1024 * 1024 else {
            throw UpdateError.failed("\(URL(fileURLWithPath: tool).lastPathComponent) failed.")
        }
        return String(decoding: data, as: UTF8.self)
    }

    func checkBundle(_ app: URL, expecting version: AppVersion) throws {
        let values = try app.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw UpdateError.badBundle("not an app") }
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) as? [String: Any]
        else { throw UpdateError.badBundle("no Info.plist") }
        guard info["CFBundleIdentifier"] as? String == UpdatePolicy.bundleID else {
            throw UpdateError.badBundle("wrong bundle id")
        }
        guard let v = (info["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init), v == version else {
            throw UpdateError.badBundle("version does not match the release")
        }
        guard verifySignature(app) else { throw UpdateError.badBundle("code signature is not valid") }
    }

    public static let codesignVerify: @Sendable (URL) -> Bool = { app in
        (try? run("/usr/bin/codesign", ["--verify", "--strict", "--deep", app.path])) != nil
    }

    @discardableResult
    static func run(_ tool: String, _ args: [String]) throws -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.environment = ["PATH": "/usr/bin:/bin", "LANG": "C"]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            throw UpdateError.failed("\(URL(fileURLWithPath: tool).lastPathComponent) failed (\(p.terminationStatus)).")
        }
        return p.terminationStatus
    }

    /// Starts the new copy once this process has quit. Uses a fixed shell line with the pid and path passed as
    /// arguments, never interpolated, so nothing from the download is executed by the shell.
    public static func relaunch(_ app: URL, afterPID pid: Int32) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "n=0; while /bin/kill -0 \"$1\" 2>/dev/null; do n=$((n+1)); [ $n -gt 300 ] && exit 0; /bin/sleep 0.2; done; /usr/bin/open \"$2\"",
                       "lidlog-relaunch", String(pid), app.path]
        p.environment = ["PATH": "/usr/bin:/bin"]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
    }
}
