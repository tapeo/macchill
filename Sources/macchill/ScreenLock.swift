import Darwin
import Foundation
import MacChillCore

enum ScreenLock {
    enum UnlockOutcome {
        case unlocked
        case alreadyUnlocked
        case cuaDriverUnavailable
        case stateUnavailable
        case failed
    }

    enum LockOutcome {
        case locked
        case alreadyLocked
        case cuaDriverUnavailable
        case stateUnavailable
        case failed
    }

    struct CommandResult {
        let status: Int32
        let stdout: String
        let stderr: String
    }

    static let cuaDriverPath = "/Applications/CuaDriver.app/Contents/MacOS/cua-driver"
    private static let ioregPath = "/usr/sbin/ioreg"
    private static let caffeinatePath = "/usr/bin/caffeinate"
    private static let psPath = "/bin/ps"

    private static var pidFileURL: URL {
        MacChillPaths.supportDir.appendingPathComponent("auto-lock.pid")
    }

    static func isLocked() -> Bool? {
        let result = runCommand(ioregPath, args: ["-n", "Root", "-d1"])
        guard result.status == 0 else { return nil }

        if result.stdout.contains("\"IOConsoleLocked\" = Yes") {
            return true
        }
        if result.stdout.contains("\"CGSSessionScreenIsLocked\"=Yes") {
            return true
        }
        if result.stdout.contains("\"CGSSessionScreenIsLocked\" = Yes") {
            return true
        }
        if result.stdout.contains("\"IOConsoleLocked\" = No") {
            return false
        }
        if result.stdout.contains("\"CGSSessionScreenIsLocked\"=No") {
            return false
        }
        if result.stdout.contains("\"CGSSessionScreenIsLocked\" = No") {
            return false
        }
        return nil
    }

    static func unlock(password: String) -> UnlockOutcome {
        guard FileManager.default.isExecutableFile(atPath: cuaDriverPath) else {
            return .cuaDriverUnavailable
        }
        guard let locked = isLocked() else {
            return .stateUnavailable
        }
        if !locked {
            return .alreadyUnlocked
        }

        wakeDisplay()
        if !pressKey("space") {
            return .failed
        }
        if !typeText(password) {
            return .failed
        }
        if !pressKey("return") {
            return .failed
        }

        for _ in 0..<12 {
            Thread.sleep(forTimeInterval: 0.5)
            if let state = isLocked(), !state {
                return .unlocked
            }
        }
        return .failed
    }

    static func lock() -> LockOutcome {
        guard FileManager.default.isExecutableFile(atPath: cuaDriverPath) else {
            return .cuaDriverUnavailable
        }
        guard let locked = isLocked() else {
            return .stateUnavailable
        }
        if locked {
            return .alreadyLocked
        }

        wakeDisplay()
        if !hotkey(["ctrl", "cmd", "q"]) {
            return .failed
        }

        for _ in 0..<12 {
            Thread.sleep(forTimeInterval: 0.5)
            if let state = isLocked(), state {
                return .locked
            }
        }
        return .failed
    }

    static func scheduleAutoLock(seconds: TimeInterval) -> Bool {
        cancelScheduledAutoLock()

        let executable = currentExecutablePath()
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            return false
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            "trap '' HUP; exec \"$0\" lock --after \"$1\"",
            executable,
            "\(Int(ceil(seconds)))s",
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return false
        }

