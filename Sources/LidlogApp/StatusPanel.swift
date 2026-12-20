import LidlogCore
import AppKit
import Observation
import SwiftUI

/// The menu bar item and its drop-down panel.
///
/// A plain `NSStatusItem` and a borderless panel replace SwiftUI's `MenuBarExtra(.window)`, which on recent macOS
/// can leave an empty band above the content and draws a square frame around it. This panel sits directly under the
/// menu bar, sizes itself to its content, uses the system popover material and has rounded corners.
@MainActor
final class StatusPanelController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var panel: MenuPanel?
    private var outsideClickMonitor: Any?
    private let openDetails: (AppModel.DetailTab) -> Void

    static let cornerRadius: CGFloat = 12
    /// Gap between the bottom of the menu bar and the top of the panel, like the system's own menu bar windows.
    static let gap: CGFloat = 4

    init(model: AppModel, openDetails: @escaping (AppModel.DetailTab) -> Void) {
        self.model = model
        self.openDetails = openDetails
        super.init()
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(toggle(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        updateIcon()
    }

    /// Keeps the icon and its tooltip in step with the model (coffee cup when something blocks sleep).
    private func updateIcon() {
        withObservationTracking {
            let symbol = model.menuBarSymbol
            let help = model.menuBarHelp
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: help)
            image?.isTemplate = true
            statusItem.button?.image = image
            statusItem.button?.toolTip = help
            statusItem.button?.setAccessibilityLabel(help)
        } onChange: { [weak self] in
            Task { @MainActor in self?.updateIcon() }
        }
    }

    @objc private func toggle(_ sender: Any?) {
        if panel?.isVisible == true { close() } else { show() }
    }

    func show() {
        if panel?.isVisible == true { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        position(panel)
        panel.orderFrontRegardless()
        panel.makeKey()
        statusItem.button?.highlight(true)
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in
            Task { @MainActor in self?.close() }
        }
    }

    func close() {
        panel?.orderOut(nil)
        statusItem.button?.highlight(false)
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m) }
        outsideClickMonitor = nil
    }

    private func makePanel() -> MenuPanel {
        let root = MenuView(model: model, onOpenDetails: { [weak self] tab in
            self?.close()
            self?.openDetails(tab)
        })
        let panel = MenuPanel(content: root) { [weak self] in
            guard let self, let panel = self.panel, panel.isVisible else { return }
            self.position(panel)
        }
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.close() }
        return panel
    }

    /// Top edge just under the menu bar, centred on the icon, kept on the icon's screen.
    private func position(_ panel: MenuPanel) {
        let size = panel.fittingContentSize
        var anchor: CGRect?
        if let button = statusItem.button, let buttonWindow = button.window, buttonWindow.isVisible {
            anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        }
        // When a menu bar manager hides the icon there is no real anchor; the panel then opens top right under the
        // menu bar of the screen with the pointer, always fully on screen.
        let screens = NSScreen.screens.map { PanelPlacement.Screen(frame: $0.frame, visible: $0.visibleFrame) }
        let frame = PanelPlacement.frame(size: size, anchor: anchor, screens: screens, mouse: NSEvent.mouseLocation,
                                         gap: Self.gap)
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    func windowDidResignKey(_ notification: Notification) {
        // Clicking another app or the desktop closes the panel, like a menu.
        if let panel, NSApp.keyWindow !== panel { close() }
    }
}

/// Borderless, rounded, non-activating panel that hosts the SwiftUI menu.
@MainActor
final class MenuPanel: NSPanel {
    private let hosting: ResizingHostingView<AnyView>
    var onCancel: () -> Void = {}

