import AppKit
import Foundation
import MacChillCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

enum GuardBadgeState {
    case active
    case shadow
    case paused
    case batteryGuard
    case thermalGuard
    case offline
    case daemonDown

    var symbolName: String {
        switch self {
        case .active: return "bolt.shield.fill"
        case .shadow: return "bolt.shield"
        case .paused: return "pause.circle.fill"
        case .batteryGuard: return "battery.25percent"
        case .thermalGuard: return "flame.fill"
        case .offline: return "wifi.exclamationmark"
        case .daemonDown: return "exclamationmark.triangle.fill"
        }
    }

    var shortLabel: String? {
        switch self {
        case .active: return nil
        case .shadow: return "DRY"
        case .paused: return "PAUSA"
        case .batteryGuard: return "BATT"
        case .thermalGuard: return "TEMP"
        case .offline: return "OFFLINE"
        case .daemonDown: return "ERR"
        }
    }

    var title: String {
        switch self {
        case .active: return "Attivo"
        case .shadow: return "Modalità Shadow"
        case .paused: return "In Pausa"
        case .batteryGuard: return "Guardia Batteria"
        case .thermalGuard: return "Guardia Termica"
        case .offline: return "Rete Offline"
        case .daemonDown: return "Daemon non raggiungibile"
        }
    }

    var tintColor: Color {
        switch self {
        case .active: return .green
        case .shadow: return .blue
        case .paused: return .orange
        case .batteryGuard: return .orange
        case .thermalGuard: return .red
        case .offline: return .orange
        case .daemonDown: return .red
        }
    }
}

@MainActor
@Observable
final class AppState {
    var status: DaemonStatus?
    var config: MacChillConfig = MacChillConfig()
    var lastError: String?
    var toastMessage: String?
    var isBusy = false

    private var pollTask: Task<Void, Never>?
    private var settingsWindow: NSWindow?

    init() {
        loadLocalConfig()
        startPolling()
    }

