import Foundation
import XCTest
@testable import LidlogCore

final class UpdaterTests: XCTestCase {
    // MARK: Versions

    func testVersionComparison() throws {
        let v = { (s: String) in try XCTUnwrap(AppVersion(s)) }
        XCTAssertLessThan(try v("1.0.0"), try v("1.1.0"))
        XCTAssertLessThan(try v("1.9.0"), try v("1.10.0"))
        XCTAssertLessThan(try v("v1.0.1"), try v("1.0.2"))
        XCTAssertEqual(try v("1.1"), try v("1.1.0"))
        XCTAssertEqual(try v("v2.0.0"), try v("2"))
        XCTAssertFalse(try v("1.1.0") < v("1.1.0"))
        for bad in ["", "v", "1..2", "1.2.3-beta", "1.2.x", "１.2", "1.2.3.4", "1.2.3.4.5", "9999999.0", " .1", "-1.0"] {
            XCTAssertNil(AppVersion(bad), bad)
        }
    }

    // MARK: Release JSON

    func releaseJSON(tag: String = "v1.1.0", page: String = "https://github.com/runtuck/lidlog/releases/tag/v1.1.0",
                     zipURL: String = "https://github.com/runtuck/lidlog/releases/download/v1.1.0/Lidlog-1.1.0.zip",
                     sumsURL: String = "https://github.com/runtuck/lidlog/releases/download/v1.1.0/SHA256SUMS.txt",
                     zipName: String = "Lidlog-1.1.0.zip", size: Int = 1_400_000, prerelease: Bool = false) -> Data {
        let obj: [String: Any] = [
            "tag_name": tag, "html_url": page, "draft": false, "prerelease": prerelease,
            "assets": [
                ["name": zipName, "browser_download_url": zipURL, "size": size],
                ["name": "SHA256SUMS.txt", "browser_download_url": sumsURL, "size": 170],
            ],
        ]
        return try! JSONSerialization.data(withJSONObject: obj)
    }

    func testParsesGoodRelease() throws {
        let r = try ReleaseParser.parse(releaseJSON())
        XCTAssertEqual(r.version.description, "1.1.0")
        XCTAssertEqual(r.appZipName, "Lidlog-1.1.0.zip")
        XCTAssertTrue(Updater(transport: FakeTransport(), currentVersion: AppVersion("1.0.0")!).isNewer(r))
        XCTAssertFalse(Updater(transport: FakeTransport(), currentVersion: AppVersion("1.1.0")!).isNewer(r))
        XCTAssertFalse(Updater(transport: FakeTransport(), currentVersion: AppVersion("1.2.0")!).isNewer(r))
    }

    func testRejectsUntrustedReleases() {
        let evil = [
            releaseJSON(zipURL: "https://evil.example/Lidlog-1.1.0.zip"),
            releaseJSON(zipURL: "http://github.com/runtuck/lidlog/releases/download/v1.1.0/Lidlog-1.1.0.zip"),
            releaseJSON(zipURL: "https://github.com/someoneelse/lidlog/releases/download/v1.1.0/Lidlog-1.1.0.zip"),
            releaseJSON(zipURL: "https://github.com/runtuck/lidlog/releases/download/../../x/Lidlog-1.1.0.zip"),
            releaseJSON(zipURL: "https://user@github.com/runtuck/lidlog/releases/download/v1.1.0/Lidlog-1.1.0.zip"),
            releaseJSON(sumsURL: "https://example.com/SHA256SUMS.txt"),
            releaseJSON(page: "https://evil.example/runtuck/lidlog/releases/tag/v1.1.0"),
        ]
        for data in evil { XCTAssertThrowsError(try ReleaseParser.parse(data)) }
        XCTAssertThrowsError(try ReleaseParser.parse(releaseJSON(tag: "latest")))
        XCTAssertThrowsError(try ReleaseParser.parse(releaseJSON(prerelease: true)))
        XCTAssertThrowsError(try ReleaseParser.parse(releaseJSON(zipName: "Lidlog-9.9.9.zip")))   // name must match tag
        XCTAssertThrowsError(try ReleaseParser.parse(releaseJSON(size: 500_000_000)))
        XCTAssertThrowsError(try ReleaseParser.parse(Data("not json".utf8)))
        XCTAssertThrowsError(try ReleaseParser.parse(Data(repeating: 32, count: 600_000)))
    }

    func testRedirectHosts() {
        XCTAssertTrue(UpdatePolicy.isTrustedRedirect(URL(string: "https://objects.githubusercontent.com/x")!))
        XCTAssertTrue(UpdatePolicy.isTrustedRedirect(URL(string: "https://release-assets.githubusercontent.com/x")!))
        XCTAssertFalse(UpdatePolicy.isTrustedRedirect(URL(string: "http://objects.githubusercontent.com/x")!))
        XCTAssertFalse(UpdatePolicy.isTrustedRedirect(URL(string: "https://githubusercontent.com.evil.example/x")!))
    }

    // MARK: Checksums

