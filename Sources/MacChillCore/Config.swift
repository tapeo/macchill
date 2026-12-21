import Foundation

public enum SshPolicy: String, Codable, Sendable {
    case closeAll = "close_all"
    case guiOnly = "gui_only"
    case skipAll = "skip_all"
}

public enum ThermalLevel: String, Codable, Sendable {
    case nominal
    case fair
    case serious
    case critical

    public var severity: Int {
        switch self {
        case .nominal: return 0
        case .fair: return 1
        case .serious: return 2
        case .critical: return 3
        }
    }
}

public struct ThermalSafetyConfig: Codable, Sendable {
    public var enabled: Bool
    public var minLevel: ThermalLevel
    public var sustainSeconds: Int

    public init(enabled: Bool = true, minLevel: ThermalLevel = .serious, sustainSeconds: Int = 180) {
        self.enabled = enabled
        self.minLevel = minLevel
        self.sustainSeconds = sustainSeconds
    }
}

public struct AwakeConfig: Codable, Sendable {
    public var enabled: Bool
    public var closedLidEnabled: Bool
    public var pauseBelowBatteryPercent: Int
    public var resumeAboveBatteryPercent: Int
    public var thermalSafety: ThermalSafetyConfig
    public var lowPowerModeOnBattery: Bool

    public init(
        enabled: Bool = true,
        closedLidEnabled: Bool = true,
        pauseBelowBatteryPercent: Int = 20,
        resumeAboveBatteryPercent: Int = 25,
        thermalSafety: ThermalSafetyConfig = ThermalSafetyConfig(),
        lowPowerModeOnBattery: Bool = true
    ) {
        self.enabled = enabled
        self.closedLidEnabled = closedLidEnabled
        self.pauseBelowBatteryPercent = pauseBelowBatteryPercent
        self.resumeAboveBatteryPercent = resumeAboveBatteryPercent
        self.thermalSafety = thermalSafety
        self.lowPowerModeOnBattery = lowPowerModeOnBattery
    }
}

public struct IdleCleanerConfig: Codable, Sendable {
    public var enabled: Bool
    public var dryRun: Bool
    public var batteryOnly: Bool
    public var idleMinutes: Int
    public var warningMinutesBefore: Int
    public var sleepDisplayOnIdle: Bool
    public var skipIfMediaActive: Bool
    public var sshPolicy: SshPolicy
    public var targetApps: [String]
    public var devHeavyApps: [String]
    public var serviceStopHooks: [String: [String]]
    public var protectedApps: [String]

    public init(
        enabled: Bool = true,
        dryRun: Bool = false,
        batteryOnly: Bool = true,
        idleMinutes: Int = 60,
        warningMinutesBefore: Int = 5,
        sleepDisplayOnIdle: Bool = true,
        skipIfMediaActive: Bool = true,
        sshPolicy: SshPolicy = .closeAll,
        targetApps: [String] = IdleCleanerConfig.defaultTargetApps,
        devHeavyApps: [String] = IdleCleanerConfig.defaultDevHeavyApps,
        serviceStopHooks: [String: [String]] = IdleCleanerConfig.defaultStopHooks,
        protectedApps: [String] = IdleCleanerConfig.defaultProtectedApps
    ) {
        self.enabled = enabled
        self.dryRun = dryRun
        self.batteryOnly = batteryOnly
        self.idleMinutes = idleMinutes
        self.warningMinutesBefore = warningMinutesBefore
        self.sleepDisplayOnIdle = sleepDisplayOnIdle
        self.skipIfMediaActive = skipIfMediaActive
        self.sshPolicy = sshPolicy
        self.targetApps = targetApps
        self.devHeavyApps = devHeavyApps
        self.serviceStopHooks = serviceStopHooks
        self.protectedApps = protectedApps
    }

    public static let defaultTargetApps: [String] = [
        "it.ricu.pola",
        "com.ardia.browser",
        "com.google.Chrome",
        "company.thebrowser.Browser",
        "app.zen-browser.zen",
        "org.mozilla.firefox",
        "dev.kdrag0n.MacVirt",
        "com.microsoft.VSCode",
        "com.apple.dt.Xcode",
        "com.google.android.studio",
        "ai.elementlabs.lmstudio",
        "com.electron.ollama",
        "ru.keepcoder.Telegram",
        "at.studio.AsideBrowser",
    ]

    public static let defaultDevHeavyApps: [String] = [
        "dev.kdrag0n.MacVirt",
        "com.microsoft.VSCode",
        "com.apple.dt.Xcode",
        "com.google.android.studio",
        "ai.elementlabs.lmstudio",
        "com.electron.ollama",
    ]

    public static let defaultStopHooks: [String: [String]] = [
        "dev.kdrag0n.MacVirt": ["/opt/homebrew/bin/orbctl", "stop"],
    ]

    public static let defaultProtectedApps: [String] = [
        "com.apple.finder",
        "io.tailscale.ipn.macsys",
        "com.t3tools.t3code",
        "com.bitwarden.desktop",
        "com.lwouis.alt-tab-macos",
        "com.raycast.macos",
        "app.monitorcontrol.MonitorControl",
        "dev.pbackup.menu",
        "dev.pbackup.app",
        "dev.corami.macchill.app",
    ]
}

