import AppKit
import LidlogCore
import SwiftUI

/// Renders the real views with demo data to PNG files (`--screenshots <folder>`), for the README and the video.
/// Uses AppKit's own view caching, so no Screen Recording permission is needed.
@MainActor
enum ScreenshotRenderer {
    /// Development aid: renders the menu and nights view with this Mac's real data (`--screenshots-real <folder>`).
    static func renderReal(to dir: URL) async {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let model = AppModel(demo: false)
        for _ in 0..<120 where model.state == nil || model.isLoading {
            try? await Task.sleep(for: .milliseconds(250))
        }
        await render(MenuView(model: model, isSnapshot: true), size: nil, width: 360, scheme: .light,
                     to: dir.appendingPathComponent("real-menu.png"))
        for tab in [AppModel.DetailTab.nights, .live, .settings] {
            model.detailTab = tab
            await render(DetailView(model: model, isSnapshot: true), size: CGSize(width: 1040, height: 760),
                         width: nil, scheme: .dark, to: dir.appendingPathComponent("real-\(tab).png"))
        }
    }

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
            let w = AppModel(demo: true)
            w.showWeek = true
            w.selectedNight = nil
            await render(DetailView(model: w, isSnapshot: true), size: CGSize(width: 1040, height: 760), width: nil, scheme: scheme,
                         to: dir.appendingPathComponent("detail-week-\(suffix).png"))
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
