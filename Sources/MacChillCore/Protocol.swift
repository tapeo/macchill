import Foundation

public struct IPCRequest: Codable, Sendable {
    public var command: String
    public var args: [String]

    public init(command: String, args: [String] = []) {
        self.command = command
        self.args = args
    }
}

public struct ClosedAppRecord: Codable, Sendable {
    public var bundleId: String
    public var name: String
    public var hadStopHook: Bool

    public init(bundleId: String, name: String, hadStopHook: Bool = false) {
        self.bundleId = bundleId
        self.name = name
        self.hadStopHook = hadStopHook
    }
}

public struct LastClosedBatch: Codable, Sendable {
    public var closedAt: Date
    public var dryRun: Bool
    public var apps: [ClosedAppRecord]

    public init(closedAt: Date, dryRun: Bool, apps: [ClosedAppRecord]) {
        self.closedAt = closedAt
        self.dryRun = dryRun
        self.apps = apps
    }
}

public struct DaemonStatus: Codable, Sendable {
    public var daemonVersion: String
    public var pid: Int32
    public var uptimeSeconds: Int
    public var managePower: Bool
    public var privilegedHelperInstalled: Bool

    public var batteryPercent: Int
    public var onBattery: Bool
    public var charging: Bool
    public var thermalLevel: String
    public var thermalGuardActive: Bool

    public var awakeEnabled: Bool
    public var awakeHoldingAssertion: Bool
    public var awakePausedUntil: Date?
    public var awakeBatteryPaused: Bool
    public var closedLidConfigured: Bool
    public var sleepDisabledActual: Bool?

    public var hidIdleSeconds: Int
    public var idleThresholdMinutes: Int
    public var idleCleanerEnabled: Bool
    public var idleDryRun: Bool
    public var idlePausedUntil: Date?
    public var idleRanForCurrentCycle: Bool
    public var mediaActive: Bool
    public var sshActive: Bool
    public var sshSessionCount: Int
    public var sshPolicy: String
    public var runningTargetApps: [ClosedAppRecord]
    public var lastClosed: LastClosedBatch?

    public var networkOnline: Bool
    public var wifiIPv4: String?
    public var offlineSeconds: Int
    public var hotspotEnabled: Bool
    public var hotspotDryRun: Bool
    public var hotspotSsid: String
    public var hotspotInterface: String?
    public var hotspotLastAttemptAt: Date?
    public var hotspotLastEventAt: Date?
    public var hotspotLastResult: String?
    public var hotspotLastOK: Bool?
    public var hotspotHasLocalPassword: Bool?

    public var dieTempCelsius: Double?
    public var memoryPressure: String?
    public var swapUsedGB: Double?
    public var diskFreeGB: Double?
    public var suspendedProcesses: [String]?

