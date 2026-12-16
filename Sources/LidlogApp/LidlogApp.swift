import AppKit
import LidlogCore
import SwiftUI

@main
struct LidlogMain: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model: AppModel

    init() {
        let args = CommandLine.arguments
        let demo = args.contains("--demo") || args.contains("--screenshots") || args.contains("--screenshots-real")
        _model = State(initialValue: AppModel(demo: demo))
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView(model: model)
        } label: {
            Image(systemName: model.menuBarSymbol)
                .accessibilityLabel(model.menuBarHelp)
                .help(model.menuBarHelp)
        }
        .menuBarExtraStyle(.window)

        Window("Lidlog", id: "details") {
            DetailView(model: model)
        }
        .defaultSize(width: 960, height: 680)
        .windowResizability(.contentMinSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--screenshots"), i + 1 < args.count {
            let dir = URL(fileURLWithPath: (args[i + 1] as NSString).expandingTildeInPath)
            Task { @MainActor in
                await ScreenshotRenderer.renderAll(to: dir)
                NSApp.terminate(nil)
            }
        } else if let i = args.firstIndex(of: "--screenshots-real"), i + 1 < args.count {
            let dir = URL(fileURLWithPath: (args[i + 1] as NSString).expandingTildeInPath)
            Task { @MainActor in
                await ScreenshotRenderer.renderReal(to: dir)
                NSApp.terminate(nil)
            }
        }
    }
}
