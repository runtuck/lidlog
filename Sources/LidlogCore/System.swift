import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt

/// Errors from reading system state.
public enum LidlogError: Error, LocalizedError, Equatable {
    case pmsetMissing
    case pmsetFailed(status: Int32)
    case emptyOutput
    case tooLarge

    public var errorDescription: String? {
        switch self {
        case .pmsetMissing: "Lidlog could not find /usr/bin/pmset on this Mac."
        case .pmsetFailed(let status): "pmset stopped with an error (code \(status))."
        case .emptyOutput: "pmset returned no data."
        case .tooLarge: "The power log is larger than Lidlog can read safely."
        }
    }
}

/// Runs `/usr/bin/pmset` with fixed arguments. No shell, absolute path, output size capped.
public enum PMSet {
    public static let path = "/usr/bin/pmset"
    /// 128 MB cap on output so a runaway log cannot exhaust memory.
    static let maxOutput = 128 * 1024 * 1024

    public enum Query: Sendable {
        case log
        case assertions
        case settings

        var arguments: [String] {
            switch self {
            case .log: ["-g", "log"]
            case .assertions: ["-g", "assertions"]
            case .settings: ["-g"]
            }
        }
    }

    public static func run(_ query: Query, executable: String = path) throws -> String {
        String(decoding: try runData(query, executable: executable), as: UTF8.self)
    }

    /// Runs pmset and returns its raw output.
    public static func runData(_ query: Query, executable: String = path) throws -> Data {
        guard FileManager.default.isExecutableFile(atPath: executable) else { throw LidlogError.pmsetMissing }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = query.arguments
        process.environment = ["LANG": "C", "LC_ALL": "C", "PATH": "/usr/bin:/bin"]
        process.standardInput = FileHandle.nullDevice
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        try process.run()

        // Read until EOF before waiting, so a full pipe never deadlocks. Large reads inside an autorelease pool
        // keep memory flat (small availableData chunks pile up as autoreleased objects on worker threads).
        // Plain read(2) into one reused buffer: no per-chunk objects, so memory stays close to the output size.
        var data = Data()
        data.reserveCapacity(32 * 1024 * 1024)
        let fd = out.fileHandleForReading.fileDescriptor
        var tooLarge = false
        var readFailed = false
        let bufferSize = 1024 * 1024
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 16)
        defer { buffer.deallocate() }
        while true {
            let n = read(fd, buffer, bufferSize)
            if n < 0 {
                if errno == EINTR { continue }
                readFailed = true
                process.terminate()
                break
            }
            if n == 0 { break }
            data.append(buffer.assumingMemoryBound(to: UInt8.self), count: n)
            if data.count > maxOutput {
                tooLarge = true
                process.terminate()
                break
            }
        }
        if tooLarge || readFailed {
            process.waitUntilExit()
            throw tooLarge ? LidlogError.tooLarge : LidlogError.pmsetFailed(status: -1)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw LidlogError.pmsetFailed(status: process.terminationStatus) }
        guard data.contains(where: { $0 > 32 }) else { throw LidlogError.emptyOutput }
        return data
    }
}

/// Current battery state from IOKit power sources.
public struct BatteryState: Sendable, Equatable {
    public var hasBattery: Bool
    public var charge: Int?
    public var onAC: Bool

    public static func current() -> BatteryState {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return BatteryState(hasBattery: false, charge: nil, onAC: true)
        }
        let source = IOPSGetProvidingPowerSourceType(blob)?.takeUnretainedValue() as String?
        let onAC = source == kIOPMACPowerKey
        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            guard (desc[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            let current = desc[kIOPSCurrentCapacityKey] as? Int
            let max = desc[kIOPSMaxCapacityKey] as? Int
            var pct: Int?
            if let current, let max, max > 0 { pct = Swift.max(0, Swift.min(100, Int((Double(current) / Double(max) * 100).rounded()))) }
            return BatteryState(hasBattery: true, charge: pct, onAC: onAC)
        }
        return BatteryState(hasBattery: false, charge: nil, onAC: true)
    }
}

/// Listens for system sleep and wake with `IORegisterForSystemPower` and records a snapshot at each.
///
/// The callback runs on the main run loop. It always allows sleep (Lidlog never delays or blocks sleep).
public final class SleepWatcher: @unchecked Sendable {
    // IOKit message constants (iokit_common_msg macros do not import into Swift).
    static let canSystemSleep: UInt32 = 0xE000_0270
    static let systemWillSleep: UInt32 = 0xE000_0280
    static let systemHasPoweredOn: UInt32 = 0xE000_0300

    private var rootPort: io_connect_t = 0
    private var notifier: io_object_t = 0
    private var notifyPort: IONotificationPortRef?
    private let store: SnapshotStore
    private let onEvent: @Sendable (BatterySnapshot.Kind) -> Void

    public init(store: SnapshotStore, onEvent: @escaping @Sendable (BatterySnapshot.Kind) -> Void = { _ in }) {
        self.store = store
        self.onEvent = onEvent
    }

    @discardableResult
    public func start() -> Bool {
        guard rootPort == 0 else { return true }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        rootPort = IORegisterForSystemPower(refcon, &notifyPort, { refcon, _, messageType, argument in
            guard let refcon else { return }
            let watcher = Unmanaged<SleepWatcher>.fromOpaque(refcon).takeUnretainedValue()
            watcher.handle(messageType: messageType, argument: argument)
        }, &notifier)
        guard rootPort != 0, let notifyPort else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(notifyPort).takeUnretainedValue(),
                           .commonModes)
        return true
    }

    public func stop() {
        guard rootPort != 0 else { return }
        if let notifyPort {
            CFRunLoopRemoveSource(CFRunLoopGetMain(),
                                  IONotificationPortGetRunLoopSource(notifyPort).takeUnretainedValue(), .commonModes)
        }
        IODeregisterForSystemPower(&notifier)
        IOServiceClose(rootPort)
        if let notifyPort { IONotificationPortDestroy(notifyPort) }
        rootPort = 0
        notifyPort = nil
    }

    deinit { stop() }

    private func handle(messageType: UInt32, argument: UnsafeMutableRawPointer?) {
        switch messageType {
        case Self.canSystemSleep:
            IOAllowPowerChange(rootPort, Int(bitPattern: argument))
        case Self.systemWillSleep:
            // Take the reading (one IOKit call and one short file append), then let sleep go ahead.
            // macOS also stops waiting on its own after 30 seconds, so this can never hold sleep off.
            record(.willSleep)
            IOAllowPowerChange(rootPort, Int(bitPattern: argument))
        case Self.systemHasPoweredOn:
            // Also sent for dark wakes. The app records full wakes from NSWorkspace instead,
            // so Lidlog does no work while the Mac wakes in the dark.
            break
        default:
            break
        }
    }

    public func record(_ kind: BatterySnapshot.Kind, now: Date = Date()) {
        let state = BatteryState.current()
        guard state.hasBattery else { return }
        try? store.append(BatterySnapshot(date: now, kind: kind, charge: state.charge, onAC: state.onAC))
        onEvent(kind)
    }
}
