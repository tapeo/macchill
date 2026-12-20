import AppKit
import SwiftUI

import MacChillMonitorCore
import MacChillMonitorSystem

struct ProtectionSettingsView: View {
    @Environment(AppSettingsStore.self) private var settings
    @Environment(Monitor.self) private var monitor
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Thermal protection") {
                Toggle("Pause apps that heat the Mac while I am away", isOn: $settings.protection.isEnabled)
                Picker("Trigger at", selection: $settings.protection.triggerLevel) {
                    Text("Serious").tag(ThermalLevel.serious)
                    Text("Critical").tag(ThermalLevel.critical)
                }
                Toggle("Pause all open apps above a temperature", isOn: temperatureTriggerEnabled)
                if settings.protection.triggerTemperatureCelsius != nil {
                    Slider(value: temperatureThreshold, in: 70...110, step: 1) {
                        Text("Pause all apps at \(Int(configuredTemperature)) °C")
                    }
                    if let temperature = monitor.latest?.temperatureCelsius {
                        Text(String(format: "Now %.0f °C.", temperature))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("This Mac does not report a die temperature, so only the level above applies.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text("Only while you are away. MacChill, macOS apps and apps in Never pause are left running. Apps resume once the temperature is \(Int(ProtectionSettings.temperatureHysteresisCelsius)) °C below the threshold.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("Heat must last for \(Int(settings.protection.sustainSeconds)) seconds before MacChill acts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Slider(
                    value: $settings.protection.sustainSeconds,
                    in: 15...300,
                    step: 5
                ) {
                    Text("Sustain")
                }
                Button("How thermal protection works") {
                    NSApplication.shared.activate()
                    openWindow(id: "protection-info")
                }
            }
            Section("Presence") {
                Text("Idle before away: \(Int(settings.presence.idleThresholdSeconds / 60)) minutes")
                    .font(.caption)
                Slider(value: $settings.presence.idleThresholdSeconds, in: 60...1800, step: 60) {
                    Text("Idle")
                }
                Toggle("Video or presentation keeps me present", isOn: $settings.presence.useDisplaySleepAssertion)
                Toggle("Microphone keeps me present", isOn: $settings.presence.useMicrophone)
                Toggle("Camera keeps me present", isOn: $settings.presence.useCamera)
            }
            Section("Never pause") {
                Text("Add bundle identifiers, one per line. Apps listed here are never paused by the protection.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: Binding(
                    get: { settings.protection.neverPause.joined(separator: "\n") },
                    set: { settings.protection.neverPause = $0.split(separator: "\n").map(String.init) }
                ))
                .frame(height: 70)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var temperatureTriggerEnabled: Binding<Bool> {
        Binding(
            get: {
                settings.protection.triggerTemperatureCelsius != nil
            },
            set: { isOn in
                if isOn {
                    settings.protection.triggerTemperatureCelsius = ProtectionSettings.defaultTriggerTemperatureCelsius
                } else {
                    settings.protection.triggerTemperatureCelsius = nil
                }
            }
        )
    }

    private var configuredTemperature: Double {
        if let temperature = settings.protection.triggerTemperatureCelsius {
            return temperature
        }
        return ProtectionSettings.defaultTriggerTemperatureCelsius
    }

    private var temperatureThreshold: Binding<Double> {
        Binding(
            get: {
                configuredTemperature
            },
            set: { newValue in
                settings.protection.triggerTemperatureCelsius = newValue
            }
        )
    }
}
