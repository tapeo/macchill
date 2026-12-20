import AppKit
import MacChillMonitorCore
import MacChillCore
import SwiftUI

private struct PanelContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct MenuBarView: View {
    @Bindable var state: AppState
    @Environment(Monitor.self) private var monitor
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @State private var contentHeight: CGFloat = MenuBarView.storedPanelHeight()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                headerSection

                if let toast = state.toastMessage {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(.secondary)
                        Text(toast)
                            .font(.caption)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                }

                // MacChill active warnings (only shown when attention/pressure is active)
                if !monitor.activeRules.isEmpty {
                    MenuStatusHeaderView(perform: performRuleAction)
                }

                // MacChill quick status strip + controls
                if let s = state.status {
                    macChillSummaryStrip(s)
                    macChillControls(s)
                } else {
                    daemonOfflineCard
                }

                Divider()

                // MacChill Thermal Protection row (SIGSTOP freeze guard)
                ProtectionRowView(showInfo: { showWindow(id: "protection-info") })

                // MacChill full System Metrics Grid (Thermal °C, CPU, Memory, Swap, Disk free)
                if let sample = monitor.latest {
                    Divider()
                    MetricGridView(sample: sample)
                }

                // Suspended apps (MacChill thermal freeze)
                if !monitor.suspendedGroups.isEmpty {
                    Divider()
                    SuspendedSectionView()
                }

                // Leftover / orphan helpers
                if !monitor.leftovers.isEmpty {
                    Divider()
                    LeftoverSectionView()
                }

                // Top CPU processes (with Suspend / Quit / Ignore + Known-items info)
                if let sample = monitor.latest {
                    Divider()
                    ProcessSectionView(sample: sample)
                }

                // MacChill idle target apps currently open
                if let s = state.status {
                    Divider()
                    runningTargetsStrip(s)
                }

