import Foundation
import XCTest
@testable import LidlogCore

final class CLIInstallerTests: XCTestCase {
    var home: URL!
    var app: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("lidlog-cli-\(UUID().uuidString)")
        app = home.appendingPathComponent("Applications/Lidlog.app")
        let helpers = app.appendingPathComponent("Contents/Helpers")
        try FileManager.default.createDirectory(at: helpers, withIntermediateDirectories: true)
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: helpers.appendingPathComponent("lidlog").path)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: home) }

    func testInstallAndUninstall() throws {
        let i = CLIInstaller(appBundle: app, home: home)
        XCTAssertEqual(i.status, .notInstalled)
        try i.install()
        XCTAssertEqual(i.status, .installed)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: i.link.path), i.tool.path)
        try i.install()  // twice is fine
        try i.uninstall()
        XCTAssertEqual(i.status, .notInstalled)
    }

    func testNeverReplacesSomeoneElsesFile() throws {
        let i = CLIInstaller(appBundle: app, home: home)
        try FileManager.default.createDirectory(at: i.link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\necho mine\n".utf8).write(to: i.link)
        XCTAssertEqual(i.status, .blocked(i.link.path))
        XCTAssertThrowsError(try i.install())
        XCTAssertThrowsError(try i.uninstall())
        XCTAssertEqual(try String(contentsOf: i.link, encoding: .utf8), "#!/bin/sh\necho mine\n")

        // A link to something that is not Lidlog is left alone too.
        try FileManager.default.removeItem(at: i.link)
        try FileManager.default.createSymbolicLink(atPath: i.link.path, withDestinationPath: "/usr/bin/true")
        XCTAssertEqual(i.status, .blocked(i.link.path))
        XCTAssertThrowsError(try i.install())
    }

    func testRepointsAnOldLidlogLink() throws {
        let i = CLIInstaller(appBundle: app, home: home)
        try FileManager.default.createDirectory(at: i.link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: i.link.path,
                                                   withDestinationPath: "/Volumes/Old/Lidlog.app/Contents/Helpers/lidlog")
        XCTAssertEqual(i.status, .linkedElsewhere("/Volumes/Old/Lidlog.app/Contents/Helpers/lidlog"))
        try i.install()
        XCTAssertEqual(i.status, .installed)
    }

    func testOtherAppsHelpersAndFoldersAreLeftAlone() throws {
        let i = CLIInstaller(appBundle: app, home: home)
        try FileManager.default.createDirectory(at: i.link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: i.link.path,
                                                   withDestinationPath: "/Applications/Other.app/Contents/Helpers/lidlog")
        XCTAssertEqual(i.status, .blocked(i.link.path))
        XCTAssertThrowsError(try i.uninstall())
        // A Lidlog.app path whose bundle id is someone else's is not Lidlog's either.
        let fake = home.appendingPathComponent("Fake/Lidlog.app/Contents")
        try FileManager.default.createDirectory(at: fake.appendingPathComponent("Helpers"), withIntermediateDirectories: true)
        try (["CFBundleIdentifier": "com.example.fake"] as NSDictionary).write(to: fake.appendingPathComponent("Info.plist"))
        XCTAssertFalse(CLIInstaller.isLidlogTool(fake.appendingPathComponent("Helpers/lidlog")))
        // A folder where the link should be is never deleted.
        try FileManager.default.removeItem(at: i.link)
        try FileManager.default.createDirectory(at: i.link, withIntermediateDirectories: true)
        try Data("keep".utf8).write(to: i.link.appendingPathComponent("file"))
        XCTAssertThrowsError(try i.install())
        XCTAssertThrowsError(try i.uninstall())
        XCTAssertTrue(FileManager.default.fileExists(atPath: i.link.appendingPathComponent("file").path))
    }

    func testRefusesAnAppOutsideApplications() throws {
        let dmg = home.appendingPathComponent("Volumes/Lidlog/Lidlog.app")
        try FileManager.default.createDirectory(at: dmg.appendingPathComponent("Contents/Helpers"),
                                                withIntermediateDirectories: true)
        try FileManager.default.copyItem(atPath: "/usr/bin/true",
                                         toPath: dmg.appendingPathComponent("Contents/Helpers/lidlog").path)
        XCTAssertThrowsError(try CLIInstaller(appBundle: dmg, home: home).install()) {
            XCTAssertEqual($0 as? CLIInstaller.InstallError, .translocated)
        }
    }

    func testRefusesWithoutTheToolOrWhenTranslocated() throws {
        let missing = CLIInstaller(appBundle: home.appendingPathComponent("Nope.app"), home: home)
        XCTAssertThrowsError(try missing.install()) { XCTAssertEqual($0 as? CLIInstaller.InstallError, .noBundledTool) }
        let t = home.appendingPathComponent("private/var/folders/x/AppTranslocation/ABC/d/Lidlog.app/Contents/Helpers")
        try FileManager.default.createDirectory(at: t, withIntermediateDirectories: true)
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: t.appendingPathComponent("lidlog").path)
        let trans = CLIInstaller(tool: t.appendingPathComponent("lidlog"),
                                 link: home.appendingPathComponent(".local/bin/lidlog"))
        XCTAssertThrowsError(try trans.install()) { XCTAssertEqual($0 as? CLIInstaller.InstallError, .translocated) }
    }
}