    public init(
        daemonVersion: String,
        pid: Int32,
        uptimeSeconds: Int,
        managePower: Bool,
        privilegedHelperInstalled: Bool,
        batteryPercent: Int,
        onBattery: Bool,
        charging: Bool,
        thermalLevel: String,
        thermalGuardActive: Bool,
        awakeEnabled: Bool,
        awakeHoldingAssertion: Bool,
        awakePausedUntil: Date?,
        awakeBatteryPaused: Bool,
        closedLidConfigured: Bool,
        sleepDisabledActual: Bool?,
        hidIdleSeconds: Int,
        idleThresholdMinutes: Int,
        idleCleanerEnabled: Bool,
        idleDryRun: Bool,
        idlePausedUntil: Date?,
        idleRanForCurrentCycle: Bool,
        mediaActive: Bool,
        sshActive: Bool,
        sshSessionCount: Int,
        sshPolicy: String,
        runningTargetApps: [ClosedAppRecord],
        lastClosed: LastClosedBatch?,
        networkOnline: Bool,
        wifiIPv4: String?,
        offlineSeconds: Int,
        hotspotEnabled: Bool,
        hotspotDryRun: Bool,
        hotspotSsid: String,
        hotspotInterface: String? = nil,
        hotspotLastAttemptAt: Date? = nil,
        hotspotLastEventAt: Date? = nil,
        hotspotLastResult: String? = nil,
        hotspotLastOK: Bool? = nil,
        hotspotHasLocalPassword: Bool? = nil,
        dieTempCelsius: Double? = nil,
        memoryPressure: String? = nil,
        swapUsedGB: Double? = nil,
        diskFreeGB: Double? = nil,
        suspendedProcesses: [String]? = nil
    ) {
        self.daemonVersion = daemonVersion
        self.pid = pid
        self.uptimeSeconds = uptimeSeconds
        self.managePower = managePower
        self.privilegedHelperInstalled = privilegedHelperInstalled
        self.batteryPercent = batteryPercent
        self.onBattery = onBattery
        self.charging = charging
        self.thermalLevel = thermalLevel
        self.thermalGuardActive = thermalGuardActive
        self.awakeEnabled = awakeEnabled
        self.awakeHoldingAssertion = awakeHoldingAssertion
        self.awakePausedUntil = awakePausedUntil
        self.awakeBatteryPaused = awakeBatteryPaused
        self.closedLidConfigured = closedLidConfigured
        self.sleepDisabledActual = sleepDisabledActual
        self.hidIdleSeconds = hidIdleSeconds
        self.idleThresholdMinutes = idleThresholdMinutes
        self.idleCleanerEnabled = idleCleanerEnabled
        self.idleDryRun = idleDryRun
        self.idlePausedUntil = idlePausedUntil
        self.idleRanForCurrentCycle = idleRanForCurrentCycle
        self.mediaActive = mediaActive
        self.sshActive = sshActive
        self.sshSessionCount = sshSessionCount
        self.sshPolicy = sshPolicy
        self.runningTargetApps = runningTargetApps
        self.lastClosed = lastClosed
        self.networkOnline = networkOnline
        self.wifiIPv4 = wifiIPv4
        self.offlineSeconds = offlineSeconds
        self.hotspotEnabled = hotspotEnabled
        self.hotspotDryRun = hotspotDryRun
        self.hotspotSsid = hotspotSsid
        self.hotspotInterface = hotspotInterface
        self.hotspotLastAttemptAt = hotspotLastAttemptAt
        self.hotspotLastEventAt = hotspotLastEventAt
        self.hotspotLastResult = hotspotLastResult
        self.hotspotLastOK = hotspotLastOK
        self.hotspotHasLocalPassword = hotspotHasLocalPassword
        self.dieTempCelsius = dieTempCelsius
        self.memoryPressure = memoryPressure
        self.swapUsedGB = swapUsedGB
        self.diskFreeGB = diskFreeGB
        self.suspendedProcesses = suspendedProcesses
    }
}

public struct IPCResponse: Codable, Sendable {
    public var ok: Bool
    public var message: String
    public var status: DaemonStatus?
    public var apps: [ClosedAppRecord]?
    public var configJson: String?

    public init(
        ok: Bool,
        message: String,
        status: DaemonStatus? = nil,
        apps: [ClosedAppRecord]? = nil,
        configJson: String? = nil
    ) {
        self.ok = ok
        self.message = message
        self.status = status
        self.apps = apps
        self.configJson = configJson
    }
}

public enum DurationParser {
    /// Parses strings like "30m", "2h", "90s", "1h30m", or plain minutes ("45").
    public static func parseSeconds(_ raw: String) -> TimeInterval? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.isEmpty { return nil }
        if let mins = Double(s) {
            return mins > 0 ? mins * 60 : nil
        }
        var total: Double = 0
        var numberBuf = ""
        for ch in s {
            if ch.isNumber || ch == "." {
                numberBuf.append(ch)
            } else {
                guard let val = Double(numberBuf), val >= 0 else { return nil }
                numberBuf = ""
                switch ch {
                case "s": total += val
                case "m": total += val * 60
                case "h": total += val * 3600
                case "d": total += val * 86400
                default: return nil
                }
            }
        }
        if !numberBuf.isEmpty { return nil }
        return total > 0 ? total : nil
    }
}
