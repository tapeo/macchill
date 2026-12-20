import MacChillCore
import SwiftUI

/// Features that lower the load: idle app cleaner and thermal protection.
struct SavingsSection: View {
    let state: AppState
    /// nil when the daemon is unreachable: only the app-side protection is shown.
    let status: DaemonStatus?
    let showProtectionInfo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            MenuSectionHeader(title: "Risparmio")
            if let status {
                IdleCleanerRow(state: state, status: status)
            }
            ProtectionRowView(showInfo: showProtectionInfo)
        }
    }
}

private struct IdleCleanerRow: View {
    let state: AppState
    let status: DaemonStatus

    private let maxChips = 2

    var body: some View {
        FeatureRow(
            icon: "leaf",
            title: "Chiudi app inattive",
            status: statusLine.text,
            statusTint: statusLine.tint,
            isOn: Binding(
                get: { status.idleCleanerEnabled },
                set: { on in state.runCommand("idle", args: [on ? "on" : "off"]) }
            )
        ) {
            PauseMenu(
                pausedUntil: status.idlePausedUntil,
                isEnabled: status.idleCleanerEnabled,
                onPause: { date in state.runCommand("idle", args: ["pause", MenuFormat.durationArg(until: date)]) },
                onResume: { state.runCommand("idle", args: ["resume"]) }
            )
        } detail: {
            detailRow
        }
    }

    private var statusLine: (text: String, tint: Color?) {
        if !status.idleCleanerEnabled {
            return ("Spento", nil)
        }
        if let until = status.idlePausedUntil {
            return (MenuFormat.pausedUntil(until), .orange)
        }
        var text = "Inattivo da \(AppState.formatDuration(status.hidIdleSeconds)) su \(status.idleThresholdMinutes) min"
        if status.idleDryRun {
            text += " · simulazione"
        }
        return (text, nil)
    }

    private var detailRow: some View {
        HStack(spacing: 5) {
            let apps = status.runningTargetApps
            if apps.isEmpty {
                Text("Nessuna app da chiudere aperta")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                ForEach(apps.prefix(maxChips), id: \.bundleId) { app in
                    appChip(app)
                }
                if apps.count > maxChips {
                    Text("+\(apps.count - maxChips)")
                        .font(.caption2.monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.quaternary.opacity(0.6), in: Capsule())
                        .help(apps.dropFirst(maxChips).map(\.name).joined(separator: "\n"))
                }
            }

            Spacer(minLength: 6)

            if let last = status.lastClosed, !last.apps.isEmpty {
                InlineActionButton(title: "Riapri \(last.apps.count)") {
                    state.reopenClosedLocally(last.apps)
                }
                .help(last.apps.map(\.name).joined(separator: "\n"))
            }
            InlineActionButton(title: "Chiudi ora") {
                state.runCommand("idle", args: ["now"])
            }
            .disabled(apps.isEmpty)
            .help("Chiude subito le app aperte nella lista")
        }
    }

    private func appChip(_ app: ClosedAppRecord) -> some View {
        HStack(spacing: 4) {
            if let icon = state.appIcon(for: app.bundleId) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 13, height: 13)
            }
            Text(app.name)
                .font(.caption2)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(.quaternary.opacity(0.6), in: Capsule())
    }
}
