import AppKit
import Foundation
import MacChillMonitorCore
import MacChillMonitorSystem
import MacChillCore

final class MacChillDaemon: @unchecked Sendable {
    static let version = "0.1.0"

    private let startedAt = Date()
    private var config: MacChillConfig
    private let powerManager = PowerManager()
    private let idleCleaner = IdleCleaner()
    private let hotspotManager = HotspotManager()
    private let thermalSensor = ThermalSensorReader()
    private var socketServer: UnixSocketServer?
    private var timer: DispatchSourceTimer?

    private var lastBattery = BatterySnapshot(percent: 100, onBattery: false, charging: false)
    private var lastThermal = MacChillCore.ThermalLevel.nominal
    private var lastDieTempCelsius: Double?
    private var lastMemoryPressure = "normal"
    private var lastSwapUsedGB: Double = 0
    private var lastDiskFreeGB: Double = 0
    private var lastSuspendedNames: [String] = []
    private var lastHidIdle = 0
    private var lastSshCount = 0
    private var lastMediaActive = false

    private struct FileStamp: Equatable {
        let modified: Date?
        let size: Int64?
    }
    private var cachedSuspendedNames: [String]?
    private var suspendedStamp = FileStamp(modified: nil, size: nil)

    private let statusLock = NSLock()
    private var cachedStatus: DaemonStatus?

    private let stateQueue = DispatchQueue(label: "dev.corami.macchill.state")

    init(config: MacChillConfig) {
        self.config = config
    }

    func start() throws {
        Logger.shared.info("macchilld v\(Self.version) starting (pid=\(getpid()), managePower=\(config.managePower), idleDryRun=\(config.idleCleaner.dryRun), hotspotDryRun=\(config.hotspotFallback.dryRun))")

        hotspotManager.start()

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let daemon = self else { return }
            daemon.stateQueue.async {
                daemon.idleCleaner.markWake()
            }
        }

        // Initial tick before opening the socket so `status` has a snapshot right away.
        stateQueue.sync { [weak self] in
            self?.tick()
        }

        let server = UnixSocketServer(socketPath: MacChillPaths.socketPath) { [weak self] req in
            guard let self else {
                return IPCResponse(ok: false, message: "Daemon shutting down")
            }
            if req.command.lowercased() == "status" {
                return self.cachedStatusResponse()
            }
            return self.stateQueue.sync {
                self.handle(request: req)
            }
        }
        try server.start()
        self.socketServer = server

