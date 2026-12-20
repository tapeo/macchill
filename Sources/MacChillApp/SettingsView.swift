import AppKit
import MacChillCore
import SwiftUI

struct SettingsView: View {
    @Bindable var state: AppState
    @State private var draft: MacChillConfig = MacChillConfig()
    @State private var selectedTab = 0
    @State private var newTargetBundleId = ""
    @State private var newProtectedBundleId = ""
    @State private var savedBanner = false

    private var isDaemonConfigTab: Bool {
        selectedTab <= 3
    }

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $selectedTab) {
                powerTab
                    .tabItem { Label("Energia", systemImage: "bolt.shield") }
                    .tag(0)

                idleTab
                    .tabItem { Label("Idle", systemImage: "leaf") }
                    .tag(1)

                appsTab
                    .tabItem { Label("App", systemImage: "square.grid.2x2") }
                    .tag(2)

                hotspotTab
                    .tabItem { Label("Hotspot", systemImage: "personalhotspot") }
                    .tag(3)

                GeneralSettingsView()
                    .tabItem { Label("Monitor", systemImage: "gauge.medium") }
                    .tag(4)

                ThresholdsSettingsView()
                    .tabItem { Label("Soglie", systemImage: "slider.horizontal.3") }
                    .tag(5)

                ProtectionSettingsView()
                    .tabItem { Label("Termica", systemImage: "flame") }
                    .tag(6)

                IgnoredItemsView()
                    .tabItem { Label("Ignorati", systemImage: "bell.slash") }
                    .tag(7)
            }
            .padding(12)

            if isDaemonConfigTab {
                Divider()

                HStack {
                    Button("Ricarica da disco") {
                        state.loadLocalConfig()
                        draft = state.config
                    }

                    if savedBanner {
                        Label("Salvato e applicato", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }

                    Spacer()

                    Button("Ripristina default") {
                        draft = MacChillConfig()
                    }

                    Button("Salva e applica") {
                        state.saveAndReloadConfig(draft)
                        savedBanner = true
                        Task {
                            try? await Task.sleep(for: .seconds(2.5))
                            savedBanner = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
        .onAppear {
            state.loadLocalConfig()
            draft = state.config
        }
    }

    // MARK: - Tab 1: Energia & Keep-Awake

    private var powerTab: some View {
        Form {
            Section("Keep-Awake & Disponibilità SSH") {
                Toggle("Gestione energia attiva", isOn: $draft.managePower)
                Toggle("Mantieni il Mac sempre sveglio (Keep-Awake)", isOn: $draft.awake.enabled)
                Toggle("Resta sveglio anche a coperchio chiuso (SleepDisabled)", isOn: $draft.awake.closedLidEnabled)
                Toggle("Attiva Risparmio Energetico (Low Power Mode) a batteria", isOn: $draft.awake.lowPowerModeOnBattery)
            }

            Section("Protezione Batteria") {
                Stepper(
                    "Sospendi Keep-Awake sotto il \(draft.awake.pauseBelowBatteryPercent)%",
                    value: $draft.awake.pauseBelowBatteryPercent,
                    in: 0...80,
                    step: 5
                )
                Stepper(
                    "Riattiva sopra il \(draft.awake.resumeAboveBatteryPercent)%",
                    value: $draft.awake.resumeAboveBatteryPercent,
                    in: max(5, draft.awake.pauseBelowBatteryPercent)...95,
                    step: 5
                )
            }

            Section("Stadio 2 Termico (rilascio SleepDisabled)") {
                Toggle("Stacca Keep-Awake se il surriscaldamento persiste dopo il freeze", isOn: $draft.awake.thermalSafety.enabled)
                Picker("Soglia termica", selection: $draft.awake.thermalSafety.minLevel) {
                    Text("Fair").tag(MacChillCore.ThermalLevel.fair)
                    Text("Serious (consigliato)").tag(MacChillCore.ThermalLevel.serious)
                    Text("Critical").tag(MacChillCore.ThermalLevel.critical)
                }
                .disabled(!draft.awake.thermalSafety.enabled)

                Stepper(
                    "Durata sostenuta: \(draft.awake.thermalSafety.sustainSeconds)s",
                    value: $draft.awake.thermalSafety.sustainSeconds,
                    in: 30...600,
                    step: 30
                )
                .disabled(!draft.awake.thermalSafety.enabled)
            }

            Section("Sistema") {
                Stepper(
                    "Intervallo controllo daemon: \(draft.pollIntervalSeconds)s",
                    value: $draft.pollIntervalSeconds,
                    in: 5...120,
                    step: 5
                )
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Tab 2: Idle Cleaner

    private var idleTab: some View {
        Form {
            Section("Regole di Chiusura Automatica") {
                Toggle("Abilita chiusura app pesanti in idle", isOn: $draft.idleCleaner.enabled)
                Toggle("Solo quando il Mac è a batteria", isOn: $draft.idleCleaner.batteryOnly)
                Toggle("Modalità Dry-Run (simula nei log senza chiudere)", isOn: $draft.idleCleaner.dryRun)
                Toggle("Spegni il display quando scatta l'idle", isOn: $draft.idleCleaner.sleepDisplayOnIdle)
                Toggle("Salta se audio o microfono sono attivi (video/call)", isOn: $draft.idleCleaner.skipIfMediaActive)
            }

            Section("Tempistiche") {
                Stepper(
                    "Chiudi dopo \(draft.idleCleaner.idleMinutes) minuti di inattività",
                    value: $draft.idleCleaner.idleMinutes,
                    in: 5...360,
                    step: 5
                )
                Stepper(
                    "Notifica di preavviso \(draft.idleCleaner.warningMinutesBefore) minuti prima",
                    value: $draft.idleCleaner.warningMinutesBefore,
                    in: 0...30,
                    step: 1
                )
            }

            Section("Comportamento con SSH attivo") {
                Picker("Policy SSH", selection: $draft.idleCleaner.sshPolicy) {
                    Text("Chiudi tutte le app target").tag(SshPolicy.closeAll)
                    Text("Chiudi solo app GUI (mantieni dev/OrbStack)").tag(SshPolicy.guiOnly)
                    Text("Non chiudere nulla se SSH è attivo").tag(SshPolicy.skipAll)
                }
                .pickerStyle(.radioGroup)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Tab 3: App Target & Protette

    private var appsTab: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("App da chiudere (\(draft.idleCleaner.targetApps.count))")
                        .font(.headline)
                    Spacer()
                    Button {
                        if let bid = state.pickApplicationBundleId(),
                           !draft.idleCleaner.targetApps.contains(bid)
                        {
                            draft.idleCleaner.targetApps.append(bid)
                        }
                    } label: {
                        Label("Aggiungi…", systemImage: "plus")
                    }
                    .controlSize(.small)
                }

                List {
                    ForEach(draft.idleCleaner.targetApps, id: \.self) { bid in
                        HStack(spacing: 8) {
                            if let icon = state.appIcon(for: bid) {
                                Image(nsImage: icon)
                                    .resizable()
                                    .frame(width: 18, height: 18)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(state.appDisplayName(for: bid))
                                    .font(.callout)
                                Text(bid)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if draft.idleCleaner.serviceStopHooks[bid] != nil {
                                Text("hook")
                                    .font(.caption2)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(.blue.opacity(0.15), in: Capsule())
                                    .foregroundStyle(.blue)
                            }
                            Button(role: .destructive) {
                                draft.idleCleaner.targetApps.removeAll { $0 == bid }
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.red.opacity(0.8))
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                .listStyle(.bordered)

                HStack(spacing: 6) {
                    TextField("Bundle ID manuale", text: $newTargetBundleId)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    Button("Aggiungi") {
                        let bid = newTargetBundleId.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !bid.isEmpty && !draft.idleCleaner.targetApps.contains(bid) {
                            draft.idleCleaner.targetApps.append(bid)
                            newTargetBundleId = ""
                        }
                    }
                    .controlSize(.small)
                }
            }
            .padding(6)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("App protette (\(draft.idleCleaner.protectedApps.count))")
                        .font(.headline)
                    Spacer()
                    Button {
                        if let bid = state.pickApplicationBundleId(),
                           !draft.idleCleaner.protectedApps.contains(bid)
                        {
                            draft.idleCleaner.protectedApps.append(bid)
                        }
                    } label: {
                        Label("Proteggi…", systemImage: "shield.fill")
                    }
                    .controlSize(.small)
                }

                List {
                    ForEach(draft.idleCleaner.protectedApps, id: \.self) { bid in
                        HStack(spacing: 8) {
                            if let icon = state.appIcon(for: bid) {
                                Image(nsImage: icon)
                                    .resizable()
                                    .frame(width: 18, height: 18)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(state.appDisplayName(for: bid))
                                    .font(.callout)
                                Text(bid)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                draft.idleCleaner.protectedApps.removeAll { $0 == bid }
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                .listStyle(.bordered)

                HStack(spacing: 6) {
                    TextField("Bundle ID protetto", text: $newProtectedBundleId)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    Button("Aggiungi") {
                        let bid = newProtectedBundleId.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !bid.isEmpty && !draft.idleCleaner.protectedApps.contains(bid) {
                            draft.idleCleaner.protectedApps.append(bid)
                            newProtectedBundleId = ""
                        }
                    }
                    .controlSize(.small)
                }
            }
            .padding(6)
        }
    }

    // MARK: - Tab 4: Hotspot Fallback

    private var hotspotTab: some View {
        Form {
            Section("Riconnessione automatica Hotspot") {
                Toggle("Abilita fallback hotspot se manca la rete Wi-Fi", isOn: $draft.hotspotFallback.enabled)
                Toggle("Dry-Run hotspot (solo log, non cambia rete)", isOn: $draft.hotspotFallback.dryRun)
                Toggle("Mostra notifica al ripristino connessione", isOn: $draft.hotspotFallback.notifyOnConnect)
            }

            Section("Rete & Keychain") {
                TextField("SSID Hotspot", text: $draft.hotspotFallback.ssid)
                TextField("Interfaccia Wi-Fi", text: $draft.hotspotFallback.wifiInterface)
                Text("La password viene letta dal Keychain di sistema macOS tramite macchill-power.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Tempistiche & Batteria") {
                Stepper(
                    "Attesa prima del tentativo: \(draft.hotspotFallback.delaySeconds)s",
                    value: $draft.hotspotFallback.delaySeconds,
                    in: 5...120,
                    step: 5
                )
                Stepper(
                    "Intervallo retry: \(draft.hotspotFallback.retrySeconds)s",
                    value: $draft.hotspotFallback.retrySeconds,
                    in: 10...300,
                    step: 10
                )
                Stepper(
                    "Batteria minima: \(draft.hotspotFallback.minimumBatteryPercent)%",
                    value: $draft.hotspotFallback.minimumBatteryPercent,
                    in: 0...80,
                    step: 5
                )
            }

            Section("Test") {
                Button("Connetti ora all'hotspot configurato") {
                    state.saveAndReloadConfig(draft)
                    state.runCommand("hotspot", args: ["connect"])
                }
            }
        }
        .formStyle(.grouped)
    }
}
