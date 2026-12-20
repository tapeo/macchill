import Foundation
import SwiftUI

import MacChillMonitorCore

struct ProtectionRowView: View {
    @Environment(Monitor.self) private var monitor

    let showInfo: () -> Void

    var body: some View {
        FeatureRow(
            icon: "thermometer.medium",
            title: "Protezione termica",
            status: protectionStatus.text,
            statusTint: protectionStatus.tint,
            isOn: binding
        ) {
            Button {
                showInfo()
            } label: {
                Image(systemName: "info.circle")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Come funziona la protezione termica")
            .accessibilityLabel("Come funziona la protezione termica")

            PauseMenu(
                pausedUntil: activePause,
                isEnabled: monitor.settings.protection.isEnabled,
                onPause: { date in monitor.pauseProtection(until: date) },
                onResume: { monitor.resumeProtectionNow() }
            )
        }
    }

    private var activePause: Date? {
        guard let until = monitor.settings.protection.pausedUntil, until > Date() else {
            return nil
        }
        return until
    }

    private var binding: Binding<Bool> {
        Binding(
            get: { monitor.settings.protection.isEnabled },
            set: { _ in monitor.toggleProtection() }
        )
    }

    private var protectionStatus: (text: String, tint: Color?) {
        if !monitor.settings.protection.isEnabled {
            return ("Spenta", nil)
        }
        if let until = activePause {
            return (MenuFormat.pausedUntil(until), .orange)
        }
        switch monitor.presence {
        case .present:
            return ("In attesa, sei al Mac", nil)
        case .passive:
            return ("In attesa, sei al Mac (video o chiamata)", nil)
        case .absent:
            return ("Armata, sei lontano", nil)
        }
    }
}
