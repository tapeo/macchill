import AppKit
import Darwin
import Foundation
import MacChillMonitorCore
import MacChillMonitorSystem
import MacChillCore

final class IdleCleaner {
    private(set) var pausedUntil: Date?
    private(set) var didWarnForCurrentCycle = false
    private(set) var didRunForCurrentCycle = false
    private var lastWakeAt = Date(timeIntervalSince1970: 0)

    private struct FileStamp: Equatable {
        let modified: Date?
        let size: Int64?
    }
    private var lastClosedCache: LastClosedBatch?
    private var lastClosedStamp = FileStamp(modified: nil, size: nil)

    func markWake() {
        lastWakeAt = Date()
        didWarnForCurrentCycle = false
        didRunForCurrentCycle = false
        Logger.shared.info("System wake detected; idle cleaner grace timer reset")
    }

    func pause(seconds: TimeInterval) {
        pausedUntil = Date().addingTimeInterval(seconds)
        Logger.shared.info("Idle cleaner paused for \(Int(seconds))s")
    }

    func resume() {
        pausedUntil = nil
        Logger.shared.info("Idle cleaner resumed")
    }

    func resetCycle() {
        didWarnForCurrentCycle = false
        didRunForCurrentCycle = false
    }

    func runningTargets(config: IdleCleanerConfig, sshActive: Bool) -> [(NSRunningApplication, ClosedAppRecord)] {
        let protectedSet = Set(config.protectedApps)
        let targetSet = Set(config.targetApps)
        let devHeavySet = Set(config.devHeavyApps)

        var matches: [(NSRunningApplication, ClosedAppRecord)] = []
        var seenBundles = Set<String>()

        for app in NSWorkspace.shared.runningApplications {
            guard let bid = app.bundleIdentifier, !bid.isEmpty else { continue }
            guard targetSet.contains(bid), !protectedSet.contains(bid) else { continue }
            if sshActive && config.sshPolicy == .guiOnly && devHeavySet.contains(bid) {
                continue
            }
            if seenBundles.contains(bid) { continue }
            seenBundles.insert(bid)

            let name = app.localizedName ?? bid
            let hasHook = config.serviceStopHooks[bid] != nil
            matches.append((app, ClosedAppRecord(bundleId: bid, name: name, hadStopHook: hasHook)))
        }
        return matches.sorted { $0.1.name.localizedCaseInsensitiveCompare($1.1.name) == .orderedAscending }
    }

    func tick(
        config: IdleCleanerConfig,
        battery: BatterySnapshot,
        hidIdleSeconds: Int,
        sshActive: Bool,
        mediaActive: Bool
    ) {
        let now = Date()
        if let until = pausedUntil, now >= until {
            pausedUntil = nil
            Logger.shared.info("Idle cleaner pause expired; resuming")
        }

        // User came back -> reset cycle flags
        if hidIdleSeconds < 60 {
            if didWarnForCurrentCycle || didRunForCurrentCycle {
                Logger.shared.info("User activity detected (HIDIdleTime=\(hidIdleSeconds)s); resetting idle cycle")
            }
            didWarnForCurrentCycle = false
            didRunForCurrentCycle = false
            return
        }

        guard config.enabled, pausedUntil == nil else { return }
        if config.batteryOnly && !battery.onBattery { return }
        if config.skipIfMediaActive && mediaActive { return }
        if sshActive && config.sshPolicy == .skipAll { return }

        let thresholdSeconds = max(60, config.idleMinutes * 60)
        let sinceWake = Int(now.timeIntervalSince(lastWakeAt))
        let effectiveIdle = min(hidIdleSeconds, sinceWake)

        // Warning phase
        let warnLead = max(0, config.warningMinutesBefore * 60)
        if warnLead > 0
            && !didWarnForCurrentCycle
            && !didRunForCurrentCycle
            && effectiveIdle >= (thresholdSeconds - warnLead)
            && effectiveIdle < thresholdSeconds
        {
            let candidates = runningTargets(config: config, sshActive: sshActive)
            if !candidates.isEmpty && !SystemProbes.isDisplayAsleep() {
                didWarnForCurrentCycle = true
                let names = candidates.prefix(4).map { $0.1.name }.joined(separator: ", ")
                let suffix = candidates.count > 4 ? " +\(candidates.count - 4)" : ""
                let tag = config.dryRun ? " [dry-run]" : ""
                SystemProbes.sendNotification(
                    title: "MacChill\(tag)",
                    body: "Idle su batteria: tra \(config.warningMinutesBefore) min chiudo \(names)\(suffix). Muovi il mouse per annullare."
                )
                Logger.shared.info("Sent pre-idle warning for \(candidates.count) app(s)")
            }
        }

        // Execution phase
        if !didRunForCurrentCycle && effectiveIdle >= thresholdSeconds {
            didRunForCurrentCycle = true
            _ = runCleanup(config: config, sshActive: sshActive, forceDryRun: nil, reason: "idle threshold (\(config.idleMinutes)m)")
        }
    }

