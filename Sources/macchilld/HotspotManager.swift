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
    private(set) var lastEventAt: Date?
    private(set) var lastResult: String?
    private(set) var lastOK: Bool?
    private var waitingForHotspotReconnect = false
    private var preJoinIP: String?
    private var joinedSubnet: String?
    private var attemptCount = 0
    private var limitWindowStart: Date?
    private var limitReachedNotified = false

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
            let wasOffline = offlineSince != nil
            if waitingForHotspotReconnect {
                waitingForHotspotReconnect = false
                let previousIP = preJoinIP
                preJoinIP = nil
                if previousIP == ip {
                    let msg = "Hotspot join executed for '\(config.ssid)', but the network stayed unchanged (ip=\(ip ?? "none"))"
                    setResult(msg, ok: nil, at: now)
                    Logger.shared.warn(msg)
                } else {
                    if let ip, let prefix = subnetPrefix(ip) {
                        joinedSubnet = prefix
                    } else {
                        joinedSubnet = nil
                    }
                    let msg = "Network online after hotspot join '\(config.ssid)' (ip=\(ip ?? "wired"))"
                    setResult(msg, ok: true, at: now)
                    Logger.shared.info(msg)
                    if config.notifyOnConnect && wasOffline {
                        SystemProbes.sendNotification(
                            title: "MacChill Hotspot",
                            body: "Connessione di rete ripristinata (\(ip ?? "Ethernet"))."
                        )
                    }
                }
            } else if let joinedSubnet, let ip, let prefix = subnetPrefix(ip), prefix != joinedSubnet {
                self.joinedSubnet = nil
                let msg = "Network changed (ip=\(ip)): the Mac is no longer on hotspot network '\(config.ssid)'"
                setResult(msg, ok: nil, at: now)
                Logger.shared.info(msg)
            } else if wasOffline {
                let msg = "Network online (ip=\(ip ?? "wired"))"
                setResult(msg, ok: true, at: now)
                Logger.shared.info(msg)
            }
            offlineSince = nil
            attemptCount = 0
            limitWindowStart = now
            limitReachedNotified = false
            return
        }

        if offlineSince == nil {
            offlineSince = now
            attemptCount = 0
            limitWindowStart = now
            limitReachedNotified = false
            setResult("Network offline; hotspot fallback waiting for connection", ok: nil, at: now)
            Logger.shared.warn("Network appears offline (pathSatisfied=\(satisfied), \(config.wifiInterface)_ip=\(ip ?? "none"))")
        }

        guard config.enabled else { return }
        guard !config.ssid.isEmpty else { return }

        if battery.onBattery && battery.percent < config.minimumBatteryPercent {
            setResult("skipped: battery \(battery.percent)% < \(config.minimumBatteryPercent)%", ok: false, at: now)
            return
        }

        let elapsedOffline = now.timeIntervalSince(offlineSince ?? now)
        guard elapsedOffline >= TimeInterval(config.delaySeconds) else { return }

        if let limitReason = limitReachedReason(config: config, now: now) {
            if !limitReachedNotified {
                limitReachedNotified = true
                let msg = "Retry limit reached (\(limitReason)); pausing automatic attempts until network is back"
                setResult(msg, ok: false, at: now)
                Logger.shared.warn(msg)
            }
            return
        }

        if let last = lastAttemptAt, now.timeIntervalSince(last) < TimeInterval(config.retrySeconds) {
            return
        }

        limitReachedNotified = false
        attemptCount += 1
        _ = connectNow(config: config, forceDryRun: nil, reason: "offline for \(Int(elapsedOffline))s")
    }

    private func setResult(_ message: String, ok: Bool?, at date: Date = Date()) {
        lastResult = message
        lastOK = ok
        lastEventAt = date
    }

    private func subnetPrefix(_ ip: String) -> String? {
        let parts = ip.split(separator: ".")
        guard parts.count == 4 else { return nil }
        return parts.prefix(3).joined(separator: ".")
    }

    private func limitReachedReason(config: HotspotFallbackConfig, now: Date) -> String? {
        if config.maxAttempts > 0 && attemptCount >= config.maxAttempts {
            return "maxAttempts=\(config.maxAttempts)"
        }
        if config.maxDurationSeconds > 0 {
            let start = limitWindowStart ?? offlineSince ?? now
            if now.timeIntervalSince(start) >= TimeInterval(config.maxDurationSeconds) {
                return "maxDuration=\(config.maxDurationSeconds)s"
            }
        }
        return nil
    }

    func connectNow(config: HotspotFallbackConfig, forceDryRun: Bool?, reason: String) -> (Bool, String) {
        let isDryRun = forceDryRun ?? config.dryRun
        let now = Date()
        lastAttemptAt = now

        if isDryRun {
            let msg = "[dry-run] Would connect \(config.wifiInterface) to SSID '\(config.ssid)' (\(reason))"
            setResult(msg, ok: true, at: now)
            Logger.shared.info(msg)
            return (true, msg)
        }

        Logger.shared.info("Attempting hotspot fallback to '\(config.ssid)' on \(config.wifiInterface) (\(reason))")
        preJoinIP = wifiIPv4
        joinedSubnet = nil

        // Prefer privileged helper. Uses the locally stored password when set, otherwise
        // falls back to reading the AirPort password from System.keychain without GUI prompts.
        if SystemProbes.isPrivilegedHelperInstalled() {
            let hasLocalPassword = !config.password.isEmpty
            let helperArgs = hasLocalPassword
                ? ["-n", MacChillPaths.powerHelperPath, "hotspot-connect-pw", config.wifiInterface, config.ssid]
                : ["-n", MacChillPaths.powerHelperPath, "hotspot-connect", config.wifiInterface, config.ssid]
            let res = SystemProbes.runCommand(
                "/usr/bin/sudo",
                args: helperArgs,
                timeoutSeconds: 25,
                stdinData: hasLocalPassword ? Data((config.password + "\n").utf8) : nil
            )
            let combined = (res.stdout + " " + res.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            if res.exitCode == 0 {
                waitingForHotspotReconnect = true
                let msg = "Join executed for '\(config.ssid)' on \(config.wifiInterface) via macchill-power; verifying network"
                setResult(msg, ok: true, at: Date())
                Logger.shared.info(msg)
                return (true, msg)
            } else {
                preJoinIP = nil
                let detail = combined.isEmpty ? "no output" : combined
                let msg = "Hotspot connect failed (iface \(config.wifiInterface), SSID '\(config.ssid)', helper exit \(res.exitCode)): \(detail)"
                setResult(msg, ok: false, at: Date())
                Logger.shared.warn(msg)
                return (false, msg)
            }
        }

        // Unprivileged fallback: pass local password when configured; otherwise rely on
        // open networks / auto-keychain lookup.
        let fallbackArgs = config.password.isEmpty
            ? ["-setairportnetwork", config.wifiInterface, config.ssid]
            : ["-setairportnetwork", config.wifiInterface, config.ssid, config.password]
        let res = SystemProbes.runCommand(
            "/usr/sbin/networksetup",
            args: fallbackArgs,
            timeoutSeconds: 20
        )
        let combined = (res.stdout + " " + res.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
        if res.exitCode == 0 && !combined.lowercased().contains("failed") && !combined.lowercased().contains("could not find") {
            waitingForHotspotReconnect = true
            let msg = "Join executed for '\(config.ssid)' on \(config.wifiInterface) via networksetup; verifying network"
            setResult(msg, ok: true, at: Date())
            Logger.shared.info(msg)
            return (true, msg)
        }

        preJoinIP = nil
        let detail = combined.isEmpty ? "no output" : combined
        let msg = "Hotspot connect failed (iface \(config.wifiInterface), SSID '\(config.ssid)', helper not installed; exit \(res.exitCode)): \(detail)"
        setResult(msg, ok: false, at: Date())
        Logger.shared.warn(msg)
        return (false, msg)
    }
}
