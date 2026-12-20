import Foundation
import IOKit.pwr_mgt
import MacChillCore

final class PowerManager {
    private var assertionID: IOPMAssertionID = 0
    private(set) var holdingAssertion = false

    private(set) var batteryPaused = false
    private(set) var thermalGuardActive = false
    private var highThermalSince: Date?

    private(set) var pausedUntil: Date?
    private var lastAppliedDisableSleep: Bool?
    private var lastAppliedLowPowerMode: Bool?
    private(set) var lastObservedSleepDisabled: Bool?

    func pause(seconds: TimeInterval) {
        pausedUntil = Date().addingTimeInterval(seconds)
        Logger.shared.info("Awake paused for \(Int(seconds))s")
    }

    func clearPause() {
        pausedUntil = nil
    }

    func tick(config: MacChillConfig, battery: BatterySnapshot, thermal: ThermalLevel) {
        let now = Date()
        if let until = pausedUntil, now >= until {
            pausedUntil = nil
            Logger.shared.info("Awake pause expired; resuming")
        }

        // 1. Battery floor with hysteresis
        if battery.onBattery && battery.percent < config.awake.pauseBelowBatteryPercent {
            if !batteryPaused {
                batteryPaused = true
                Logger.shared.warn("Battery at \(battery.percent)% (< \(config.awake.pauseBelowBatteryPercent)%): pausing keep-awake")
                SystemProbes.sendNotification(
                    title: "MacChill",
                    body: "Batteria al \(battery.percent)%: keep-awake sospeso per sicurezza."
                )
            }
        } else if batteryPaused {
            let recovered = !battery.onBattery || battery.percent >= config.awake.resumeAboveBatteryPercent
            if recovered {
                batteryPaused = false
                Logger.shared.info("Battery recovered (\(battery.percent)%, onBattery=\(battery.onBattery)): resuming keep-awake")
            }
        }

        // 2. Thermal guard
        if config.awake.thermalSafety.enabled {
            if thermal.severity >= config.awake.thermalSafety.minLevel.severity {
                if highThermalSince == nil {
                    highThermalSince = now
                }
                let sustained = now.timeIntervalSince(highThermalSince ?? now)
                if sustained >= TimeInterval(config.awake.thermalSafety.sustainSeconds) && !thermalGuardActive {
                    thermalGuardActive = true
                    Logger.shared.warn("Thermal state \(thermal.rawValue) sustained for \(Int(sustained))s: activating thermal guard")
                    SystemProbes.sendNotification(
                        title: "MacChill Thermal Safety",
                        body: "Temperatura elevata (\(thermal.rawValue)): keep-awake sospeso."
                    )
                }
            } else {
                highThermalSince = nil
                if thermalGuardActive {
                    thermalGuardActive = false
                    Logger.shared.info("Thermal state returned to \(thermal.rawValue): clearing thermal guard")
                }
            }
        } else {
            highThermalSince = nil
            thermalGuardActive = false
        }

        lastObservedSleepDisabled = SystemProbes.readSleepDisabled()

        // If running in shadow mode (managePower == false), never touch system power state.
        guard config.managePower else {
            if holdingAssertion {
                releaseAssertion()
            }
            return
        }

        let shouldBeAwake = config.awake.enabled
            && pausedUntil == nil
            && !batteryPaused
            && !thermalGuardActive

        // 3. User-space IOPMAssertion (PreventUserIdleSystemSleep, display still sleeps)
        if shouldBeAwake {
            acquireAssertionIfNeeded()
        } else {
            releaseAssertion()
        }

        // 4. Closed-lid disablesleep via privileged helper (self-healing against external resets)
        let wantDisableSleep = shouldBeAwake && config.awake.closedLidEnabled
        if lastAppliedDisableSleep != wantDisableSleep || lastObservedSleepDisabled != wantDisableSleep {
            applyDisableSleep(wantDisableSleep)
        }

        // 5. Optional Low Power Mode on battery
        if config.awake.lowPowerModeOnBattery {
            let wantLpm = true
            if lastAppliedLowPowerMode != wantLpm {
                applyBatteryLowPowerMode(wantLpm)
            }
        }
    }

    func shutdown(managePower: Bool) {
        releaseAssertion()
        if managePower && lastAppliedDisableSleep == true {
            applyDisableSleep(false)
        }
    }

    private func acquireAssertionIfNeeded() {
        guard !holdingAssertion else { return }
        var id: IOPMAssertionID = 0
        let reason = "MacChill keeping Mac reachable for SSH" as CFString
        let rc = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason,
            &id
        )
        if rc == kIOReturnSuccess {
            assertionID = id
            holdingAssertion = true
            Logger.shared.info("Acquired PreventUserIdleSystemSleep assertion (id=\(id))")
        } else {
            Logger.shared.error("Failed to acquire IOPMAssertion (code=\(rc))")
        }
    }

    private func releaseAssertion() {
        guard holdingAssertion else { return }
        let rc = IOPMAssertionRelease(assertionID)
        holdingAssertion = false
        assertionID = 0
        Logger.shared.info("Released PreventUserIdleSystemSleep assertion (rc=\(rc))")
    }

    private func applyDisableSleep(_ enable: Bool) {
        guard SystemProbes.isPrivilegedHelperInstalled() else {
            Logger.shared.warn("Privileged helper \(MacChillPaths.powerHelperPath) not installed; cannot set disablesleep=\(enable ? "on" : "off")")
            return
        }
        let arg = enable ? "on" : "off"
        let res = SystemProbes.runCommand(
            "/usr/bin/sudo",
            args: ["-n", MacChillPaths.powerHelperPath, "disablesleep", arg],
            timeoutSeconds: 5
        )
        if res.exitCode == 0 {
            lastAppliedDisableSleep = enable
            lastObservedSleepDisabled = enable
            Logger.shared.info("Set disablesleep=\(arg) via macchill-power")
        } else {
            Logger.shared.error("macchill-power disablesleep \(arg) failed (exit \(res.exitCode)): \(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
    }

    private func applyBatteryLowPowerMode(_ enable: Bool) {
        guard SystemProbes.isPrivilegedHelperInstalled() else { return }
        let arg = enable ? "on" : "off"
        let res = SystemProbes.runCommand(
            "/usr/bin/sudo",
            args: ["-n", MacChillPaths.powerHelperPath, "lowpowermode", arg],
            timeoutSeconds: 5
        )
        if res.exitCode == 0 {
            lastAppliedLowPowerMode = enable
            Logger.shared.info("Set battery lowpowermode=\(arg) via macchill-power")
        }
    }
}
