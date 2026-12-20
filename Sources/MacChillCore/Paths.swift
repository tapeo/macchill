import Foundation

public enum MacChillPaths {
    public static var home: URL {
        FileManager.default.homeDirectoryForCurrentUser
    }

    public static var configDir: URL {
        home.appendingPathComponent(".config/macchill", isDirectory: true)
    }

    public static var configFile: URL {
        configDir.appendingPathComponent("config.json")
    }

    public static var supportDir: URL {
        home.appendingPathComponent("Library/Application Support/macchill", isDirectory: true)
    }

    public static var socketPath: String {
        supportDir.appendingPathComponent("control.sock").path
    }

    public static var lastClosedFile: URL {
        supportDir.appendingPathComponent("last-closed.json")
    }

    public static var logFile: URL {
        home.appendingPathComponent("Library/Logs/macchill.log")
    }

    public static let powerHelperPath = "/usr/local/libexec/macchill-power"

    public static func ensureDirectories() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: configDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: supportDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: logFile.deletingLastPathComponent(), withIntermediateDirectories: true)
    }
}
