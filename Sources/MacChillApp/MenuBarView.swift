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
            VStack(alignment: .leading, spacing: 10) {
                MenuHeaderView(state: state)

                if let toast = state.toastMessage {
                    toastView(toast)
                }

                actionCards

                if let s = state.status {
                    Divider()
                    AvailabilitySection(state: state, status: s)
                } else {
                    daemonOfflineCard
                }

                Divider()
                SavingsSection(
                    state: state,
                    status: state.status,
                    showProtectionInfo: { showWindow(id: "protection-info") }
                )

                if let sample = monitor.latest {
                    Divider()
                    SystemHealthStrip(sample: sample)
                    ProcessSectionView(sample: sample)
                        .padding(.top, 2)
                }

                Divider()
                MenuFooterView(
                    sleepDisplay: { monitor.sleepDisplay() },
                    openCleanup: { showWindow(id: "cleanup") },
                    openHistory: { showWindow(id: "history") },
                    openLog: { state.openLogFile() },
                    openSettings: {
                        dismiss()
                        state.openSettingsWindow()
                    }
                )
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

    // MARK: - Things that need an action

    /// Active warnings, apps frozen by protection and leftover helpers come first:
    /// they are the only parts of the panel that ask the user to do something.
    @ViewBuilder
    private var actionCards: some View {
        if !monitor.activeRules.isEmpty {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: monitor.overall == .critical ? "exclamationmark.triangle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(monitor.overall.color)
                    .frame(width: FeatureRowMetrics.iconWidth)
                AttentionView(rules: monitor.activeRules, sample: monitor.latest, perform: performRuleAction)
            }
            .actionCard(tint: monitor.overall.color)
        }
        if !monitor.suspendedGroups.isEmpty {
            SuspendedSectionView()
                .actionCard(tint: .orange)
        }
        if !monitor.leftovers.isEmpty {
            LeftoverSectionView()
                .actionCard(tint: .secondary)
        }
    }

    private func toastView(_ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(.secondary)
            Text(text)
                .font(.caption)
                .lineLimit(2)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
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

    // MARK: - Navigation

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
