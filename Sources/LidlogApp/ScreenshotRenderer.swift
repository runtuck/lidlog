import AppKit
import LidlogCore
import SwiftUI

/// Renders the real views with demo data to PNG files (`--screenshots <folder>`), for the README and the video.
/// Uses AppKit's own view caching, so no Screen Recording permission is needed.
@MainActor
enum ScreenshotRenderer {
    static func renderAll(to dir: URL) async {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for scheme in [ColorScheme.light, .dark] {
            let suffix = scheme == .dark ? "dark" : "light"
            let model = AppModel(demo: true)
            await render(MenuView(model: model, isSnapshot: true), size: nil, width: 360, scheme: scheme,
                         to: dir.appendingPathComponent("menu-\(suffix).png"))
            for (tab, name) in [(AppModel.DetailTab.nights, "nights"), (.live, "live"), (.settings, "settings"),
                                (.about, "about")] {
                let m = AppModel(demo: true)
                m.detailTab = tab
                m.selectedNight = m.history.first { $0.darkWakeCount > 40 }?.id ?? m.history.first?.id
                await render(DetailView(model: m, isSnapshot: true), size: CGSize(width: 1040, height: 760), width: nil, scheme: scheme,
                             to: dir.appendingPathComponent("detail-\(name)-\(suffix).png"))
            }
            // Tall render of the nights view for the launch video (scrolls through reasons and wakes).
            let t = AppModel(demo: true)
            t.detailTab = .nights
            t.selectedNight = t.history.first { $0.darkWakeCount > 40 }?.id ?? t.history.first?.id
            await render(DetailView(model: t, isSnapshot: true), size: CGSize(width: 1040, height: 2300), width: nil,
                         scheme: scheme, to: dir.appendingPathComponent("detail-nights-tall-\(suffix).png"))
            let w = AppModel(demo: true)
            w.showWeek = true
            w.selectedNight = nil
            await render(DetailView(model: w, isSnapshot: true), size: CGSize(width: 1040, height: 760), width: nil, scheme: scheme,
                         to: dir.appendingPathComponent("detail-week-\(suffix).png"))
        }
        await renderPanel(to: dir)
        await renderPanel(to: dir, update: true)
    }

    /// The real menu bar panel (rounded corners, hairline edge), drawn off screen from its layer tree.
    /// The blurred material shows as a flat tint here because nothing sits behind an off-screen window.
    static func renderPanel(to dir: URL, update: Bool = false) async {
        for scheme in [ColorScheme.light, .dark] {
            let suffix = (update ? "update-" : "") + (scheme == .dark ? "dark" : "light")
            let model = AppModel(demo: true)
            if update { model.showUpdateForScreenshot() }
            let panel = MenuPanel(content: MenuView(model: model, isSnapshot: true)) {}
            panel.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            let size = panel.fittingContentSize
            panel.setFrame(NSRect(x: -6000, y: 200, width: size.width, height: size.height), display: true)
            panel.orderFrontRegardless()
            try? await Task.sleep(for: .milliseconds(1200))
            guard let view = panel.contentView, let layer = view.layer else { continue }
            let scale: CGFloat = 2
            let pad: CGFloat = 24
            let w = Int((size.width + pad * 2) * scale), h = Int((size.height + pad * 2) * scale)
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.scaleBy(x: scale, y: scale)
            // A plain desktop colour behind the panel, so the rounded corners are visible.
            ctx.setFillColor(scheme == .dark ? CGColor(gray: 0.32, alpha: 1) : CGColor(gray: 0.78, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: size.width + pad * 2, height: size.height + pad * 2))
            ctx.translateBy(x: pad, y: pad)
            let path = CGPath(roundedRect: CGRect(origin: .zero, size: size),
                              cornerWidth: StatusPanelController.cornerRadius,
                              cornerHeight: StatusPanelController.cornerRadius, transform: nil)
            ctx.addPath(path)
            ctx.setFillColor(scheme == .dark ? CGColor(gray: 0.17, alpha: 1) : CGColor(gray: 0.95, alpha: 1))
            ctx.fillPath()
            layer.render(in: ctx)
            if let image = ctx.makeImage() {
                let rep = NSBitmapImageRep(cgImage: image)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: dir.appendingPathComponent("panel-\(suffix).png"))
            }
            panel.orderOut(nil)
        }
    }

    static func render<V: View>(_ view: V, size: CGSize?, width: CGFloat?, scheme: ColorScheme, to url: URL) async {
        let root = view
            .environment(\.colorScheme, scheme)
            .background(scheme == .dark ? Color(white: 0.13) : Color(white: 0.97))
        let host = NSHostingView(rootView: root)
        host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        var frameSize = size ?? .zero
        if size == nil {
            host.frame = CGRect(x: 0, y: 0, width: width ?? 360, height: 10)
            frameSize = host.fittingSize
            frameSize.width = width ?? frameSize.width
        }
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -4000, y: -4000), size: frameSize),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = host.appearance
        window.contentView = host
        window.orderFrontRegardless()
        host.frame = CGRect(origin: .zero, size: frameSize)
        host.layoutSubtreeIfNeeded()
        // Let SwiftUI, Charts and lists settle.
        try? await Task.sleep(for: .milliseconds(900))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
        window.orderOut(nil)
    }
}