                Divider()
                footerBar
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: PanelContentHeightKey.self, value: proxy.size.height)
                }
            )
        }
        .frame(width: 372)
        .frame(height: popoverHeight)
        .onPreferenceChange(PanelContentHeightKey.self) { height in
            if abs(height - contentHeight) > 0.5 {
                contentHeight = height
                UserDefaults.standard.set(Double(height), forKey: "macchill.panelHeight")
            }
        }
        .onAppear {
            Task { await state.refreshStatus() }
        }
    }

    static func storedPanelHeight() -> CGFloat {
        let saved = UserDefaults.standard.double(forKey: "macchill.panelHeight")
        return saved > 100 ? CGFloat(saved) : 600
    }

    /// MenuBarExtra's `.window` style sizes itself from the content's ideal height.
    /// A bare ScrollView reports a tiny ideal height (collapsing the panel), so measure
    /// the real content height and use it, capped to what fits on screen (then it scrolls).
    private var popoverHeight: CGFloat {
        let screenHeight = NSScreen.main?.visibleFrame.height ?? 900
        let maxHeight = min(680, max(420, screenHeight * 0.80))
        guard contentHeight > 0 else { return 240 }
        return min(maxHeight, max(160, contentHeight))
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 10) {
            Image(systemName: state.badgeState.symbolName)
                .font(.title2)
                .foregroundStyle(state.badgeState.tintColor)
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("MacChill")
                        .font(.headline)
                    Text(state.badgeState.title)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(state.badgeState.tintColor.opacity(0.16), in: Capsule())
                        .foregroundStyle(state.badgeState.tintColor)
                    if monitor.overall != .normal {
                        Text(monitor.overall == .critical ? "CRITICO" : "ATTENZIONE")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(monitor.overall.color.opacity(0.18), in: Capsule())
                            .foregroundStyle(monitor.overall.color)
                    }
                }
                if let s = state.status {
                    let tempText = monitor.latest?.temperatureCelsius.map { String(format: "%.0f °C · ", $0) } ?? ""
                    Text("\(tempText)v\(s.daemonVersion) · up \(AppState.formatDuration(s.uptimeSeconds))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("macchilld non connesso")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button {
                Task { await state.refreshStatus() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .help("Aggiorna stato")
        }
    }

    // MARK: - MacChill Strip & Controls

    private func macChillSummaryStrip(_ s: DaemonStatus) -> some View {
        HStack(spacing: 6) {
            miniPill(
                icon: s.onBattery ? "battery.75percent" : "bolt.fill",
                color: s.batteryPercent < 25 ? .orange : .green,
                text: "\(s.batteryPercent)% \(s.onBattery ? "Batt" : "AC")"
            )
            miniPill(
                icon: "clock",
                color: .blue,
                text: "\(AppState.formatDuration(s.hidIdleSeconds))/\(s.idleThresholdMinutes)m"
            )
            miniPill(
                icon: s.networkOnline ? "wifi" : "wifi.slash",
                color: s.networkOnline ? .green : .orange,
                text: s.networkOnline ? (s.wifiIPv4 ?? "Online") : "Offline"
            )
            miniPill(
                icon: "terminal",
                color: s.sshActive ? .purple : .secondary,
                text: "SSH \(s.sshSessionCount)"
            )
        }
    }

    private func miniPill(icon: String, color: Color, text: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.caption2)
                .foregroundStyle(color)
            Text(text)
                .font(.caption2.monospacedDigit())
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
    }

    private func macChillControls(_ s: DaemonStatus) -> some View {
        VStack(spacing: 8) {
            // 1. Keep-Awake
            HStack {
                Toggle(isOn: Binding(
                    get: { s.awakeEnabled && s.awakePausedUntil == nil },
                    set: { on in state.runCommand("awake", args: [on ? "on" : "off"]) }
                )) {
                    Label("Keep-Awake (SSH)", systemImage: "bolt.shield")
                        .font(.callout)
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                Menu {
                    Button("Pausa 30 minuti") { state.runCommand("awake", args: ["pause", "30m"]) }
                    Button("Pausa 1 ora") { state.runCommand("awake", args: ["pause", "1h"]) }
                    Button("Pausa 2 ore") { state.runCommand("awake", args: ["pause", "2h"]) }
                    Divider()
                    Button("Riattiva subito") { state.runCommand("awake", args: ["on"]) }
                } label: {
                    Image(systemName: "timer")
                        .font(.caption)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Metti in pausa temporanea")
            }

            // 2. Closed-Lid
            Toggle(isOn: Binding(
                get: { s.closedLidConfigured },
                set: { on in state.runCommand("lid", args: [on ? "on" : "off"]) }
            )) {
                Label("Coperchio chiuso attivo", systemImage: "laptopcomputer.slash")
                    .font(.callout)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(!s.privilegedHelperInstalled)

            // 3. Idle Cleaner
            VStack(spacing: 5) {
                Toggle(isOn: Binding(
                    get: { s.idleCleanerEnabled },
                    set: { on in state.runCommand("idle", args: [on ? "on" : "off"]) }
                )) {
                    Label("Chiudi app in idle (\(s.idleThresholdMinutes)m)", systemImage: "leaf")
                        .font(.callout)
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                HStack(spacing: 6) {
                    Button {
                        state.runCommand("idle", args: ["now"])
                    } label: {
                        Label("Chiudi ora", systemImage: "xmark.app")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)

                    if let last = s.lastClosed, !last.apps.isEmpty {
                        Button {
                            state.reopenClosedLocally(last.apps)
                        } label: {
                            Label("Riapri (\(last.apps.count))", systemImage: "arrow.uturn.backward")
                                .frame(maxWidth: .infinity)
                        }
                        .controlSize(.small)
                    } else {
                        Button {
                            if s.idlePausedUntil != nil {
                                state.runCommand("idle", args: ["resume"])
                            } else {
                                state.runCommand("idle", args: ["pause", "1h"])
                            }
                        } label: {
                            Label(
                                s.idlePausedUntil != nil ? "Riprendi" : "Pausa 1h",
                                systemImage: s.idlePausedUntil != nil ? "play" : "pause"
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .controlSize(.small)
                    }
                }
            }

            // 4. Hotspot Fallback
            HStack {
                Toggle(isOn: Binding(
                    get: { s.hotspotEnabled },
                    set: { on in state.runCommand("hotspot", args: [on ? "on" : "off"]) }
                )) {
                    Label("Hotspot (\(s.hotspotSsid))", systemImage: "personalhotspot")
                        .font(.callout)
                        .lineLimit(1)
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                Button("Connetti") {
                    state.runCommand("hotspot", args: ["connect"])
                }
                .controlSize(.small)
            }
        }
    }

    private func runningTargetsStrip(_ s: DaemonStatus) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Target idle aperti (\(s.runningTargetApps.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if s.idleDryRun {
                    Text("DRY-RUN")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.orange)
                }
            }

            if s.runningTargetApps.isEmpty {
                Text("Nessuna app target aperta.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(s.runningTargetApps, id: \.bundleId) { app in
                            HStack(spacing: 4) {
                                if let icon = state.appIcon(for: app.bundleId) {
                                    Image(nsImage: icon)
                                        .resizable()
                                        .frame(width: 13, height: 13)
                                }
                                Text(app.name)
                                    .font(.caption2)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.quaternary.opacity(0.6), in: Capsule())
                        }
                    }
                }
            }
        }
    }

    private var daemonOfflineCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Impossibile contattare `macchilld`")
                .font(.callout.weight(.semibold))
            if let err = state.lastError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 6) {
            Button {
                monitor.sleepDisplay()
            } label: {
                Label("Display", systemImage: "moon.zzz")
            }
            .controlSize(.small)
            .help("Spegni subito il display")

            Spacer()

            iconButton("Cleanup cache", systemImage: "internaldrive") {
                showWindow(id: "cleanup")
            }
            iconButton("History & Report", systemImage: "clock.arrow.circlepath") {
                showWindow(id: "history")
            }
            iconButton("Log", systemImage: "doc.text") {
                state.openLogFile()
            }
            iconButton("Impostazioni", systemImage: "gearshape") {
                dismiss()
                state.openSettingsWindow()
            }
            iconButton("Esci UI", systemImage: "power") {
                NSApplication.shared.terminate(nil)
            }
            .padding(.leading, 4)
        }
    }

    private func iconButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .help(title)
    }

    private func showWindow(id: String) {
        dismiss()
        NSApplication.shared.activate(ignoringOtherApps: true)
        openWindow(id: id)
    }

    private func performRuleAction(_ action: RuleAction) {
        switch action {
        case .cleanup:
            showWindow(id: "cleanup")
        case let .quit(group):
            monitor.action(.quit, on: group)
        }
    }
}
