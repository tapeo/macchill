import Darwin
import Foundation
import MacChillCore

func sendIPC(_ request: IPCRequest) throws -> IPCResponse {
    let sub = request.args.first?.lowercased() ?? ""
    let isSlowHotspot = request.command.lowercased() == "hotspot" && (sub == "connect" || sub == "dry-run")
    return try IPCClient.send(request, timeoutSeconds: isSlowHotspot ? 35 : 5)
}

func formatDuration(_ seconds: Int) -> String {
    if seconds < 60 { return "\(seconds)s" }
    let mins = seconds / 60
    let secs = seconds % 60
    if mins < 60 { return "\(mins)m \(secs)s" }
    let hrs = mins / 60
    let remMins = mins % 60
    return "\(hrs)h \(remMins)m"
}

func printStatusHuman(_ s: DaemonStatus) {
    let modeTag = s.managePower ? "ACTIVE" : "SHADOW (managePower=false)"
    print("MacChill v\(s.daemonVersion) [\(modeTag)]  pid=\(s.pid)  uptime=\(formatDuration(s.uptimeSeconds))")
    print("  Power helper : \(s.privilegedHelperInstalled ? "installed" : "NOT installed")")
    let pwrSrc = s.onBattery ? "Battery" : (s.charging ? "AC (charging)" : "AC")
    let tempStr = s.dieTempCelsius.map { String(format: "%.0f°C die · ", $0) } ?? ""
    print("  Battery      : \(s.batteryPercent)% (\(pwrSrc))  \(tempStr)thermal=\(s.thermalLevel)\(s.thermalGuardActive ? " [GUARD ACTIVE]" : "")")
    if let mem = s.memoryPressure, let swap = s.swapUsedGB, let disk = s.diskFreeGB {
        print(String(format: "  System       : mem=%@  swap=%.1f GB  disk=%.0f GB free", mem, swap, disk))
    }
    if let suspended = s.suspendedProcesses, !suspended.isEmpty {
        print("  Suspended    : \(suspended.count) (\(suspended.joined(separator: ", ")))")
    }

    var awakeState = s.awakeEnabled ? "on" : "off"
    if s.awakeBatteryPaused { awakeState += " (PAUSED: low battery)" }
    if s.thermalGuardActive { awakeState += " (PAUSED: thermal)" }
    if let until = s.awakePausedUntil {
        let rem = max(0, Int(until.timeIntervalSinceNow))
        awakeState += " (paused \(formatDuration(rem)))"
    }
    let sleepDisStr = s.sleepDisabledActual.map { $0 ? "1" : "0" } ?? "?"
    print("  Keep-Awake   : \(awakeState)  assertion=\(s.awakeHoldingAssertion)  closedLid=\(s.closedLidConfigured) (SleepDisabled=\(sleepDisStr))")

    var idleFlags: [String] = []
    if s.idleDryRun { idleFlags.append("dry-run") }
    if let until = s.idlePausedUntil {
        idleFlags.append("paused \(formatDuration(max(0, Int(until.timeIntervalSinceNow))))")
    }
    if s.idleRanForCurrentCycle { idleFlags.append("ran-this-cycle") }
    let flagText = idleFlags.isEmpty ? "" : " [\(idleFlags.joined(separator: ", "))]"
    print("  Idle Cleaner : \(s.idleCleanerEnabled ? "on" : "off")\(flagText)  idle=\(formatDuration(s.hidIdleSeconds)) / \(s.idleThresholdMinutes)m  media=\(s.mediaActive)  ssh=\(s.sshSessionCount) (policy=\(s.sshPolicy))")

    if s.runningTargetApps.isEmpty {
        print("  Target Apps  : none running")
    } else {
        let list = s.runningTargetApps.map { $0.name }.joined(separator: ", ")
        print("  Target Apps  : \(s.runningTargetApps.count) running (\(list))")
    }

    if let last = s.lastClosed {
        let names = last.apps.map { $0.name }.joined(separator: ", ")
        print("  Last Closed  : \(last.apps.count) app(s) [\(names)]")
    }

    let netText = s.networkOnline ? "online (ip=\(s.wifiIPv4 ?? "wired"))" : "OFFLINE (\(formatDuration(s.offlineSeconds)))"
    let hsTag = s.hotspotDryRun ? " [dry-run]" : ""
    let hsIface = s.hotspotInterface ?? "?"
    print("  Hotspot      : \(s.hotspotEnabled ? "on" : "off")\(hsTag)  net=\(netText)  target=\"\(s.hotspotSsid)\"  iface=\(hsIface)  helper=\(s.privilegedHelperInstalled ? "installed" : "MISSING")")
    if let attempt = s.hotspotLastEventAt ?? s.hotspotLastAttemptAt {
        let attemptText = attempt.formatted(date: .abbreviated, time: .standard)
        print("  Hotspot Last : [\(attemptText)] \(s.hotspotLastResult ?? "(no result)")")
    } else if let res = s.hotspotLastResult {
        print("  Hotspot Last : \(res)")
    }
    if s.hotspotLastResult != nil, s.hotspotLastOK == false, !s.networkOnline {
        print("  Hotspot Hint : controlla helper/sudoers, SSID/interfaccia e password nel Keychain di sistema (log: \(MacChillPaths.logFile.path))")
    }
}

