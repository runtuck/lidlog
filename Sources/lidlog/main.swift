import Foundation
import LidlogCore

let usage = """
lidlog: how much battery your Mac lost while asleep, and what woke it.

Usage:
  lidlog report [--markdown]   Last night's report (default)
  lidlog week [--markdown]     The last 7 days
  lidlog nights                One line per sleep period
  lidlog live                  Can my Mac sleep right now?
  lidlog settings              Risky power settings
  lidlog help

Options:
  --file <path>   Read a saved `pmset -g log` file instead of this Mac's log
  --demo          Use clearly fake demo data
  --no-archive    Do not read or update Lidlog's saved history
  --version       Print the version

Lidlog only reads. It never changes settings, needs no sudo and makes no network calls.
"""

let version = "1.0.0"

var args = Array(CommandLine.arguments.dropFirst())
@MainActor func flag(_ name: String) -> Bool {
    if let i = args.firstIndex(of: name) { args.remove(at: i); return true }
    return false
}
@MainActor func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name) else { return nil }
    guard i + 1 < args.count else {
        FileHandle.standardError.write(Data("lidlog: \(name) needs a value\n".utf8))
        exit(2)
    }
    let v = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return v
}

if flag("--version") { print("lidlog \(version)"); exit(0) }
if flag("--help") || flag("-h") { print(usage); exit(0) }
let demo = flag("--demo")
let markdown = flag("--markdown")
let noArchive = flag("--no-archive")
let file = option("--file")
let command = args.first ?? "report"
if args.count > 1 {
    FileHandle.standardError.write(Data("lidlog: unexpected argument \(args[1])\n\n\(usage)\n".utf8))
    exit(2)
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("lidlog: \(message)\n".utf8))
    exit(1)
}

let formatter = ReportFormatter()
let loader = Loader(useArchive: !noArchive && file == nil)

@MainActor func loadNights() -> [Night] {
    if demo { return DemoData.nights() }
    var text: String?
    if let file {
        let url = URL(fileURLWithPath: (file as NSString).expandingTildeInPath)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int else { fail("cannot read \(file)") }
        guard size < 512 * 1024 * 1024 else { fail("\(file) is too large") }
        guard let data = try? Data(contentsOf: url) else { fail("cannot read \(file)") }
        text = String(decoding: data, as: UTF8.self)
    }
    let result = loader.loadNights(logText: text)
    if result.nights.isEmpty, let error = result.error { fail(error) }
    return result.nights
}

switch command {
case "report":
    let nights = loadNights()
    guard let night = nights.lastNight else {
        print("No sleep periods yet. Close the lid for a while and try again.")
        exit(0)
    }
    print(markdown ? formatter.markdown(for: night) : formatter.text(for: night))
case "week":
    let nights = loadNights()
    let text = formatter.markdown(week: nights, endingAt: demo ? Date() : Date())
    print(text)
case "nights":
    let nights = loadNights().visible().sorted { $0.start < $1.start }
    if nights.isEmpty { print("No sleep periods yet.") }
    for n in nights {
        let lost = n.onPower ? "on power" : (n.batteryLost.map { "-\($0)%" } ?? "?")
        let rate = n.drainPerHour.map { "\(formatter.percent($0))%/h" } ?? ""
        print("\(formatter.span(n))  \(formatter.duration(n.duration))  \(lost) \(rate)  \(n.darkWakeCount) dark wakes")
    }
case "live":
    let report = demo ? DemoData.live() : loader.loadLive()
    guard let report else { fail("could not read pmset -g assertions") }
    print(report.headline)
    for a in report.blockers {
        let held = a.heldSeconds.map { " for \(formatter.duration(TimeInterval($0)))" } ?? ""
        print("  \(a.process) (pid \(a.pid)): \(a.plainType)\(held). \"\(a.name)\"")
    }
case "settings":
    let findings = demo ? DemoData.findings() : loader.loadFindings()
    if findings.isEmpty { print("No risky power settings found.") }
    for f in findings {
        print("\(f.severity == .warning ? "!" : "i") \(f.title)\n  \(f.detail)")
    }
case "help":
    print(usage)
default:
    FileHandle.standardError.write(Data("lidlog: unknown command \(command)\n\n\(usage)\n".utf8))
    exit(2)
}