        startTimer()
    }

    private func startTimer() {
        timer?.cancel()
        let interval = max(5, config.pollIntervalSeconds)
        let t = DispatchSource.makeTimerSource(queue: stateQueue)
        t.schedule(deadline: .now() + .seconds(interval), repeating: .seconds(interval))
        t.setEventHandler { [weak self] in
            self?.tick()
        }
        timer = t
        t.resume()
    }

    func shutdown() {
        stateQueue.sync {
            Logger.shared.info("macchilld shutting down cleanly")
            timer?.cancel()
            timer = nil
            socketServer?.stop()
            socketServer = nil
            hotspotManager.stop()
            powerManager.shutdown(managePower: config.managePower)
        }
    }

    private func tick() {
        lastBattery = SystemProbes.readBattery()
        lastThermal = SystemProbes.readThermalLevel()
        lastDieTempCelsius = thermalSensor.hottestDieTemperature()
        lastMemoryPressure = switch MemoryReader.pressureLevel() {
        case .normal: "normal"
        case .warning: "warning"
        case .critical: "critical"
        }
        lastSwapUsedGB = Double(MemoryReader.swapUsedBytes()) / 1_073_741_824.0
        lastDiskFreeGB = Double(DiskReader.state().availableBytes) / 1_000_000_000.0
        lastSuspendedNames = loadSuspendedNames()
        lastHidIdle = SystemProbes.readHidIdleSeconds()
        lastSshCount = SystemProbes.readSshSessionCount()
        lastMediaActive = SystemProbes.isMediaActive()

        powerManager.tick(config: config, battery: lastBattery, thermal: lastThermal)
        idleCleaner.tick(
            config: config.idleCleaner,
            battery: lastBattery,
            hidIdleSeconds: lastHidIdle,
            sshActive: lastSshCount > 0,
            mediaActive: lastMediaActive
        )
        hotspotManager.tick(config: config.hotspotFallback, battery: lastBattery)
        _ = buildStatus()
    }

    private func loadSuspendedNames() -> [String] {
        let url = SupportDirectory.url(file: "suspended.json")
        let stamp = fileStamp(at: url)
        if stamp == suspendedStamp, let cached = cachedSuspendedNames {
            return cached
        }
        let names: [String]
        if let entries = try? JSONFileStore.load([SuspendedProcessEntry].self, from: url) {
            names = Array(Set(entries.map(\.reason))).sorted()
        } else {
            names = []
        }
        suspendedStamp = stamp
        cachedSuspendedNames = names
        return names
    }

    private func fileStamp(at url: URL) -> FileStamp {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return FileStamp(modified: nil, size: nil)
        }
        return FileStamp(
            modified: attrs[.modificationDate] as? Date,
            size: (attrs[.size] as? NSNumber)?.int64Value
        )
    }

    private func storeCachedStatus(_ status: DaemonStatus) {
        statusLock.lock()
        cachedStatus = status
        statusLock.unlock()
    }

    private func currentCachedStatus() -> DaemonStatus? {
        statusLock.lock()
        defer { statusLock.unlock() }
        return cachedStatus
    }

    private func cachedStatusResponse() -> IPCResponse {
        if let status = currentCachedStatus() {
            return IPCResponse(ok: true, message: "ok", status: status)
        }
        return stateQueue.sync {
            tick()
            let status = currentCachedStatus() ?? buildStatus()
            return IPCResponse(ok: true, message: "ok", status: status)
        }
    }

    private func buildStatus() -> DaemonStatus {
        let running = idleCleaner.runningTargets(config: config.idleCleaner, sshActive: lastSshCount > 0).map { $0.1 }
        let status = DaemonStatus(
            daemonVersion: Self.version,
            pid: getpid(),
            uptimeSeconds: Int(Date().timeIntervalSince(startedAt)),
            managePower: config.managePower,
            privilegedHelperInstalled: SystemProbes.isPrivilegedHelperInstalled(),
            batteryPercent: lastBattery.percent,
            onBattery: lastBattery.onBattery,
            charging: lastBattery.charging,
            thermalLevel: lastThermal.rawValue,
            thermalGuardActive: powerManager.thermalGuardActive,
            awakeEnabled: config.awake.enabled,
            awakeHoldingAssertion: powerManager.holdingAssertion,
            awakePausedUntil: powerManager.pausedUntil,
            awakeBatteryPaused: powerManager.batteryPaused,
            closedLidConfigured: config.awake.closedLidEnabled,
            sleepDisabledActual: powerManager.lastObservedSleepDisabled,
            hidIdleSeconds: lastHidIdle,
            idleThresholdMinutes: config.idleCleaner.idleMinutes,
            idleCleanerEnabled: config.idleCleaner.enabled,
            idleDryRun: config.idleCleaner.dryRun,
            idlePausedUntil: idleCleaner.pausedUntil,
            idleRanForCurrentCycle: idleCleaner.didRunForCurrentCycle,
            mediaActive: lastMediaActive,
            sshActive: lastSshCount > 0,
            sshSessionCount: lastSshCount,
            sshPolicy: config.idleCleaner.sshPolicy.rawValue,
            runningTargetApps: running,
            lastClosed: idleCleaner.loadLastClosed(),
            networkOnline: hotspotManager.networkOnline,
            wifiIPv4: hotspotManager.wifiIPv4,
            offlineSeconds: hotspotManager.offlineSeconds,
            hotspotEnabled: config.hotspotFallback.enabled,
            hotspotDryRun: config.hotspotFallback.dryRun,
            hotspotSsid: config.hotspotFallback.ssid,
            hotspotInterface: config.hotspotFallback.wifiInterface,
            hotspotLastAttemptAt: hotspotManager.lastAttemptAt,
            hotspotLastEventAt: hotspotManager.lastEventAt,
            hotspotLastResult: hotspotManager.lastResult,
            hotspotLastOK: hotspotManager.lastOK,
            hotspotHasLocalPassword: !config.hotspotFallback.password.isEmpty,
            dieTempCelsius: lastDieTempCelsius,
            memoryPressure: lastMemoryPressure,
            swapUsedGB: lastSwapUsedGB,
            diskFreeGB: lastDiskFreeGB,
            suspendedProcesses: lastSuspendedNames
        )
        storeCachedStatus(status)
        return status
    }

    private func persistConfig() -> String? {
        do {
            try config.save()
            return nil
        } catch {
            return "Failed to save config: \(error.localizedDescription)"
        }
    }

    private func handle(request: IPCRequest) -> IPCResponse {
        let cmd = request.command.lowercased()
        let args = request.args

        switch cmd {
        case "ping":
            return IPCResponse(ok: true, message: "pong")

        case "status":
            if let status = currentCachedStatus() {
                return IPCResponse(ok: true, message: "ok", status: status)
            }
            tick()
            return IPCResponse(ok: true, message: "ok", status: currentCachedStatus() ?? buildStatus())

        case "awake":
            guard let sub = args.first?.lowercased() else {
                return IPCResponse(ok: false, message: "Usage: awake on|off|pause <duration>")
            }
            switch sub {
            case "on":
                config.awake.enabled = true
                powerManager.clearPause()
                if let err = persistConfig() { return IPCResponse(ok: false, message: err) }
                tick()
                return IPCResponse(ok: true, message: "Keep-awake enabled", status: buildStatus())
            case "off":
                config.awake.enabled = false
                powerManager.clearPause()
                if let err = persistConfig() { return IPCResponse(ok: false, message: err) }
                tick()
                return IPCResponse(ok: true, message: "Keep-awake disabled", status: buildStatus())
            case "pause":
                guard args.count >= 2, let secs = DurationParser.parseSeconds(args[1]) else {
                    return IPCResponse(ok: false, message: "Usage: awake pause <duration> (e.g. 30m, 2h)")
                }
                powerManager.pause(seconds: secs)
                tick()
                return IPCResponse(ok: true, message: "Keep-awake paused for \(args[1])", status: buildStatus())
            default:
                return IPCResponse(ok: false, message: "Unknown awake subcommand '\(sub)'")
            }

        case "lid":
            guard let sub = args.first?.lowercased(), (sub == "on" || sub == "off") else {
                return IPCResponse(ok: false, message: "Usage: lid on|off")
            }
            config.awake.closedLidEnabled = (sub == "on")
            if let err = persistConfig() { return IPCResponse(ok: false, message: err) }
            tick()
            return IPCResponse(ok: true, message: "Closed-lid keep-awake set to \(sub)", status: buildStatus())

        case "idle":
            guard let sub = args.first?.lowercased() else {
                return IPCResponse(ok: false, message: "Usage: idle now|dry-run|pause <dur>|resume|on|off|minutes <n>")
            }
            switch sub {
            case "now":
                let closed = idleCleaner.runCleanup(
                    config: config.idleCleaner,
                    sshActive: lastSshCount > 0,
                    forceDryRun: false,
                    reason: "manual CLI"
                )
                return IPCResponse(ok: true, message: "Closed \(closed.count) app(s)", apps: closed)
            case "dry-run":
                let wouldClose = idleCleaner.runCleanup(
                    config: config.idleCleaner,
                    sshActive: lastSshCount > 0,
                    forceDryRun: true,
                    reason: "manual dry-run"
                )
                return IPCResponse(ok: true, message: "Dry-run matched \(wouldClose.count) running target app(s)", apps: wouldClose)
            case "pause":
                guard args.count >= 2, let secs = DurationParser.parseSeconds(args[1]) else {
                    return IPCResponse(ok: false, message: "Usage: idle pause <duration> (e.g. 30m, 2h)")
                }
                idleCleaner.pause(seconds: secs)
                return IPCResponse(ok: true, message: "Idle cleaner paused for \(args[1])", status: buildStatus())
            case "resume":
                idleCleaner.resume()
                return IPCResponse(ok: true, message: "Idle cleaner resumed", status: buildStatus())
            case "on":
                config.idleCleaner.enabled = true
                if let err = persistConfig() { return IPCResponse(ok: false, message: err) }
                return IPCResponse(ok: true, message: "Idle cleaner enabled", status: buildStatus())
            case "off":
                config.idleCleaner.enabled = false
                if let err = persistConfig() { return IPCResponse(ok: false, message: err) }
                return IPCResponse(ok: true, message: "Idle cleaner disabled", status: buildStatus())
            case "minutes":
                guard args.count >= 2, let mins = Int(args[1]), mins >= 1 else {
                    return IPCResponse(ok: false, message: "Usage: idle minutes <positive-integer>")
                }
                config.idleCleaner.idleMinutes = mins
                if let err = persistConfig() { return IPCResponse(ok: false, message: err) }
                return IPCResponse(ok: true, message: "Idle threshold set to \(mins) minute(s)", status: buildStatus())
            default:
                return IPCResponse(ok: false, message: "Unknown idle subcommand '\(sub)'")
            }

        case "hotspot":
            guard let sub = args.first?.lowercased() else {
                return IPCResponse(ok: false, message: "Usage: hotspot status|connect|dry-run|on|off|ssid <name>|max-attempts <n|off>|max-duration <dur|off>|set-password|clear-password")
            }
            switch sub {
            case "status":
                tick()
                return IPCResponse(ok: true, message: "ok", status: buildStatus())
            case "connect":
                let (ok, msg) = hotspotManager.connectNow(config: config.hotspotFallback, forceDryRun: false, reason: "manual CLI")
                return IPCResponse(ok: ok, message: msg, status: buildStatus())
            case "dry-run":
                let (ok, msg) = hotspotManager.connectNow(config: config.hotspotFallback, forceDryRun: true, reason: "manual dry-run")
                return IPCResponse(ok: ok, message: msg, status: buildStatus())
            case "on":
                config.hotspotFallback.enabled = true
                if let err = persistConfig() { return IPCResponse(ok: false, message: err) }
                return IPCResponse(ok: true, message: "Hotspot fallback enabled", status: buildStatus())
            case "off":
                config.hotspotFallback.enabled = false
                if let err = persistConfig() { return IPCResponse(ok: false, message: err) }
                return IPCResponse(ok: true, message: "Hotspot fallback disabled", status: buildStatus())
            case "ssid":
                guard args.count >= 2 else {
                    return IPCResponse(ok: false, message: "Usage: hotspot ssid <SSID>")
                }
                config.hotspotFallback.ssid = args.dropFirst().joined(separator: " ")
                if let err = persistConfig() { return IPCResponse(ok: false, message: err) }
                return IPCResponse(ok: true, message: "Hotspot SSID set to '\(config.hotspotFallback.ssid)'", status: buildStatus())
            case "set-password":
                guard args.count >= 2, !args[1].isEmpty else {
                    return IPCResponse(ok: false, message: "Password required (use: macchill hotspot password)")
                }
                config.hotspotFallback.password = args[1]
                if let err = persistConfig() { return IPCResponse(ok: false, message: err) }
                return IPCResponse(ok: true, message: "Hotspot password saved locally", status: buildStatus())
            case "clear-password":
                config.hotspotFallback.password = ""
                if let err = persistConfig() { return IPCResponse(ok: false, message: err) }
                return IPCResponse(ok: true, message: "Hotspot password cleared (Keychain will be used)", status: buildStatus())
            case "max-attempts":
                guard args.count >= 2 else {
                    return IPCResponse(ok: false, message: "Usage: hotspot max-attempts <n|off>")
                }
                let raw = args[1].lowercased()
                let value: Int
                if raw == "off" || raw == "unlimited" {
                    value = 0
                } else if let n = Int(raw), n >= 0 {
                    value = n
                } else {
                    return IPCResponse(ok: false, message: "Usage: hotspot max-attempts <n|off>")
                }
                config.hotspotFallback.maxAttempts = value
                if let err = persistConfig() { return IPCResponse(ok: false, message: err) }
                let desc = value == 0 ? "unlimited" : "\(value)"
                return IPCResponse(ok: true, message: "Hotspot max attempts set to \(desc)", status: buildStatus())
            case "max-duration":
                guard args.count >= 2 else {
                    return IPCResponse(ok: false, message: "Usage: hotspot max-duration <duration|off> (e.g. 10m, 2h)")
                }
                let raw = args[1].lowercased()
                let value: Int
                if raw == "off" || raw == "unlimited" || raw == "0" {
                    value = 0
                } else if let secs = DurationParser.parseSeconds(raw) {
                    value = max(1, Int(secs.rounded()))
                } else {
                    return IPCResponse(ok: false, message: "Usage: hotspot max-duration <duration|off> (e.g. 10m, 2h)")
                }
                config.hotspotFallback.maxDurationSeconds = value
                if let err = persistConfig() { return IPCResponse(ok: false, message: err) }
                let desc = value == 0 ? "unlimited" : "\(value)s"
                return IPCResponse(ok: true, message: "Hotspot max duration set to \(desc)", status: buildStatus())
            default:
                return IPCResponse(ok: false, message: "Unknown hotspot subcommand '\(sub)'")
            }

        case "resume":
            let sem = DispatchSemaphore(value: 0)
            Task {
                await SuspendedProcessRegistry().resumeAll(origin: nil)
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 5)
            tick()
            return IPCResponse(ok: true, message: "Resumed all suspended processes", status: buildStatus())

        case "config":
            let sub = args.first?.lowercased() ?? ""
            switch sub {
            case "reload":
                do {
                    config = try MacChillConfig.loadOrCreate()
                    startTimer()
                    tick()
                    return IPCResponse(ok: true, message: "Config reloaded from \(MacChillPaths.configFile.path)", status: buildStatus())
                } catch {
                    return IPCResponse(ok: false, message: "Failed to reload config: \(error.localizedDescription)")
                }
            default:
                return IPCResponse(ok: false, message: "Usage: config reload")
            }

        default:
            return IPCResponse(ok: false, message: "Unknown command '\(cmd)'")
        }
    }
}