func printUsage() {
    print("""
    macchill - Keep-awake, idle battery cleaner & hotspot fallback CLI

    Usage:
      macchill status [--json]
      macchill awake on | off | pause <duration>      (e.g. 30m, 2h)
      macchill lid on | off                           (closed-lid SleepDisabled)
      macchill idle now | dry-run | pause <dur> | resume | on | off | minutes <n>
      macchill hotspot status | connect | dry-run | on | off | ssid <name>
      macchill hotspot max-attempts <n|off> | max-duration <duration|off>
      macchill hotspot password [clear]                 (password from stdin)
      macchill resume                                 (resume thermal-suspended apps)
      macchill unlock [--for <duration>]              (password from stdin)
      macchill lock
      macchill config reload
      macchill help
    """)
}

func fail(_ message: String, code: Int32 = 1) -> Int32 {
    fputs("Error: \(message)\n", stderr)
    return code
}

func readPasswordFromStdin() -> String? {
    if isatty(STDIN_FILENO) != 0 {
        guard let pointer = getpass("Password: ") else { return nil }
        let value = String(cString: pointer)
        if value.isEmpty { return nil }
        return value
    }

    guard let line = readLine(strippingNewline: true) else { return nil }
    var value = line
    if value.hasSuffix("\r") {
        value.removeLast()
    }
    if value.isEmpty { return nil }
    return value
}

func handleUnlock(_ args: [String]) -> Int32 {
    var autoLockSeconds: TimeInterval?
    var autoLockLabel: String?
    var index = 0

    while index < args.count {
        let argument = args[index]
        if argument == "--for" {
            guard index + 1 < args.count else {
                return fail("Usage: macchill unlock [--for <duration>]")
            }
            let raw = args[index + 1]
            guard let parsed = DurationParser.parseSeconds(raw) else {
                return fail("Invalid duration '\(raw)' (examples: 30m, 2h)")
            }
            autoLockSeconds = parsed
            autoLockLabel = raw
            index += 2
            continue
        }

        if argument.hasPrefix("--for=") {
            let raw = String(argument.dropFirst("--for=".count))
            guard let parsed = DurationParser.parseSeconds(raw) else {
                return fail("Invalid duration '\(raw)' (examples: 30m, 2h)")
            }
            autoLockSeconds = parsed
            autoLockLabel = raw
            index += 1
            continue
        }

        return fail("Usage: macchill unlock [--for <duration>]")
    }

    guard let locked = ScreenLock.isLocked() else {
        return fail("Cannot determine the current lock state")
    }

    if !locked {
        ScreenLock.cancelScheduledAutoLock()
        guard let seconds = autoLockSeconds else {
            print("Screen already unlocked")
            return 0
        }
        guard ScreenLock.scheduleAutoLock(seconds: seconds) else {
            return fail("Screen already unlocked, but auto-lock could not be scheduled")
        }
        let label = autoLockLabel ?? "\(Int(ceil(seconds)))s"
        print("Screen already unlocked; auto-lock scheduled in \(label)")
        return 0
    }

    guard let password = readPasswordFromStdin() else {
        return fail("Password required on stdin")
    }

    switch ScreenLock.unlock(password: password) {
    case .unlocked:
        ScreenLock.cancelScheduledAutoLock()
        if let seconds = autoLockSeconds {
            guard ScreenLock.scheduleAutoLock(seconds: seconds) else {
                return fail("Screen unlocked, but auto-lock could not be scheduled")
            }
            let label = autoLockLabel ?? "\(Int(ceil(seconds)))s"
            print("Screen unlocked; auto-lock scheduled in \(label)")
            return 0
        }
        print("Screen unlocked")
        return 0
    case .alreadyUnlocked:
        print("Screen already unlocked")
        return 0
    case .cuaDriverUnavailable:
        return fail("CuaDriver not found at \(ScreenLock.cuaDriverPath)")
    case .stateUnavailable:
        return fail("Cannot determine the current lock state")
    case .failed:
        return fail("Unlock failed: the screen is still locked (wrong password or CuaDriver input failed)", code: 2)
    }
}