    func runCleanup(
        config: IdleCleanerConfig,
        sshActive: Bool,
        forceDryRun: Bool?,
        reason: String
    ) -> [ClosedAppRecord] {
        let isDryRun = forceDryRun ?? config.dryRun
        let matches = runningTargets(config: config, sshActive: sshActive)

        if matches.isEmpty {
            Logger.shared.info("Idle cleanup (\(reason)): no matching target apps running")
            if !isDryRun && config.sleepDisplayOnIdle {
                _ = SystemProbes.runCommand("/usr/bin/pmset", args: ["displaysleepnow"], timeoutSeconds: 4)
            }
            return []
        }

        var closed: [ClosedAppRecord] = []
        for (app, record) in matches {
            if isDryRun {
                Logger.shared.info("[dry-run] Would close \(record.name) (\(record.bundleId))")
                closed.append(record)
                continue
            }

            if let hook = config.serviceStopHooks[record.bundleId], let exec = hook.first {
                let hookArgs = Array(hook.dropFirst())
                Logger.shared.info("Running stop hook for \(record.name): \(hook.joined(separator: " "))")
                let res = SystemProbes.runCommand(exec, args: hookArgs, timeoutSeconds: 20)
                if res.exitCode != 0 {
                    Logger.shared.warn("Stop hook for \(record.name) exited \(res.exitCode): \(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
                }
            }

            // Ensure any SIGSTOP-suspended process (e.g. from thermal protection) is resumed before graceful quit.
            let pid = app.processIdentifier
            if pid > 0 {
                _ = Darwin.kill(pid, SIGCONT)
            }
            if let suspended = try? JSONFileStore.load([SuspendedProcessEntry].self, from: SupportDirectory.url(file: "suspended.json")) {
                for entry in suspended where entry.identity.pid == pid || entry.reason.localizedCaseInsensitiveContains(record.name) {
                    _ = ProcessActions.resume(entry.identity)
                }
            }

            let ok = app.terminate()
            Logger.shared.info("Requested graceful terminate for \(record.name) (\(record.bundleId)) -> accepted=\(ok)")
            closed.append(record)
        }

        let batch = LastClosedBatch(closedAt: Date(), dryRun: isDryRun, apps: closed)
        if !isDryRun {
            saveLastClosed(batch)
            if config.sleepDisplayOnIdle {
                _ = SystemProbes.runCommand("/usr/bin/pmset", args: ["displaysleepnow"], timeoutSeconds: 4)
                Logger.shared.info("Triggered pmset displaysleepnow after idle cleanup")
            }
        }
        return closed
    }

    func loadLastClosed() -> LastClosedBatch? {
        let url = MacChillPaths.lastClosedFile
        let stamp = fileStamp(at: url)
        if stamp == lastClosedStamp, let cached = lastClosedCache {
            return cached
        }
        let batch = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(LastClosedBatch.self, from: $0) }
        lastClosedStamp = stamp
        lastClosedCache = batch
        return batch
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

    private func saveLastClosed(_ batch: LastClosedBatch) {
        try? MacChillPaths.ensureDirectories()
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(batch) {
            try? data.write(to: MacChillPaths.lastClosedFile, options: .atomic)
            lastClosedCache = batch
            lastClosedStamp = fileStamp(at: MacChillPaths.lastClosedFile)
        }
    }
}