    init<Content: View>(content: Content, onResize: @escaping () -> Void) {
        hosting = ResizingHostingView(rootView: AnyView(content), onResize: onResize)
        super.init(contentRect: NSRect(x: 0, y: 0, width: 360, height: 400),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        // This is the menu itself: it only appears when you click Lidlog's menu bar icon, on the Space where you
        // clicked, like any menu (that includes a full-screen app's menu bar). It closes as soon as you click away.
        // Real windows (Details, save panels) never do this; see DockPresence.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
        setAccessibilityTitle("Lidlog")
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow

        let background = NSVisualEffectView()
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = StatusPanelController.cornerRadius
        background.layer?.cornerCurve = .continuous
        background.layer?.masksToBounds = true
        // A hairline edge, as on system menus; drawn inside the rounded shape so there is no square frame.
        background.layer?.borderWidth = 0.5
        background.layer?.borderColor = NSColor.separatorColor.cgColor
        background.maskImage = Self.roundedMask(radius: StatusPanelController.cornerRadius)

        hosting.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: background.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])
        contentView = background
    }

    override var canBecomeKey: Bool { true }
    /// Escape closes the panel, like a menu.
    override func cancelOperation(_ sender: Any?) { onCancel() }
    override var canBecomeMain: Bool { false }

    var fittingContentSize: NSSize { hosting.fittingSize }

    /// A stretchable rounded-rect mask, so the material itself (not just a layer) has rounded corners.
    static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

/// Hosting view that reports when SwiftUI changes its ideal size (content loaded, a row appeared).
final class ResizingHostingView<Content: View>: NSHostingView<Content> {
    private let onResize: () -> Void

    init(rootView: Content, onResize: @escaping () -> Void) {
        self.onResize = onResize
        super.init(rootView: rootView)
        sizingOptions = [.intrinsicContentSize]
    }

    @MainActor required init(rootView: Content) { fatalError("use init(rootView:onResize:)") }
    @MainActor @preconcurrency required dynamic init?(coder: NSCoder) { fatalError("not used") }

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        DispatchQueue.main.async { [onResize] in onResize() }
    }
}

/// The details window, made directly in AppKit so the menu bar panel can open it without a SwiftUI scene.
@MainActor
final class DetailWindowController {
    private let model: AppModel
    private var window: NSWindow?
    private var holdsDock = false

    init(model: AppModel) { self.model = model }

    func show(_ tab: AppModel.DetailTab) {
        model.detailTab = tab
        // Opened from the menu, Details shows the period the menu was just showing.
        if tab == .nights, window?.isVisible != true || model.selectedNight == nil {
            model.selectedNight = model.lastNight?.id
            model.showWeek = false
        }
        let window = self.window ?? makeWindow()
        self.window = window
        if !holdsDock {
            holdsDock = true
            DockPresence.acquire()
        }
        // After the switch to a regular app, so macOS puts the window on a desktop instead of over a full-screen app.
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 680),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Lidlog"
        window.isReleasedWhenClosed = false
        // A normal window: it stays on the desktop Space it opened on, never joins other Spaces or full-screen apps.
        window.collectionBehavior = [.managed, .participatesInCycle, .fullScreenNone]
        window.contentMinSize = NSSize(width: 820, height: 560)
        window.contentView = NSHostingView(rootView: DetailView(model: model))
        window.center()
        window.setFrameAutosaveName("LidlogDetails")
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.holdsDock else { return }
                self.holdsDock = false
                DockPresence.release()
            }
        }
        return window
    }
}

/// Lidlog lives in the menu bar (LSUIElement). A menu bar-only app's windows float over full-screen apps, so while a
/// real window (Details, a save panel) is open Lidlog becomes a normal app with a Dock icon. macOS then opens the
/// window on a desktop Space, switching there from a full-screen app, like Finder does. Desk Deck does the same.
@MainActor
enum DockPresence {
    private static var holders = 0

    static func acquire() {
        holders += 1
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
    }

    static func release() {
        holders = max(0, holders - 1)
        if holders == 0, NSApp.activationPolicy() != .accessory { NSApp.setActivationPolicy(.accessory) }
    }
}
