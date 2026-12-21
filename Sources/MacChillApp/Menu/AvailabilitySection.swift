import MacChillCore
import SwiftUI

/// Features that keep the Mac reachable: keep-awake, closed lid, hotspot fallback.
struct AvailabilitySection: View {
    let state: AppState
    let status: DaemonStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            MenuSectionHeader(title: "Disponibilità")
            keepAwakeRow
            closedLidRow
            hotspotRow
        }
    }

    // MARK: Keep-awake

    private var keepAwakeRow: some View {
        FeatureRow(
            icon: "bolt.shield",
            title: "Resta sveglio",
            status: keepAwakeStatus.text,
            statusTint: keepAwakeStatus.tint,
            isOn: Binding(
                get: { status.awakeEnabled },
                set: { on in state.runCommand("awake", args: [on ? "on" : "off"]) }
            )
        ) {
            PauseMenu(
                pausedUntil: status.awakePausedUntil,
                isEnabled: status.awakeEnabled,
                onPause: { date in state.runCommand("awake", args: ["pause", MenuFormat.durationArg(until: date)]) },
                onResume: { state.runCommand("awake", args: ["on"]) }
            )
        }
    }

    private var keepAwakeStatus: (text: String, tint: Color?) {
        if !status.awakeEnabled {
            return ("Spento", nil)
        }
        if let until = status.awakePausedUntil {
            return (MenuFormat.pausedUntil(until), .orange)
        }
        if status.awakeBatteryPaused {
            return ("Sospeso: batteria bassa", .orange)
        }
        if status.thermalGuardActive {
            return ("Sospeso: temperatura alta", .red)
        }
        if !status.managePower {
            return ("Modalità shadow, non agisce", nil)
        }
        let ssh: String
        switch status.sshSessionCount {
        case 0: ssh = "nessuna sessione SSH"
        case 1: ssh = "1 sessione SSH"
        default: ssh = "\(status.sshSessionCount) sessioni SSH"
        }
        let prefix = status.awakeHoldingAssertion ? "Stop bloccato" : "Attivo"
        return ("\(prefix) · \(ssh)", nil)
    }

    // MARK: Closed lid

    private var closedLidRow: some View {
        FeatureRow(
            icon: "laptopcomputer",
            title: "Coperchio chiuso",
            status: closedLidStatus.text,
            statusTint: closedLidStatus.tint,
            isOn: Binding(
                get: { status.closedLidConfigured },
                set: { on in state.runCommand("lid", args: [on ? "on" : "off"]) }
            ),
            isDisabled: !status.privilegedHelperInstalled
        )
    }

    private var closedLidStatus: (text: String, tint: Color?) {
        if !status.privilegedHelperInstalled {
            return ("Richiede l'helper privilegiato", .orange)
        }
        return status.closedLidConfigured
            ? ("Resta acceso con il coperchio chiuso", nil)
            : ("Spento", nil)
    }

    // MARK: Hotspot

    private var hotspotRow: some View {
        FeatureRow(
            icon: "personalhotspot",
            title: "Hotspot di riserva",
            status: hotspotStatus.text,
            statusTint: hotspotStatus.tint,
            isOn: Binding(
                get: { status.hotspotEnabled },
                set: { on in state.runCommand("hotspot", args: [on ? "on" : "off"]) }
            ),
            accessory: {
                InlineActionButton(title: "Connetti") {
                    state.runCommand("hotspot", args: ["connect"])
                }
                .help("Connetti ora a \(status.hotspotSsid) su \(status.hotspotInterface ?? "interfaccia configurata")")
            },
            detail: { hotspotDetail }
        )
    }

    @ViewBuilder
    private var hotspotDetail: some View {
        if !status.privilegedHelperInstalled || status.hotspotLastResult != nil {
            VStack(alignment: .leading, spacing: 2) {
                if !status.privilegedHelperInstalled {
                    Text("Helper macchill-power mancante: la connessione può fallire")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let result = status.hotspotLastResult {
                    Text(hotspotAttemptLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(result)
                        .font(.caption2)
                        .foregroundStyle(hotspotResultTint)
                        .lineLimit(2)
                        .truncationMode(.tail)
                        .help(result)
                }
            }
        }
    }

    private var hotspotAttemptLabel: String {
        guard let date = status.hotspotLastEventAt ?? status.hotspotLastAttemptAt else {
            return "Ultimo evento"
        }
        return "Ultimo evento: \(date.formatted(date: .abbreviated, time: .standard))"
    }

    private var hotspotResultTint: Color {
        guard let ok = status.hotspotLastOK else { return .gray }
        if ok { return .green }
        if (status.hotspotLastResult ?? "").lowercased().contains("skipped") { return .orange }
        return .red
    }

    private var hotspotStatus: (text: String, tint: Color?) {
        var parts: [String] = []
        if status.networkOnline {
            parts.append("Online \(status.wifiIPv4 ?? "")")
        } else {
            parts.append("Offline da \(AppState.formatDuration(status.offlineSeconds))")
        }
        if !status.hotspotSsid.isEmpty {
            parts.append("target: \(status.hotspotSsid)")
        }
        if status.hotspotDryRun {
            parts.append("simulazione")
        }
        let tint: Color? = status.networkOnline ? nil : .orange
        return (parts.joined(separator: " · "), tint)
    }
}
