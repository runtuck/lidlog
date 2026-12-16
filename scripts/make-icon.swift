// Renders Resources/AppIcon.icns from code, so the icon is reproducible. Run: swift scripts/make-icon.swift
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources")
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("Lidlog.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let inset = s * 0.09
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let path = NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.225, yRadius: rect.width * 0.225)
    let shadow = NSShadow()
    shadow.shadowBlurRadius = s * 0.02
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.01)
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSGradient(colors: [NSColor(calibratedRed: 0.20, green: 0.16, blue: 0.48, alpha: 1),
                        NSColor(calibratedRed: 0.05, green: 0.06, blue: 0.18, alpha: 1)])!
        .draw(in: path, angle: -90)
    NSGraphicsContext.restoreGraphicsState()
    // A thin battery bar along the bottom: the "log" in Lidlog.
    let bar = CGRect(x: rect.minX + rect.width * 0.2, y: rect.minY + rect.height * 0.16,
                     width: rect.width * 0.6, height: rect.height * 0.07)
    NSColor.white.withAlphaComponent(0.18).setFill()
    NSBezierPath(roundedRect: bar, xRadius: bar.height / 2, yRadius: bar.height / 2).fill()
    var fill = bar
    fill.size.width *= 0.72
    NSColor(calibratedRed: 0.38, green: 0.86, blue: 0.55, alpha: 1).setFill()
    NSBezierPath(roundedRect: fill, xRadius: bar.height / 2, yRadius: bar.height / 2).fill()
    // Moon and z's.
    let config = NSImage.SymbolConfiguration(pointSize: s * 0.42, weight: .medium)
        .applying(.init(paletteColors: [.white]))
    if let moon = NSImage(systemSymbolName: "moon.zzz.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(config) {
        let size = moon.size
        let origin = CGPoint(x: (s - size.width) / 2, y: rect.minY + rect.height * 0.34)
        moon.draw(in: CGRect(origin: origin, size: size))
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try render(1024).write(to: out.appendingPathComponent("AppIcon-1024.png"))
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", out.appendingPathComponent("AppIcon.icns").path]
try p.run()
p.waitUntilExit()
print(p.terminationStatus == 0 ? "Wrote \(out.path)/AppIcon.icns" : "iconutil failed")