    var badgeState: GuardBadgeState {
        guard let s = status else { return .daemonDown }
        if s.thermalGuardActive { return .thermalGuard }
        if s.awakeBatteryPaused { return .batteryGuard }
        if !s.networkOnline { return .offline }
        if !s.managePower { return .shadow }
        if !s.awakeEnabled || s.awakePausedUntil != nil { return .paused }
        return .active
    }

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                if self?.isBusy != true {
                    await self?.refreshStatus()
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    func loadLocalConfig() {
        do {
            config = try MacChillConfig.loadOrCreate()
        } catch {
            lastError = "Config decode error: \(error.localizedDescription)"
        }
    }

    func refreshStatus() async {
        let result: Result<IPCResponse, Error> = await Task.detached(priority: .utility) {
            Result { try IPCClient.send(IPCRequest(command: "status")) }
        }.value

        switch result {
        case .success(let resp):
            if resp.ok, let s = resp.status {
                self.status = s
                self.lastError = nil
            } else {
                self.lastError = resp.message
            }
        case .failure(let err):
            self.status = nil
            self.lastError = err.localizedDescription
        }
    }

    func runCommand(_ command: String, args: [String] = [], showToast: Bool = true) {
        isBusy = true
        let sub = args.first?.lowercased() ?? ""
        let timeout: TimeInterval = (command == "hotspot" && (sub == "connect" || sub == "dry-run")) ? 35 : 5
        Task { [weak self] in
            let result: Result<IPCResponse, Error> = await Task.detached(priority: .userInitiated) {
                Result { try IPCClient.send(IPCRequest(command: command, args: args), timeoutSeconds: timeout) }
            }.value

            guard let self else { return }
            self.isBusy = false
            switch result {
            case .success(let resp):
                if let s = resp.status {
                    self.status = s
                } else {
                    await self.refreshStatus()
                }
                self.loadLocalConfig()
                if resp.ok {
                    self.lastError = nil
                    if showToast {
                        self.showTemporaryToast(resp.message)
                    }
                } else {
                    self.lastError = resp.message
                    self.showTemporaryToast("Errore: \(resp.message)")
                }
            case .failure(let err):
                self.lastError = err.localizedDescription
                self.showTemporaryToast("Daemon non raggiungibile")
            }
        }
    }

    func saveAndReloadConfig(_ updated: MacChillConfig) {
        do {
            try updated.save()
            self.config = updated
            runCommand("config", args: ["reload"], showToast: true)
        } catch {
            self.lastError = error.localizedDescription
            self.showTemporaryToast("Errore salvataggio: \(error.localizedDescription)")
        }
    }

    /// Save the edited config, wait for the daemon to reload it, then attempt the hotspot
    /// connection. Chaining these steps in one background task prevents the connect from
    /// racing ahead of the reload and using stale SSID/interface settings.
    func saveReloadAndConnectHotspot(_ updated: MacChillConfig) {
        isBusy = true
        Task { [weak self] in
            let result: Result<(IPCResponse, IPCResponse?), Error> = await Task.detached(priority: .userInitiated) {
                Result {
                    try updated.save()
                    let reloadResp = try IPCClient.send(IPCRequest(command: "config", args: ["reload"]), timeoutSeconds: 5)
                    guard reloadResp.ok else { return (reloadResp, nil) }
                    let connectResp = try IPCClient.send(IPCRequest(command: "hotspot", args: ["connect"]), timeoutSeconds: 35)
                    return (reloadResp, connectResp)
                }
            }.value

            guard let self else { return }
            self.isBusy = false
            switch result {
            case .success(let (reloadResp, connectResp)):
                if let s = connectResp?.status ?? reloadResp.status {
                    self.status = s
                } else {
                    await self.refreshStatus()
                }
                self.loadLocalConfig()
                if let connectResp {
                    if connectResp.ok {
                        self.lastError = nil
                        self.showTemporaryToast(connectResp.message)
                    } else {
                        self.lastError = connectResp.message
                        self.showTemporaryToast("Errore hotspot: \(connectResp.message)")
                    }
                } else {
                    self.lastError = reloadResp.message
                    self.showTemporaryToast("Errore ricarica config: \(reloadResp.message)")
                }
            case .failure(let err):
                self.lastError = err.localizedDescription
                self.showTemporaryToast("Errore salvataggio: \(err.localizedDescription)")
                await self.refreshStatus()
            }
        }
    }

    func showTemporaryToast(_ text: String) {
        toastMessage = text
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            if self?.toastMessage == text {
                self?.toastMessage = nil
            }
        }
    }

    func openSettingsWindow() {
        loadLocalConfig()
        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let rootView = SettingsView(state: self)
            .environment(Monitor.shared)
            .environment(Monitor.shared.settings)
        let hosting = NSHostingController(rootView: rootView)
        let win = NSWindow(contentViewController: hosting)
        win.title = "Impostazioni MacChill"
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        win.setContentSize(NSSize(width: 680, height: 540))
        win.minSize = NSSize(width: 620, height: 480)
        win.center()
        win.isReleasedWhenClosed = false
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.settingsWindow = win
    }

    func openLogFile() {
        let url = MacChillPaths.logFile
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.open(url)
        } else {
            showTemporaryToast("Nessun file di log trovato")
        }
    }

    func reopenClosedLocally(_ apps: [ClosedAppRecord]) {
        var opened = 0
        for rec in apps {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: rec.bundleId) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                opened += 1
            }
        }
        showTemporaryToast("Riaperte \(opened) app")
    }

    func appDisplayName(for bundleId: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId),
           let bundle = Bundle(url: url),
           let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
        {
            return name
        }
        return bundleId
    }

    func appIcon(for bundleId: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else {
            return nil
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    func pickApplicationBundleId() -> String? {
        let panel = NSOpenPanel()
        panel.title = "Seleziona un'applicazione"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return Bundle(url: url)?.bundleIdentifier
    }

    static func formatDuration(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds)s" }
        let mins = seconds / 60
        let secs = seconds % 60
        if mins < 60 { return "\(mins)m \(secs)s" }
        return "\(mins / 60)h \(mins % 60)m"
    }
}
