import Foundation
import MacChillCore

func sendIPC(_ request: IPCRequest) throws -> IPCResponse {
    try IPCClient.send(request)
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
    print("  Hotspot      : \(s.hotspotEnabled ? "on" : "off")\(hsTag)  net=\(netText)  ssid=\"\(s.hotspotSsid)\"")
    if let res = s.hotspotLastResult {
        print("  Hotspot Last : \(res)")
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
      macchill resume                                 (resume thermal-suspended apps)
      macchill config reload
      macchill help
    """)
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