        do {
            try MacChillPaths.ensureDirectories()
            try "\(process.processIdentifier)\n".write(to: pidFileURL, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    static func cancelScheduledAutoLock() {
        guard let raw = try? String(contentsOf: pidFileURL, encoding: .utf8) else {
            return
        }

        defer {
            try? FileManager.default.removeItem(at: pidFileURL)
        }

        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let pid = Int32(trimmed) else {
            return
        }

        let result = runCommand(psPath, args: ["-p", "\(pid)", "-o", "comm="], timeout: 2)
        guard result.status == 0 else {
            return
        }
        if result.stdout.lowercased().contains("macchill") {
            Darwin.kill(pid, SIGTERM)
        }
    }

    static func clearOwnScheduledLockFile() {
        guard let raw = try? String(contentsOf: pidFileURL, encoding: .utf8) else {
            return
        }

        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let pid = Int32(trimmed), pid == getpid() else {
            return
        }
        try? FileManager.default.removeItem(at: pidFileURL)
    }

    private static func wakeDisplay() {
        _ = runCommand(caffeinatePath, args: ["-u", "-t", "2"], timeout: 6)
    }

    private static func pressKey(_ key: String) -> Bool {
        let payload: [String: Any] = [
            "key": key,
            "scope": "desktop",
        ]
        return runCuaTool("press_key", payload: payload).status == 0
    }

    private static func typeText(_ text: String) -> Bool {
        let payload: [String: Any] = [
            "text": text,
            "scope": "desktop",
            "delay_ms": 25,
        ]
        return runCuaTool("type_text", payload: payload).status == 0
    }

    private static func hotkey(_ keys: [String]) -> Bool {
        let payload: [String: Any] = [
            "keys": keys,
            "scope": "desktop",
        ]
        return runCuaTool("hotkey", payload: payload).status == 0
    }

    private static func runCuaTool(_ tool: String, payload: [String: Any]) -> CommandResult {
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            return CommandResult(status: 2, stdout: "", stderr: "Invalid CuaDriver payload")
        }
        var input = body
        input.append(0x0A)
        return runCommand(cuaDriverPath, args: ["call", tool], input: input, timeout: 15)
    }

    private static func runCommand(
        _ executable: String,
        args: [String],
        input: Data? = nil,
        timeout: TimeInterval = 10
    ) -> CommandResult {
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            return CommandResult(status: 127, stdout: "", stderr: "Executable not found: \(executable)")
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args

        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("macchill-command-\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: outputURL.path, contents: nil) else {
            return CommandResult(status: 125, stdout: "", stderr: "Cannot create output file")
        }
        defer {
            try? FileManager.default.removeItem(at: outputURL)
        }
        guard let outputHandle = try? FileHandle(forWritingTo: outputURL) else {
            return CommandResult(status: 125, stdout: "", stderr: "Cannot open output file")
        }
        process.standardOutput = outputHandle
        process.standardError = outputHandle

        var inputPipe: Pipe?
        if input != nil {
            let pipe = Pipe()
            inputPipe = pipe
            process.standardInput = pipe
        } else {
            process.standardInput = FileHandle.nullDevice
        }

        do {
            try process.run()
        } catch {
            try? outputHandle.close()
            return CommandResult(status: 126, stdout: "", stderr: error.localizedDescription)
        }

        if let input, let pipe = inputPipe {
            signal(SIGPIPE, SIG_IGN)
            pipe.fileHandleForWriting.write(input)
            try? pipe.fileHandleForWriting.close()
        }

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }

        var timedOut = false
        if process.isRunning {
            process.terminate()
            timedOut = true
        }
        process.waitUntilExit()
        try? outputHandle.close()

        let outputData = (try? Data(contentsOf: outputURL)) ?? Data()
        let output = String(data: outputData, encoding: .utf8) ?? ""
        if timedOut {
            return CommandResult(status: 124, stdout: output, stderr: "Command timed out: \(executable)")
        }
        return CommandResult(status: process.terminationStatus, stdout: output, stderr: "")
    }

    private static func currentExecutablePath() -> String {
        let raw = CommandLine.arguments[0]
        if raw.contains("/") {
            return URL(fileURLWithPath: raw).resolvingSymlinksInPath().path
        }

        let pathEnvironment = ProcessInfo.processInfo.environment["PATH"] ?? ""
        for directory in pathEnvironment.split(separator: ":") {
            let candidate = URL(fileURLWithPath: String(directory)).appendingPathComponent(raw).path
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return URL(fileURLWithPath: candidate).resolvingSymlinksInPath().path
            }
        }
        return raw
    }
}
