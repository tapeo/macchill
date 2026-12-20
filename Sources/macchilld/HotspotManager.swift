import Foundation
import MacChillCore
import Network

final class HotspotManager: @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "dev.corami.macchill.netmonitor")
    private let lock = NSLock()

    private var pathSatisfied = true
    private var hasWiredInterface = false
    private var hasWifiInterface = true

    private(set) var networkOnline = true
    private(set) var wifiIPv4: String?
    private(set) var offlineSince: Date?
    private(set) var lastAttemptAt: Date?
    private(set) var lastResult: String?
    private var waitingForHotspotReconnect = false

    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.lock.lock()
            self.pathSatisfied = (path.status == .satisfied)
            self.hasWiredInterface = path.usesInterfaceType(.wiredEthernet)
            self.hasWifiInterface = path.usesInterfaceType(.wifi)
            self.lock.unlock()
        }
        monitor.start(queue: monitorQueue)
        Logger.shared.info("Started NWPathMonitor for hotspot fallback")
    }

    func stop() {
        monitor.cancel()
    }

    var offlineSeconds: Int {
        guard let since = offlineSince else { return 0 }
        return max(0, Int(Date().timeIntervalSince(since)))
    }

    func tick(config: HotspotFallbackConfig, battery: BatterySnapshot) {
        let now = Date()
        let ip = SystemProbes.readInterfaceIPv4(config.wifiInterface)
        wifiIPv4 = ip

        lock.lock()
        let satisfied = pathSatisfied
        let wired = hasWiredInterface
        let wifi = hasWifiInterface
        lock.unlock()

        let isOnline = satisfied && (wired || wifi || ip != nil)
        networkOnline = isOnline

        if isOnline {
            if waitingForHotspotReconnect {
                waitingForHotspotReconnect = false
                Logger.shared.info("Network connectivity restored (ip=\(ip ?? "wired"))")
                if config.notifyOnConnect {
                    SystemProbes.sendNotification(
                        title: "MacChill Hotspot",
                        body: "Connessione di rete ripristinata (\(ip ?? "Ethernet"))."
                    )
                }
            }
            offlineSince = nil
            return
        }

        if offlineSince == nil {
            offlineSince = now
            Logger.shared.warn("Network appears offline (pathSatisfied=\(satisfied), \(config.wifiInterface)_ip=\(ip ?? "none"))")
        }

        guard config.enabled else { return }
        guard !config.ssid.isEmpty else { return }

        if battery.onBattery && battery.percent < config.minimumBatteryPercent {
            lastResult = "skipped: battery \(battery.percent)% < \(config.minimumBatteryPercent)%"
            return
        }

        let elapsedOffline = now.timeIntervalSince(offlineSince ?? now)
        guard elapsedOffline >= TimeInterval(config.delaySeconds) else { return }

        if let last = lastAttemptAt, now.timeIntervalSince(last) < TimeInterval(config.retrySeconds) {
            return
        }

        _ = connectNow(config: config, forceDryRun: nil, reason: "offline for \(Int(elapsedOffline))s")
    }

    func connectNow(config: HotspotFallbackConfig, forceDryRun: Bool?, reason: String) -> (Bool, String) {
        let isDryRun = forceDryRun ?? config.dryRun
        lastAttemptAt = Date()

        if isDryRun {
            let msg = "[dry-run] Would connect \(config.wifiInterface) to SSID '\(config.ssid)' (\(reason))"
            lastResult = msg
            Logger.shared.info(msg)
            return (true, msg)
        }

        Logger.shared.info("Attempting hotspot fallback to '\(config.ssid)' on \(config.wifiInterface) (\(reason))")

        // Prefer privileged helper (reads AirPort password cleanly from System.keychain without GUI prompts).
        if SystemProbes.isPrivilegedHelperInstalled() {
            let res = SystemProbes.runCommand(
                "/usr/bin/sudo",
                args: ["-n", MacChillPaths.powerHelperPath, "hotspot-connect", config.wifiInterface, config.ssid],
                timeoutSeconds: 25
            )
            let combined = (res.stdout + " " + res.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            if res.exitCode == 0 {
                waitingForHotspotReconnect = true
                let msg = "Connected to '\(config.ssid)' via macchill-power"
                lastResult = msg
                Logger.shared.info(msg)
                return (true, msg)
            } else {
                let msg = "Hotspot connect failed (exit \(res.exitCode)): \(combined)"
                lastResult = msg
                Logger.shared.warn(msg)
                return (false, msg)
            }
        }

        // Unprivileged fallback: try networksetup without explicit password (works if already open/auto-keychain).
        let res = SystemProbes.runCommand(
            "/usr/sbin/networksetup",
            args: ["-setairportnetwork", config.wifiInterface, config.ssid],
            timeoutSeconds: 20
        )
        let combined = (res.stdout + " " + res.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
        if res.exitCode == 0 && !combined.lowercased().contains("failed") && !combined.lowercased().contains("could not find") {
            waitingForHotspotReconnect = true
            let msg = "Connected to '\(config.ssid)' via networksetup"
            lastResult = msg
            Logger.shared.info(msg)
            return (true, msg)
        }

        let msg = "Hotspot connect failed (helper not installed; exit \(res.exitCode)): \(combined)"
        lastResult = msg
        Logger.shared.warn(msg)
        return (false, msg)
    }
}
