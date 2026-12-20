import Foundation

/// Puts the `lidlog` command that ships inside Lidlog.app on your PATH by linking it into a folder in your home
/// folder. No admin password: it never writes outside your home folder, and it never replaces a file it did not make.
public struct CLIInstaller: Sendable {
    public enum Status: Equatable, Sendable {
        case notInstalled
        /// Linked to this app's copy.
        case installed
        /// A link to another copy of Lidlog (for example an old one); installing points it at this one.
        case linkedElsewhere(String)
        /// Something else is already there; Lidlog leaves it alone.
        case blocked(String)
    }

    public enum InstallError: Error, Equatable, LocalizedError {
        case noBundledTool
        case translocated
        case blocked(String)
        case failed(String)

        public var errorDescription: String? {
            switch self {
            case .noBundledTool: "This copy of Lidlog does not include the command-line tool."
            case .translocated: "Move Lidlog to your Applications folder first, then open it from there, so the link keeps working."
            case .blocked(let path): "\(path) already exists and is not Lidlog's. Lidlog left it alone."
            case .failed(let why): why
            }
        }
    }

    /// The tool inside the app bundle.
    public var tool: URL
    /// Where the link goes, for example ~/.local/bin/lidlog.
    public var link: URL

    public init(appBundle: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        tool = appBundle.appendingPathComponent("Contents/Helpers/lidlog")
        link = home.appendingPathComponent(".local/bin/lidlog")
        allowedAppFolders = ["/Applications/", home.path + "/Applications/"]
    }

    public init(tool: URL, link: URL) {
        self.tool = tool
        self.link = link
    }

    /// The line to add to ~/.zshrc when the folder is not on your PATH yet.
    public var pathLine: String { "export PATH=\"$HOME/.local/bin:$PATH\"" }

    public var status: Status {
        let fm = FileManager.default
        guard let target = try? fm.destinationOfSymbolicLink(atPath: link.path) else {
            return (try? fm.attributesOfItem(atPath: link.path)) == nil ? .notInstalled : .blocked(link.path)
        }
        let resolved = URL(fileURLWithPath: target, relativeTo: link.deletingLastPathComponent()).standardizedFileURL
        if resolved.path == tool.standardizedFileURL.path { return .installed }
        return Self.isLidlogTool(resolved) ? .linkedElsewhere(resolved.path) : .blocked(link.path)
    }

    /// The tool inside a Lidlog.app: the path must end in Lidlog.app/Contents/Helpers/lidlog, and if that app is
    /// still there its bundle id must be Lidlog's.
    static func isLidlogTool(_ url: URL) -> Bool {
        guard url.path.lowercased().hasSuffix("/lidlog.app/contents/helpers/lidlog") else { return false }
        let plist = url.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Info.plist")
        guard let info = NSDictionary(contentsOf: plist) else { return true }  // a moved or deleted old copy
        return info["CFBundleIdentifier"] as? String == "com.runtuck.lidlog"
    }

    /// Folders the app has to live in before Lidlog links to it, so the link does not break when a disk image is
    /// ejected or a download is moved.
    public var allowedAppFolders: [String] = ["/Applications/",
                                              FileManager.default.homeDirectoryForCurrentUser.path + "/Applications/"]

    /// Removes the link itself. unlink(2) never follows a link and never removes a folder.
    private func removeLink() throws {
        if unlink(link.path) != 0, errno != ENOENT {
            throw InstallError.failed("Could not remove \(link.path): \(String(cString: strerror(errno)))")
        }
    }

    public func install() throws {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: tool.path) else { throw InstallError.noBundledTool }
        guard !tool.path.contains("/AppTranslocation/"),
              allowedAppFolders.contains(where: { tool.standardizedFileURL.path.hasPrefix($0) })
        else { throw InstallError.translocated }
        switch status {
        case .installed: return
        case .blocked(let path): throw InstallError.blocked(path)
        case .linkedElsewhere: try removeLink()
        case .notInstalled: break
        }
        do {
            try fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o755])
            try fm.createSymbolicLink(at: link, withDestinationURL: tool)
            // You already approved Lidlog.app when you first opened it. Its bundled tool still carries the download
            // flag, which would make Terminal show a second Gatekeeper prompt for the same app. Clear it on that one
            // file only; nothing else changes and failures are ignored.
            _ = removexattr(tool.path, "com.apple.quarantine", XATTR_NOFOLLOW)
        } catch {
            throw InstallError.failed("Could not create \(link.path): \(error.localizedDescription)")
        }
    }

    /// Removes the link, only if it is Lidlog's.
    public func uninstall() throws {
        switch status {
        case .installed, .linkedElsewhere: try removeLink()
        case .notInstalled: return
        case .blocked(let path): throw InstallError.blocked(path)
        }
    }
}