public struct HotspotFallbackConfig: Codable, Sendable {
    public var enabled: Bool
    public var dryRun: Bool
    public var wifiInterface: String
    public var ssid: String
    /// Locally stored hotspot password. Empty means use System.keychain via macchill-power.
    public var password: String
    public var delaySeconds: Int
    public var retrySeconds: Int
    public var minimumBatteryPercent: Int
    public var probeHost: String
    public var probePort: UInt16
    public var notifyOnConnect: Bool
    /// 0 means unlimited (retry forever until network is back).
    public var maxAttempts: Int
    /// 0 means unlimited (retry forever until network is back).
    public var maxDurationSeconds: Int

    public init(
        enabled: Bool = true,
        dryRun: Bool = false,
        wifiInterface: String = "en0",
        ssid: String = "iPhone di Matteo",
        password: String = "",
        delaySeconds: Int = 15,
        retrySeconds: Int = 30,
        minimumBatteryPercent: Int = 20,
        probeHost: String = "1.1.1.1",
        probePort: UInt16 = 443,
        notifyOnConnect: Bool = true,
        maxAttempts: Int = 0,
        maxDurationSeconds: Int = 0
    ) {
        self.enabled = enabled
        self.dryRun = dryRun
        self.wifiInterface = wifiInterface
        self.ssid = ssid
        self.password = password
        self.delaySeconds = delaySeconds
        self.retrySeconds = retrySeconds
        self.minimumBatteryPercent = minimumBatteryPercent
        self.probeHost = probeHost
        self.probePort = probePort
        self.notifyOnConnect = notifyOnConnect
        self.maxAttempts = maxAttempts
        self.maxDurationSeconds = maxDurationSeconds
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, dryRun, wifiInterface, ssid, password, delaySeconds, retrySeconds
        case minimumBatteryPercent, probeHost, probePort, notifyOnConnect
        case maxAttempts, maxDurationSeconds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = HotspotFallbackConfig()
        self.enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? defaults.enabled
        self.dryRun = try c.decodeIfPresent(Bool.self, forKey: .dryRun) ?? defaults.dryRun
        self.wifiInterface = try c.decodeIfPresent(String.self, forKey: .wifiInterface) ?? defaults.wifiInterface
        self.ssid = try c.decodeIfPresent(String.self, forKey: .ssid) ?? defaults.ssid
        self.password = try c.decodeIfPresent(String.self, forKey: .password) ?? defaults.password
        self.delaySeconds = try c.decodeIfPresent(Int.self, forKey: .delaySeconds) ?? defaults.delaySeconds
        self.retrySeconds = try c.decodeIfPresent(Int.self, forKey: .retrySeconds) ?? defaults.retrySeconds
        self.minimumBatteryPercent = try c.decodeIfPresent(Int.self, forKey: .minimumBatteryPercent) ?? defaults.minimumBatteryPercent
        self.probeHost = try c.decodeIfPresent(String.self, forKey: .probeHost) ?? defaults.probeHost
        self.probePort = try c.decodeIfPresent(UInt16.self, forKey: .probePort) ?? defaults.probePort
        self.notifyOnConnect = try c.decodeIfPresent(Bool.self, forKey: .notifyOnConnect) ?? defaults.notifyOnConnect
        self.maxAttempts = try c.decodeIfPresent(Int.self, forKey: .maxAttempts) ?? defaults.maxAttempts
        self.maxDurationSeconds = try c.decodeIfPresent(Int.self, forKey: .maxDurationSeconds) ?? defaults.maxDurationSeconds
    }
}

public struct MacChillConfig: Codable, Sendable {
    public var version: Int
    public var managePower: Bool
    public var pollIntervalSeconds: Int
    public var awake: AwakeConfig
    public var idleCleaner: IdleCleanerConfig
    public var hotspotFallback: HotspotFallbackConfig

    public init(
        version: Int = 1,
        managePower: Bool = true,
        pollIntervalSeconds: Int = 15,
        awake: AwakeConfig = AwakeConfig(),
        idleCleaner: IdleCleanerConfig = IdleCleanerConfig(),
        hotspotFallback: HotspotFallbackConfig = HotspotFallbackConfig()
    ) {
        self.version = version
        self.managePower = managePower
        self.pollIntervalSeconds = pollIntervalSeconds
        self.awake = awake
        self.idleCleaner = idleCleaner
        self.hotspotFallback = hotspotFallback
    }

    public static func shadowDefault() -> MacChillConfig {
        var cfg = MacChillConfig()
        cfg.managePower = false
        cfg.idleCleaner.dryRun = true
        cfg.hotspotFallback.dryRun = true
        return cfg
    }

    public static func loadOrCreate(shadowIfMissing: Bool = false) throws -> MacChillConfig {
        try MacChillPaths.ensureDirectories()
        let url = MacChillPaths.configFile
        if FileManager.default.fileExists(atPath: url.path) {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(MacChillConfig.self, from: data)
        }
        let cfg = shadowIfMissing ? shadowDefault() : MacChillConfig()
        try cfg.save()
        return cfg
    }

    public func save() throws {
        try MacChillPaths.ensureDirectories()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        try data.write(to: MacChillPaths.configFile, options: .atomic)
        // Config can contain the locally stored hotspot password: keep it owner-only.
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: MacChillPaths.configFile.path
        )
    }
}
