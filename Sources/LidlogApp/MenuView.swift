import LidlogCore
import SwiftUI

/// The popover that opens from the menu bar icon.
struct MenuView: View {
    @Bindable var model: AppModel
    /// Opens the details window on a tab. The menu bar panel supplies it.
    var onOpenDetails: (AppModel.DetailTab) -> Void = { _ in }
    /// Screenshots render this view outside a menu bar; there the buttons that open windows do nothing.
    var isSnapshot = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            content
            Divider()
            liveRow
            if !model.warnings.isEmpty { settingsRow }
            if model.showFirstRunNote { firstRunNote }
            if model.updateAvailable || model.isInstallingUpdate { updateRow }
            Divider()
            actions
            if !model.updateAvailable { updateCheckRow }
            Footer()
        }
        .padding(14)
        .frame(width: 360)
        .tint(.lidlog)
        .onAppear {
            model.refreshLoginItemStatus()
            confirmingUpdate = false
        }
        .onChange(of: model.latestRelease?.version) { confirmingUpdate = false }
        .task {
            // While the menu is open, keep the live list fresh every 30 seconds.
            while !Task.isCancelled {
                model.refreshLive()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Lidlog").font(.headline)
            if model.isDemo { DemoBadge() }
            Spacer()
            if model.isLoading {
                ProgressView().controlSize(.small).accessibilityLabel("Loading")
            }
        }
    }

    // MARK: - Main content

    @ViewBuilder
    private var content: some View {
        if let night = model.lastNight {
            nightSummary(night)
        } else if model.state == nil {
            EmptyStateView(symbol: "moon.zzz", title: "Reading the power log…",
                           message: "This takes a few seconds the first time.")
        } else if let error = model.state?.logError {
            EmptyStateView(symbol: "exclamationmark.triangle", title: "Could not read the power log",
                           message: error, actionTitle: "Try Again") { model.reload() }
        } else {
            EmptyStateView(symbol: "moon.zzz", title: "No sleep yet",
                           message: "Close the lid for a while. Lidlog will show how much battery it used and what woke it.")
        }
    }

    private func nightSummary(_ night: Night) -> some View {
        let f = model.formatter
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(f.periodLabel(night).uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.lidlog)
                Text(f.span(night))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(f.headline(night))
                    .font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if let v = f.verdict(night) {
                    Text(v).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if !model.hasBattery {
                    Text("This Mac has no battery, so Lidlog shows sleep and wakes only.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)

            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    StatTile(title: "Battery lost", value: night.lostText(f),
                             detail: night.startCharge.flatMap { s in night.endCharge.map { "\(s)% to \($0)%" } },
                             symbol: "battery.50", tint: .green)
                    StatTile(title: "Per hour", value: night.rateText(f), detail: f.duration(night.duration),
                             symbol: "speedometer", tint: .orange)
                }
                GridRow {
                    StatTile(title: "Dark wakes", value: "\(night.darkWakeCount)",
                             detail: night.reachedDeepSleep ? "Reached deep sleep" : nil,
                             symbol: "moon.stars", tint: .indigo)
                    StatTile(title: "Awake in dark", value: f.shortAwake(night.secondsAwake),
                             symbol: "eye", tint: .teal)
                }
            }

            let reasons = night.topReasons(catalog: model.catalog, limit: 3)
            if !reasons.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("WHAT WOKE IT")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(reasons) { r in
                        ReasonRow(count: r, compact: true, formatter: f)
                    }
                }
            }
        }
    }

    // MARK: - Live and settings

    private var liveRow: some View {
        Button {
            showDetails(.live)
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: model.isBlocked ? "cup.and.heat.waves.fill" : "checkmark.circle.fill")
                    .foregroundStyle(model.isBlocked ? .orange : .green)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Can my Mac sleep right now?").font(.caption).foregroundStyle(.secondary)
                    Text(model.live?.headline ?? "Checking…")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Can my Mac sleep right now? \(model.live?.headline ?? "Checking")")
        .accessibilityHint("Shows which apps keep your Mac awake")
    }

    private var settingsRow: some View {
        Button {
            showDetails(.settings)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                    .accessibilityHidden(true)
                Text(model.warnings.count == 1 ? "1 setting may cost you battery"
                     : "\(model.warnings.count) settings may cost you battery")
                    .font(.callout)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.warnings.count == 1 ? "1 setting may cost you battery"
                            : "\(model.warnings.count) settings may cost you battery")
        .accessibilityHint("Shows the settings and how to change them")
    }

    private var firstRunNote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "sparkles").foregroundStyle(.tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Welcome to Lidlog").font(.callout.weight(.semibold))
                Text("The figures above already come from the macOS power log. From now on Lidlog also notes your battery each time the Mac sleeps and wakes, so after tonight they get more exact.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Got it") { model.firstRunDismissed = true }
                    .accessibilityLabel("Got it, hide the welcome note")
                    .controlSize(.small)
            }
        }
        .padding(10)
        .background(.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Actions

    private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("Details…") { showDetails(.nights) }
                    .keyboardShortcut("d")
                    .accessibilityLabel("Details")
                    .accessibilityHint("Opens every sleep period, the live view and settings")
                Menu("Export") {
                    Button("Save Night as Markdown…") { model.save(.night, night: model.lastNight) }
                    Button("Copy Night") { model.copy(.night, night: model.lastNight) }
                    Divider()
                    Button("Save Last 7 Days as Markdown…") { model.save(.week) }
                    Button("Copy Last 7 Days") { model.copy(.week) }
                }
                .fixedSize()
                .disabled(model.lastNight == nil)
                .accessibilityLabel("Export")
                Spacer()
                Button {
                    model.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Refresh")
                .accessibilityLabel("Refresh")
                .keyboardShortcut("r")
                .disabled(model.isLoading)
            }
            if let message = model.exportMessage {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Toggle("Open at login", isOn: Binding(get: { model.opensAtLogin },
                                                      set: { model.setOpensAtLogin($0) }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(model.isDemo)
                    .accessibilityLabel("Open at login")
                Spacer()
                Button("Quit Lidlog") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
                    .accessibilityLabel("Quit Lidlog")
            }
            if let message = model.loginItemMessage {
                HStack {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                    if model.loginItemNeedsApproval {
                        Button("Open") { model.openLoginItemsSettings() }.controlSize(.small)
                            .accessibilityLabel("Open Login Items settings")
                    }
                }
            }
        }
    }

    @State private var confirmingUpdate = false

    /// Updating right from the menu: one click, then a confirm, like Desk Deck.
    private var updateRow: some View {
        let version = model.latestRelease?.version.description ?? ""
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(.tint).accessibilityHidden(true)
                Text("Lidlog \(version) is available.").font(.callout)
                Spacer()
                if model.isInstallingUpdate {
                    ProgressView().controlSize(.small).accessibilityLabel("Updating")
                } else if !confirmingUpdate {
                    Button("Update to \(version)…") { confirmingUpdate = true }
                        .accessibilityLabel("Update to \(version)")
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            }
            if confirmingUpdate, !model.isInstallingUpdate {
                HStack(spacing: 8) {
                    Text("Lidlog will download \(version), check it and restart.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Cancel") { confirmingUpdate = false }.controlSize(.small)
                        .accessibilityLabel("Cancel update")
                    Button("Update and Restart") {
                        confirmingUpdate = false
                        model.installUpdate()
                    }
                    .accessibilityLabel("Update and restart Lidlog")
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            if let message = model.updateMessage {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Check for Updates, reachable from the menu without opening Details.
    private var updateCheckRow: some View {
        HStack(spacing: 8) {
            Button(model.isCheckingForUpdate ? "Checking…" : "Check for Updates") {
                model.checkForUpdates()
            }
            .accessibilityLabel(model.isCheckingForUpdate ? "Checking for updates" : "Check for Updates")
            .buttonStyle(.link)
            .font(.caption)
            .disabled(model.isCheckingForUpdate || model.isInstallingUpdate || model.isDemo || isSnapshot)
            if let message = model.updateMessage, !model.isInstallingUpdate {
                Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
        }
    }

    private func showDetails(_ tab: AppModel.DetailTab) {
        guard !isSnapshot else { return }
        onOpenDetails(tab)
    }
}