    func testChecksumParsingAndComparison() throws {
        let a = String(repeating: "a", count: 64), b = String(repeating: "b", count: 64)
        let text = "\(a)  Lidlog-1.1.0.zip\n\(b)  lidlog-cli-1.1.0.zip\nshort  other.zip\n"
        XCTAssertEqual(Checksums.expected(for: "Lidlog-1.1.0.zip", in: text), a)
        XCTAssertEqual(Checksums.expected(for: "lidlog-cli-1.1.0.zip", in: text), b)
        XCTAssertNil(Checksums.expected(for: "other.zip", in: text))
        XCTAssertNil(Checksums.expected(for: "missing.zip", in: text))
        XCTAssertEqual(Checksums.expected(for: "x.zip", in: "\(a.uppercased()) *x.zip"), a)
        XCTAssertTrue(Checksums.matches(a, a.uppercased()))
        XCTAssertFalse(Checksums.matches(a, b))
        XCTAssertFalse(Checksums.matches("", ""))

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("sha-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("abc".utf8).write(to: file)
        XCTAssertEqual(try Checksums.sha256(of: file),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    // MARK: End to end, against a local fixture release

    var work: URL!

    override func setUpWithError() throws {
        work = FileManager.default.temporaryDirectory.appendingPathComponent("lidlog-updater-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: work) }

    /// A minimal app bundle, ad hoc signed like the real releases.
    func makeApp(at url: URL, version: String, bundleID: String = "com.runtuck.lidlog") throws {
        let macos = url.appendingPathComponent("Contents/MacOS")
        try FileManager.default.createDirectory(at: macos, withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleIdentifier": bundleID, "CFBundleShortVersionString": version,
                                    "CFBundleExecutable": "Lidlog", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: url.appendingPathComponent("Contents/Info.plist"))
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: macos.appendingPathComponent("Lidlog").path)
        try Updater.run("/usr/bin/codesign", ["--force", "-s", "-", url.path])
    }

    func makeRelease(version: String, bundleID: String = "com.runtuck.lidlog", corruptSum: Bool = false,
                     extraFile: Bool = false) throws -> (ReleaseInfo, FakeTransport) {
        let build = work.appendingPathComponent("build-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: build, withIntermediateDirectories: true)
        try makeApp(at: build.appendingPathComponent("Lidlog.app"), version: version, bundleID: bundleID)
        if extraFile { try Data("#!/bin/sh\n".utf8).write(to: build.appendingPathComponent("install.sh")) }
        let zip = work.appendingPathComponent("Lidlog-\(version).zip")
        try Updater.run("/usr/bin/ditto", ["-c", "-k", build.path, zip.path])
        var sum = try Checksums.sha256(of: zip)
        if corruptSum { sum = String(sum.reversed()) }
        let base = "https://github.com/runtuck/lidlog/releases/download/v\(version)/"
        let release = try ReleaseParser.parse(releaseJSON(
            tag: "v\(version)", page: "https://github.com/runtuck/lidlog/releases/tag/v\(version)",
            zipURL: base + "Lidlog-\(version).zip", sumsURL: base + "SHA256SUMS.txt",
            zipName: "Lidlog-\(version).zip",
            size: (try FileManager.default.attributesOfItem(atPath: zip.path)[.size] as? Int) ?? 0))
        let transport = FakeTransport(files: [
            release.appZip: try Data(contentsOf: zip),
            release.checksums: Data("\(sum)  Lidlog-\(version).zip\n".utf8),
        ])
        return (release, transport)
    }

    func installed(_ target: URL) -> String? {
        (NSDictionary(contentsOf: target.appendingPathComponent("Contents/Info.plist")) as? [String: Any])?[
            "CFBundleShortVersionString"] as? String
    }

    func testEndToEndUpdateReplacesTheApp() async throws {
        let target = work.appendingPathComponent("Applications/Lidlog.app")
        try makeApp(at: target, version: "1.0.0")
        let (release, transport) = try makeRelease(version: "1.1.0")
        let updater = Updater(transport: transport, currentVersion: AppVersion("1.0.0")!)
        XCTAssertTrue(updater.isNewer(release))
        _ = try await updater.install(release, replacing: target)
        XCTAssertEqual(installed(target), "1.1.0")
        XCTAssertTrue(Updater.codesignVerify(target))
        // No staging copies left behind.
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: target.deletingLastPathComponent().path)
        XCTAssertEqual(leftovers, ["Lidlog.app"])
    }

    func testBadDownloadsLeaveTheAppAlone() async throws {
        let target = work.appendingPathComponent("Applications/Lidlog.app")
        try makeApp(at: target, version: "1.0.0")
        let cases: [(String, Bool, Bool, String)] = [
            ("1.1.0", false, false, "com.example.other"),  // wrong bundle id
            ("1.1.1", true, false, "com.runtuck.lidlog"),  // checksum mismatch
            ("1.1.2", false, true, "com.runtuck.lidlog"),  // extra file in the zip
        ]
        for (version, corrupt, extra, id) in cases {
            let (release, transport) = try makeRelease(version: version, bundleID: id, corruptSum: corrupt, extraFile: extra)
            let updater = Updater(transport: transport, currentVersion: AppVersion("1.0.0")!)
            do {
                _ = try await updater.install(release, replacing: target)
                XCTFail("\(version) should have been rejected")
            } catch {}
            XCTAssertEqual(installed(target), "1.0.0", version)
        }
        // A broken signature is caught too.
        let (release, transport) = try makeRelease(version: "1.2.0")
        var updater = Updater(transport: transport, currentVersion: AppVersion("1.0.0")!)
        updater.verifySignature = { _ in false }
        do { _ = try await updater.install(release, replacing: target); XCTFail() } catch {}
        XCTAssertEqual(installed(target), "1.0.0")
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: target.deletingLastPathComponent().path)
        XCTAssertEqual(leftovers, ["Lidlog.app"])
    }

    func testZipEntriesAreChecked() throws {
        let build = work.appendingPathComponent("evil")
        try FileManager.default.createDirectory(at: build.appendingPathComponent("Lidlog.app/Contents"),
                                                withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: build.appendingPathComponent("Lidlog.app/Contents/x").path,
                                                   withDestinationPath: "/etc")
        let zip = work.appendingPathComponent("evil.zip")
        try Updater.run("/usr/bin/ditto", ["-c", "-k", build.path, zip.path])
        XCTAssertThrowsError(try Updater.checkZipEntries(zip))

        let good = work.appendingPathComponent("good")
        try makeApp(at: good.appendingPathComponent("Lidlog.app"), version: "1.1.0")
        let goodZip = work.appendingPathComponent("good.zip")
        try Updater.run("/usr/bin/ditto", ["-c", "-k", good.path, goodZip.path])
        XCTAssertNoThrow(try Updater.checkZipEntries(goodZip))
    }

    func testWrongDownloadSizeIsRejected() async throws {
        let target = work.appendingPathComponent("Applications/Lidlog.app")
        try makeApp(at: target, version: "1.0.0")
        var (release, transport) = try makeRelease(version: "1.1.0")
        release.appZipSize += 1
        let updater = Updater(transport: transport, currentVersion: AppVersion("1.0.0")!)
        do { _ = try await updater.install(release, replacing: target); XCTFail() } catch {}
        XCTAssertEqual(installed(target), "1.0.0")
    }

    func testMissingChecksumIsRejected() async throws {
        let target = work.appendingPathComponent("Applications/Lidlog.app")
        try makeApp(at: target, version: "1.0.0")
        let (release, transport) = try makeRelease(version: "1.1.0")
        transport.files[release.checksums] = Data("nothing useful here\n".utf8)
        let updater = Updater(transport: transport, currentVersion: AppVersion("1.0.0")!)
        do { _ = try await updater.install(release, replacing: target); XCTFail() } catch {
            XCTAssertEqual(error as? UpdateError, .checksumMissing)
        }
        XCTAssertEqual(installed(target), "1.0.0")
    }
}

/// Serves fixed files instead of the network.
final class FakeTransport: UpdateTransport, @unchecked Sendable {
    var files: [URL: Data]
    init(files: [URL: Data] = [:]) { self.files = files }

    func data(from url: URL, limit: Int) async throws -> Data {
        guard let d = files[url] else { throw UpdateError.badResponse("404") }
        guard d.count <= limit else { throw UpdateError.tooLarge }
        return d
    }

    func download(from url: URL, limit: Int, into directory: URL) async throws -> URL {
        let d = try await data(from: url, limit: limit)
        let dest = directory.appendingPathComponent(UUID().uuidString + ".download")
        try d.write(to: dest)
        return dest
    }
}

/// Talks to the real GitHub release. Off by default; run with LIDLOG_LIVE_UPDATE_TEST=1 swift test --filter LiveUpdate
final class LiveUpdateTests: XCTestCase {
    func testRealReleaseDownloadsAndVerifies() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LIDLOG_LIVE_UPDATE_TEST"] == "1")
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("lidlog-live-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: work) }
        let target = work.appendingPathComponent("Applications/Lidlog.app")
        try UpdaterTests().makeApp(at: target, version: "0.9.0")
        let updater = Updater(transport: URLSessionTransport(), currentVersion: AppVersion("0.9.0")!)
        let release = try await updater.latest()
        XCTAssertTrue(updater.isNewer(release))
        _ = try await updater.install(release, replacing: target)
        let info = NSDictionary(contentsOf: target.appendingPathComponent("Contents/Info.plist")) as? [String: Any]
        XCTAssertEqual(info?["CFBundleShortVersionString"] as? String, release.version.description)
        XCTAssertTrue(Updater.codesignVerify(target))
    }
}

final class VersionTests: XCTestCase {
    func testVersionMatchesVersionFile() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("VERSION")
        let text = try String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(LidlogVersion.current, text)
        XCTAssertNotNil(AppVersion(LidlogVersion.current))
    }
}
