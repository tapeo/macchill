import Foundation

import MacChillMonitorCore
import MacChillMonitorSystem

@MainActor
@Observable
final class AppSettingsStore {
    private let defaults = UserDefaults.standard

    var settings: AppSettings {
        didSet { persist() }
    }
    var protection: ProtectionSettings {
        didSet { persist() }
    }
    var presence: PresenceSettings {
        didSet { persist() }
    }
    var launchAtLogin: Bool {
        didSet { persist() }
    }
    var sampleFast: Bool {
        didSet { persist() }
    }
    var weeklySummaryEnabled: Bool {
        didSet { persist() }
    }
    var largeFileThresholdGB: Double {
        didSet { persist() }
    }
    var excludedFolders: [String] {
        didSet { persist() }
    }
    var didSetup: Bool {
        didSet { persist() }
    }

    var onChange: (() -> Void)?

    init() {
        let defaults = UserDefaults.standard
        let storedSettings = Self.read(AppSettings.self, key: "macchill.appSettings") ?? .defaults
        let storedProtection = Self.read(ProtectionSettings.self, key: "macchill.protection") ?? .defaults
        let storedPresence = Self.read(PresenceSettings.self, key: "macchill.presence") ?? .defaults
        var threshold = defaults.double(forKey: "macchill.largeFileGB")
        if threshold == 0 {
            threshold = 1
        }

        self.settings = storedSettings
        self.protection = storedProtection
        self.presence = storedPresence
        self.launchAtLogin = defaults.bool(forKey: "macchill.launchAtLogin")
        self.sampleFast = defaults.bool(forKey: "macchill.sampleFast")
        self.weeklySummaryEnabled = defaults.bool(forKey: "macchill.weeklySummary")
        self.largeFileThresholdGB = threshold
        self.excludedFolders = defaults.stringArray(forKey: "macchill.excludedFolders") ?? []
        self.didSetup = defaults.bool(forKey: "macchill.didSetup")
    }

    private func persist() {
        Self.write(settings, key: "macchill.appSettings")
        Self.write(protection, key: "macchill.protection")
        Self.write(presence, key: "macchill.presence")
        defaults.set(launchAtLogin, forKey: "macchill.launchAtLogin")
        defaults.set(sampleFast, forKey: "macchill.sampleFast")
        defaults.set(weeklySummaryEnabled, forKey: "macchill.weeklySummary")
        defaults.set(largeFileThresholdGB, forKey: "macchill.largeFileGB")
        defaults.set(excludedFolders, forKey: "macchill.excludedFolders")
        defaults.set(didSetup, forKey: "macchill.didSetup")
        onChange?()
    }

    private static func read<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else {
            return nil
        }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func write<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else {
            return
        }
        UserDefaults.standard.set(data, forKey: key)
    }
}
