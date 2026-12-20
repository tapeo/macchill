import MacChillCore
import MacChillMonitorCore
import SwiftUI

/// Panel header: what MacChill is doing (badge) and one readable line about the Mac.
struct MenuHeaderView: View {
    let state: AppState
    @Environment(Monitor.self) private var monitor

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: state.badgeState.symbolName)
                .font(.title2)
                .foregroundStyle(state.badgeState.tintColor)
                .frame(width: 28)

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
                }
                subtitle
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .help(daemonInfo)
    }

    private var subtitle: Text {
        var parts: [Text] = []
        if let s = state.status {
            parts.append(Text(powerText(s)).foregroundStyle(s.onBattery && s.batteryPercent < 25 ? Color.orange : Color.secondary))
        }
        if let temperature = monitor.latest?.temperatureCelsius ?? state.status?.dieTempCelsius {
            let level = monitor.latest?.thermal.healthLevel ?? .normal
            parts.append(Text(MenuFormat.celsius(temperature)).foregroundStyle(level == .normal ? Color.secondary : level.color))
        }
        parts.append(healthText)

        guard var result = parts.first else { return Text("") }
        for part in parts.dropFirst() {
            result = Text("\(result) · \(part)")
        }
        return result
    }

    private var healthText: Text {
        guard monitor.latest != nil else {
            return Text("Avvio monitoraggio…")
        }
        switch monitor.overall {
        case .normal:
            return Text("Tutto regolare")
        case .elevated:
            return Text("Da controllare").foregroundStyle(monitor.overall.color)
        case .critical:
            return Text("Sotto pressione").foregroundStyle(monitor.overall.color)
        }
    }

    private func powerText(_ s: DaemonStatus) -> String {
        if !s.onBattery {
            return s.charging ? "In carica \(s.batteryPercent)%" : "Alimentatore \(s.batteryPercent)%"
        }
        return "Batteria \(s.batteryPercent)%"
    }

    private var daemonInfo: String {
        guard let s = state.status else {
            return "macchilld non connesso"
        }
        return "macchilld v\(s.daemonVersion) · pid \(s.pid) · attivo da \(AppState.formatDuration(s.uptimeSeconds))"
    }
}