func handleHotspotPassword(_ args: [String], jsonOutput: Bool) -> Int32 {
    let clear = args.first?.lowercased() == "clear" || args.first?.lowercased() == "--clear"
    let request: IPCRequest
    if clear {
        request = IPCRequest(command: "hotspot", args: ["clear-password"])
    } else {
        guard let password = readPasswordFromStdin() else {
            return fail("Password required on stdin")
        }
        request = IPCRequest(command: "hotspot", args: ["set-password", password])
    }

    do {
        let resp = try sendIPC(request)
        if jsonOutput {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            enc.dateEncodingStrategy = .iso8601
            if let data = try? enc.encode(resp), let str = String(data: data, encoding: .utf8) {
                print(str)
            }
            return resp.ok ? 0 : 1
        }
        if !resp.ok {
            return fail(resp.message)
        }
        print(resp.message)
        return 0
    } catch {
        return fail(error.localizedDescription, code: 2)
    }
}

func handleLock(_ args: [String]) -> Int32 {
    var afterSeconds: TimeInterval?
    var index = 0

    while index < args.count {
        let argument = args[index]
        guard argument == "--after", index + 1 < args.count else {
            return fail("Usage: macchill lock")
        }
        let raw = args[index + 1]
        guard let parsed = DurationParser.parseSeconds(raw) else {
            return fail("Invalid duration '\(raw)'")
        }
        afterSeconds = parsed
        index += 2
    }

    if let delay = afterSeconds {
        Thread.sleep(forTimeInterval: delay)
        ScreenLock.clearOwnScheduledLockFile()
    } else {
        ScreenLock.cancelScheduledAutoLock()
    }

    switch ScreenLock.lock() {
    case .locked:
        print("Screen locked")
        return 0
    case .alreadyLocked:
        print("Screen already locked")
        return 0
    case .cuaDriverUnavailable:
        return fail("CuaDriver not found at \(ScreenLock.cuaDriverPath)")
    case .stateUnavailable:
        return fail("Cannot determine the current lock state")
    case .failed:
        return fail("Lock failed: the screen is still unlocked")
    }
}

var rawArgs = Array(CommandLine.arguments.dropFirst())
let jsonOutput = rawArgs.contains("--json")
rawArgs.removeAll { $0 == "--json" }

guard let cmd = rawArgs.first?.lowercased() else {
    printUsage()
    exit(0)
}
let subArgs = Array(rawArgs.dropFirst())

if cmd == "help" || cmd == "-h" || cmd == "--help" {
    printUsage()
    exit(0)
}

if cmd == "unlock" {
    exit(handleUnlock(subArgs))
}

if cmd == "lock" {
    exit(handleLock(subArgs))
}

if cmd == "hotspot", subArgs.first?.lowercased() == "password" {
    exit(handleHotspotPassword(Array(subArgs.dropFirst()), jsonOutput: jsonOutput))
}

do {
    let resp = try sendIPC(IPCRequest(command: cmd, args: subArgs))
    if jsonOutput {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(resp), let str = String(data: data, encoding: .utf8) {
            print(str)
        }
        exit(resp.ok ? 0 : 1)
    }

    if !resp.ok {
        fputs("Error: \(resp.message)\n", stderr)
        exit(1)
    }

    if let cfg = resp.configJson {
        print(cfg)
    } else if let status = resp.status, (cmd == "status" || (cmd == "hotspot" && subArgs.first == "status")) {
        printStatusHuman(status)
    } else {
        print(resp.message)
        if let apps = resp.apps, !apps.isEmpty {
            for a in apps {
                let hookTag = a.hadStopHook ? " [hook]" : ""
                print("  - \(a.name) (\(a.bundleId))\(hookTag)")
            }
        }
    }
    exit(0)
} catch {
    if jsonOutput {
        let errResp = IPCResponse(ok: false, message: error.localizedDescription)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(errResp), let str = String(data: data, encoding: .utf8) {
            print(str)
        }
    } else {
        fputs("Error: \(error.localizedDescription)\n", stderr)
    }
    exit(2)
}
