import CoreAudio
import CoreGraphics
import Darwin
import Foundation
import IOKit
import IOKit.ps
import MacChillCore

struct BatterySnapshot: Sendable {
    let percent: Int
    let onBattery: Bool
    let charging: Bool
}

struct CommandResult: Sendable {
    let exitCode: Int32
    let stdout: String
    let stderr: String
}

enum SystemProbes {
    static func readBattery() -> BatterySnapshot {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else {
            return BatterySnapshot(percent: 100, onBattery: false, charging: false)
        }

        for src in sources {
            guard let desc = IOPSGetPowerSourceDescription(blob, src)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            guard let type = desc[kIOPSTypeKey as String] as? String,
                  type == kIOPSInternalBatteryType as String
            else {
                continue
            }
            let current = desc[kIOPSCurrentCapacityKey as String] as? Int ?? 100
            let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int ?? 100
            let pct = maxCap > 0 ? Int((Double(current) / Double(maxCap) * 100.0).rounded()) : current
            let powerState = desc[kIOPSPowerSourceStateKey as String] as? String ?? ""
            let onBattery = (powerState == kIOPSBatteryPowerValue as String)
            let isCharging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
            return BatterySnapshot(percent: pct, onBattery: onBattery, charging: isCharging)
        }

        return BatterySnapshot(percent: 100, onBattery: false, charging: false)
    }

    static func readHidIdleSeconds() -> Int {
        let matching = IOServiceMatching("IOHIDSystem")
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return 0 }
        defer { IOObjectRelease(service) }

        guard let prop = IORegistryEntryCreateCFProperty(
            service,
            "HIDIdleTime" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() else {
            return 0
        }

        if let num = prop as? NSNumber {
            return Int(num.uint64Value / 1_000_000_000)
        }
        if let data = prop as? Data, data.count >= MemoryLayout<UInt64>.size {
            let ns = data.withUnsafeBytes { $0.load(as: UInt64.self) }
            return Int(ns / 1_000_000_000)
        }
        return 0
    }

    static func readThermalLevel() -> ThermalLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .nominal
        }
    }

    static func isDisplayAsleep() -> Bool {
        CGDisplayIsAsleep(CGMainDisplayID()) != 0
    }

    static func readSleepDisabled() -> Bool? {
        let res = runCommand("/usr/bin/pmset", args: ["-g"], timeoutSeconds: 3)
        guard res.exitCode == 0 else { return nil }
        for line in res.stdout.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("SleepDisabled") {
                let parts = trimmed.split(whereSeparator: { $0.isWhitespace })
                if let last = parts.last {
                    return last == "1"
                }
            }
        }
        return nil
    }

    static func readInterfaceIPv4(_ interfaceName: String) -> String? {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else { return nil }
        defer { freeifaddrs(ifaddrPtr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let ifa = current.pointee
            let name = String(cString: ifa.ifa_name)
            if name == interfaceName,
               let addr = ifa.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let rc = getnameinfo(
                    addr,
                    socklen_t(addr.pointee.sa_len),
                    &host,
                    socklen_t(host.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                )
                if rc == 0 {
                    let ip = host.withUnsafeBufferPointer { buf -> String in
                        let bytes = buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
                        return String(decoding: bytes, as: UTF8.self)
                    }
                    if !ip.hasPrefix("169.254.") && !ip.isEmpty {
                        return ip
                    }
                }
            }
            ptr = ifa.ifa_next
        }
        return nil
    }

    static func readSshSessionCount() -> Int {
        // Count per-user sshd-session / sshd child processes (excluding root privilege-separation monitors).
        let res = runCommand("/bin/ps", args: ["-axo", "user=,comm="], timeoutSeconds: 5)
        guard res.exitCode == 0 else { return 0 }
        var count = 0
        for line in res.stdout.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let parts = trimmed.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
            guard parts.count == 2 else { continue }
            let user = String(parts[0])
            let comm = String(parts[1])
            if user != "root" && (comm.contains("sshd-session") || comm.hasPrefix("sshd:")) {
                count += 1
            }
        }
        return count
    }

    static func isAudioDeviceRunning(_ selector: AudioObjectPropertySelector) -> Bool {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            0,
            nil,
            &size,
            &deviceID
        )
        guard status == noErr, deviceID != kAudioObjectUnknown else { return false }

        var running: UInt32 = 0
        var runSize = UInt32(MemoryLayout<UInt32>.size)
        var runAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let runStatus = AudioObjectGetPropertyData(deviceID, &runAddr, 0, nil, &runSize, &running)
        return runStatus == noErr && running != 0
    }

    static func isMediaActive() -> Bool {
        isAudioDeviceRunning(kAudioHardwarePropertyDefaultOutputDevice)
            || isAudioDeviceRunning(kAudioHardwarePropertyDefaultInputDevice)
    }

    static func isPrivilegedHelperInstalled() -> Bool {
        FileManager.default.isExecutableFile(atPath: MacChillPaths.powerHelperPath)
    }

    @discardableResult
    static func runCommand(
        _ executable: String,
        args: [String],
        timeoutSeconds: TimeInterval = 15,
        stdinData: Data? = nil
    ) -> CommandResult {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        let inPipe: Pipe?
        if stdinData != nil {
            let pipe = Pipe()
            proc.standardInput = pipe
            inPipe = pipe
        } else {
            proc.standardInput = FileHandle.nullDevice
            inPipe = nil
        }

        do {
            try proc.run()
        } catch {
            return CommandResult(exitCode: 127, stdout: "", stderr: error.localizedDescription)
        }

        if let stdinData, let pipe = inPipe {
            try? pipe.fileHandleForWriting.write(contentsOf: stdinData)
        }
        try? inPipe?.fileHandleForWriting.close()

        // Drain stdout and stderr concurrently to avoid pipe-buffer deadlocks on large outputs (e.g. `ps`).
        let group = DispatchGroup()
        final class DataBox: @unchecked Sendable { var data = Data() }
        let outBox = DataBox()
        let errBox = DataBox()

        group.enter()
        DispatchQueue.global(qos: .utility).async {
            outBox.data = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        let sem = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in sem.signal() }

        if sem.wait(timeout: .now() + timeoutSeconds) == .timedOut {
            proc.terminate()
            _ = sem.wait(timeout: .now() + 2)
            _ = group.wait(timeout: .now() + 1)
            return CommandResult(exitCode: 124, stdout: "", stderr: "Timed out after \(Int(timeoutSeconds))s")
        }

        _ = group.wait(timeout: .now() + 2)
        let outStr = String(data: outBox.data, encoding: .utf8) ?? ""
        let errStr = String(data: errBox.data, encoding: .utf8) ?? ""
        return CommandResult(exitCode: proc.terminationStatus, stdout: outStr, stderr: errStr)
    }

    static func sendNotification(title: String, body: String) {
        let escapedTitle = title.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let escapedBody = body.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "display notification \"\(escapedBody)\" with title \"\(escapedTitle)\""
        _ = runCommand("/usr/bin/osascript", args: ["-e", script], timeoutSeconds: 4)
    }
}
