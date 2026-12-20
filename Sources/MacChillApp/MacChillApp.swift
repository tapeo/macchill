import AppKit
import MacChillMonitorCore
import SwiftUI

@main
struct MacChillApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var state = AppState()
    private let monitor = Monitor.shared

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(state: state)
                .environment(monitor)
                .environment(monitor.settings)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: menuBarSymbol)
                if let label = menuBarText {
                    Text(label)
                        .font(.caption2.monospacedDigit())
                }
            }
        }
        .menuBarExtraStyle(.window)

        Window("Cleanup", id: "cleanup") {
            CleanupView()
                .environment(monitor)
                .environment(monitor.settings)
        }
        .defaultSize(width: 620, height: 480)

        Window("History", id: "history") {
            HistoryView()
                .environment(monitor)
                .environment(monitor.settings)
        }
        .defaultSize(width: 760, height: 680)

        Window("Setup", id: "setup") {
            SetupView()
                .environment(monitor)
                .environment(monitor.settings)
        }
        .defaultSize(width: 520, height: 420)

        Window("Thermal protection", id: "protection-info") {
            ProtectionInfoView()
                .environment(monitor)
                .environment(monitor.settings)
        }
        .defaultSize(width: 480, height: 560)
    }

    private var menuBarSymbol: String {
        switch state.badgeState {
        case .daemonDown, .thermalGuard, .batteryGuard, .offline, .paused, .shadow:
            return state.badgeState.symbolName
        case .active:
            switch monitor.overall {
            case .normal:
                return "bolt.shield.fill"
            case .elevated:
                return "thermometer.medium"
            case .critical:
                return "thermometer.high"
            }
        }
    }

    private var menuBarText: String? {
        if let alertLabel = state.badgeState.shortLabel {
            return alertLabel
        }
        if monitor.overall != .normal, let temp = monitor.latest?.temperatureCelsius {
            return String(format: "%.0f°", temp)
        }
        return nil
    }
}
