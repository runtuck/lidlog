import AppKit
import LidlogCore
import SwiftUI

@main
struct LidlogMain: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // The menu bar item, its panel and the details window are AppKit (see StatusPanel.swift).
        Settings { EmptyView() }
            .commands {
                // While Details is open Lidlog has an app menu; its Settings item opens the Settings tab.
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") { delegate.showDetails(.settings) }
                        .keyboardShortcut(",")
                }
                CommandGroup(replacing: .newItem) {}
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel?
    private var statusPanel: StatusPanelController?
    private var details: DetailWindowController?

    func showDetails(_ tab: AppModel.DetailTab) { details?.show(tab) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        let screenshots = args.contains("--screenshots")
        let model = AppModel(demo: args.contains("--demo") || screenshots)
        self.model = model
        if !screenshots {
            let details = DetailWindowController(model: model)
            self.details = details
            statusPanel = StatusPanelController(model: model) { tab in details.show(tab) }
            if args.contains("--open-panel") { statusPanel?.show() }
        }
        if let i = args.firstIndex(of: "--screenshots"), i + 1 < args.count {
            let dir = URL(fileURLWithPath: (args[i + 1] as NSString).expandingTildeInPath)
            Task { @MainActor in
                await ScreenshotRenderer.renderAll(to: dir)
                NSApp.terminate(nil)
            }
        }
    }
}
