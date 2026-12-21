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

    private var hotspotMaxAttemptsLabel: String {
        let n = draft.hotspotFallback.maxAttempts
        return n == 0 ? "Tentativi massimi: illimitati" : "Tentativi massimi: \(n)"
    }

    private var hotspotMaxDurationLabel: String {
        let secs = draft.hotspotFallback.maxDurationSeconds
        if secs == 0 { return "Durata massima retry: illimitata" }
        if secs % 60 == 0 { return "Durata massima retry: \(secs / 60)m" }
        return "Durata massima retry: \(secs)s"
    }

    private func hotspotNetworkText(_ status: DaemonStatus) -> String {
        if status.networkOnline {
            if let ip = status.wifiIPv4 {
                return "Online · \(ip)"
            }
            return "Online (Ethernet o altro)"
        }
        return "Offline da \(AppState.formatDuration(status.offlineSeconds))"
    }

    private func hotspotAttemptText(_ date: Date?) -> String {
        guard let date else { return "Nessun tentativo" }
        return date.formatted(date: .abbreviated, time: .standard)
    }

    private func hotspotResultTint(_ status: DaemonStatus) -> Color {
        guard let ok = status.hotspotLastOK else { return .gray }
        if ok { return .green }
        if (status.hotspotLastResult ?? "").lowercased().contains("skipped") { return .orange }
        return .red
    }

    @ViewBuilder
    private func hotspotDiagnosticRow(_ label: String, value: String, tint: Color? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            if let tint {
                Text(value)
                    .foregroundStyle(tint)
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
            } else {
                Text(value)
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
            }
        }
    }

    private var hotspotDiagnosticsSection: some View {
        Section("Stato & Diagnostica") {
            if let s = state.status {
                hotspotDiagnosticRow("Rete", value: hotspotNetworkText(s))
                hotspotDiagnosticRow(
                    "Helper privilegiato",
                    value: s.privilegedHelperInstalled
                        ? "Installato"
                        : "Mancante — esegui sudo ./scripts/install-privileged.sh",
                    tint: s.privilegedHelperInstalled ? .green : .orange
                )
                hotspotDiagnosticRow(
                    "Daemon",
                    value: s.hotspotEnabled ? "Fallback attivo" : "Fallback disattivato"
                )
                hotspotDiagnosticRow(
                    "Fallback automatico",
                    value: s.hotspotDryRun ? "Dry-run (solo simulazione)" : "Reale"
                )
                hotspotDiagnosticRow(
                    "Configurazione daemon",
                    value: "target \(s.hotspotSsid.isEmpty ? "(vuoto)" : "\"\(s.hotspotSsid)\"") · \(s.hotspotInterface ?? "interfaccia sconosciuta")"
                )
                hotspotDiagnosticRow(
                    "Password",
                    value: s.hotspotHasLocalPassword == true ? "Salvata in locale" : "Nessuna password locale (usa Keychain)"
                )
                hotspotDiagnosticRow(
                    "Ultimo evento hotspot",
                    value: hotspotAttemptText(s.hotspotLastEventAt ?? s.hotspotLastAttemptAt)
                )
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ultimo esito hotspot (non è lo stato della rete attuale)")
                        .foregroundStyle(.secondary)
                    if let result = s.hotspotLastResult {
                        Text(result)
                            .font(.caption.monospaced())
                            .foregroundStyle(hotspotResultTint(s))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("Nessun tentativo registrato")
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Label("Daemon non raggiungibile: stato hotspot non disponibile", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }

            if let err = state.lastError {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ultimo errore")
                        .foregroundStyle(.secondary)
                    Text(err)
                        .font(.caption.monospaced())
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack {
                Button("Aggiorna stato") {
                    Task { await state.refreshStatus() }
                }
                .controlSize(.small)
                Button("Apri log") {
                    state.openLogFile()
                }
                .controlSize(.small)
                Spacer()
            }
        }
    }

    private var hotspotTab: some View {
        Form {
            Section("Rete & Password") {
                TextField("SSID Hotspot", text: $draft.hotspotFallback.ssid)
                TextField("Interfaccia Wi-Fi", text: $draft.hotspotFallback.wifiInterface)
                SecureField("Password hotspot (salvata in locale)", text: $draft.hotspotFallback.password)
                Text("Scrivi qui la password dell'hotspot e premi «Salva e applica». Viene salvata in locale nella config MacChill (permessi 0600) e usata al posto del Keychain di sistema. Lascia vuota per usare il Keychain tramite macchill-power.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Riconnessione automatica Hotspot") {
                Toggle("Abilita fallback hotspot se manca la rete Wi-Fi", isOn: $draft.hotspotFallback.enabled)
                Toggle("Dry-Run hotspot (solo log, non cambia rete)", isOn: $draft.hotspotFallback.dryRun)
                Toggle("Mostra notifica al ripristino connessione", isOn: $draft.hotspotFallback.notifyOnConnect)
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
                Stepper(
                    hotspotMaxAttemptsLabel,
                    value: $draft.hotspotFallback.maxAttempts,
                    in: 0...100,
                    step: 1
                )
                Stepper(
                    hotspotMaxDurationLabel,
                    value: $draft.hotspotFallback.maxDurationSeconds,
                    in: 0...7200,
                    step: 60
                )
            }

            Section("Test") {
                HStack(spacing: 8) {
                    Button("Connetti ora all'hotspot configurato") {
                        state.saveReloadAndConnectHotspot(draft)
                    }
                    .disabled(state.isBusy)
                    if state.isBusy {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                Text("Salva la configurazione, ricarica il daemon e tenta subito una connessione reale al SSID configurato (anche se il fallback automatico è in dry-run). L'esito e il dettaglio dell'errore compaiono in «Stato & Diagnostica» e nel log.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            hotspotDiagnosticsSection
        }
        .formStyle(.grouped)
    }
}
