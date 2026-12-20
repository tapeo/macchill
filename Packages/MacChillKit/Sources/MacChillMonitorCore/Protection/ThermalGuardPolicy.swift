import Foundation

public struct ThermalGuardPolicy {
    public static let presentAdvisoryInterval: TimeInterval = 900

    public init() {}

    public func decide(input: GuardInput, state: GuardState) -> GuardResult {
        var next = state
        var actions: [GuardAction] = []
        let settings = input.settings
        let threshold = settings.triggerTemperatureCelsius
        let temperature = input.temperatureCelsius

        let levelHot = input.thermal >= settings.triggerLevel
        let temperatureHot: Bool
        let temperatureCool: Bool
        if let threshold, let temperature {
            temperatureHot = temperature >= threshold
            temperatureCool = temperature < threshold - ProtectionSettings.temperatureHysteresisCelsius
        } else {
            temperatureHot = false
            temperatureCool = true
        }
        let isCool = !levelHot && temperatureCool

        if levelHot {
            if next.hotSince == nil {
                next.hotSince = input.now
            }
        } else {
            next.hotSince = nil
        }

        if temperatureHot {
            if next.temperatureHotSince == nil {
                next.temperatureHotSince = input.now
            }
        } else {
            next.temperatureHotSince = nil
        }

        if isCool {
            if next.coolSince == nil {
                next.coolSince = input.now
            }
        } else {
            next.coolSince = nil
        }

        if !settings.isEnabled || settings.isPaused(at: input.now) {
            if !next.suspended.isEmpty {
                actions.append(.resume(groupIDs: next.suspended.map(\.groupID)))
                next.suspended = []
            }
            next.hotSince = nil
            next.temperatureHotSince = nil
            return GuardResult(state: next, actions: actions)
        }

        if !next.suspended.isEmpty {
            actions.append(contentsOf: resumeIfCool(input: input, state: &next, isCool: isCool))
        }

        guard levelHot || temperatureHot else {
            return GuardResult(state: next, actions: actions)
        }

        if input.presence == .absent {
            let temperatureSustained: Bool
            if let since = next.temperatureHotSince, input.now.timeIntervalSince(since) >= settings.sustainSeconds {
                temperatureSustained = true
            } else {
                temperatureSustained = false
            }
            let levelSustained: Bool
            if let since = next.hotSince, input.now.timeIntervalSince(since) >= settings.sustainSeconds {
                levelSustained = true
            } else {
                levelSustained = false
            }

            if temperatureSustained {
                let candidates = allApps(in: input, excluding: next.suspended.map(\.groupID))
                if candidates.isEmpty {
                    actions.append(.notice(.noCulprit(
                        charging: input.power.isCharging,
                        batteryCelsius: input.power.batteryTemperatureCelsius
                    )))
                    return GuardResult(state: next, actions: actions)
                }
                if canStartRoundTiming(state: next, now: input.now, settings: settings) {
                    let suspended = candidates.map {
                        SuspendedGroup(
                            groupID: $0.id,
                            displayName: $0.displayName,
                            cpuPercentAtSuspension: $0.cpuPercent,
                            suspendedAt: input.now
                        )
                    }
                    next.suspended.append(contentsOf: suspended)
                    next.lastRoundAt = input.now
                    next.interventionCount += 1
                    actions.append(.suspend(groupIDs: candidates.map(\.id)))
                    actions.append(.notice(.suspended(groups: suspended)))
                }
            } else if levelSustained {
                let culprits = culprits(in: input, excluding: next.suspended.map(\.groupID))
                if culprits.isEmpty {
                    actions.append(.notice(.noCulprit(
                        charging: input.power.isCharging,
                        batteryCelsius: input.power.batteryTemperatureCelsius
                    )))
                    return GuardResult(state: next, actions: actions)
                }
                if canStartRound(state: next, now: input.now, settings: settings) {
                    let selected = Array(culprits.prefix(settings.maxGroupsPerRound))
                    let suspended = selected.map {
                        SuspendedGroup(
                            groupID: $0.id,
                            displayName: $0.displayName,
                            cpuPercentAtSuspension: $0.cpuPercent,
                            suspendedAt: input.now
                        )
                    }
                    next.suspended.append(contentsOf: suspended)
                    next.lastRoundAt = input.now
                    next.interventionCount += 1
                    actions.append(.suspend(groupIDs: selected.map(\.id)))
                    actions.append(.notice(.suspended(groups: suspended)))
                }
            }
        } else {
            actions.append(.notice(.presentAdvisory))
        }

        return GuardResult(state: next, actions: actions)
    }

    private func resumeIfCool(input: GuardInput, state: inout GuardState, isCool: Bool) -> [GuardAction] {
        guard isCool else {
            return []
        }
        guard let coolSince = state.coolSince else {
            return []
        }
        let settings = input.settings
        guard input.now.timeIntervalSince(coolSince) >= settings.resumeAfterCoolSeconds else {
            return []
        }
        guard !state.suspended.isEmpty else {
            return []
        }
        if let lastResume = state.lastResumeAt,
           input.now.timeIntervalSince(lastResume) < settings.resumeIntervalSeconds {
            return []
        }
        let lightest = state.suspended.min { $0.cpuPercentAtSuspension < $1.cpuPercentAtSuspension }
        guard let lightest else {
            return []
        }
        state.suspended.removeAll { $0.groupID == lightest.groupID }
        state.lastResumeAt = input.now
        state.blockedUntil = input.now.addingTimeInterval(settings.cooldownAfterResumeSeconds)
        return [.resume(groupIDs: [lightest.groupID])]
    }

    private func canStartRound(state: GuardState, now: Date, settings: ProtectionSettings) -> Bool {
        if state.suspended.count >= settings.maxGroupsTotal {
            return false
        }
        return canStartRoundTiming(state: state, now: now, settings: settings)
    }

    private func canStartRoundTiming(state: GuardState, now: Date, settings: ProtectionSettings) -> Bool {
        if let blockedUntil = state.blockedUntil, now < blockedUntil {
            return false
        }
        guard let lastRound = state.lastRoundAt else {
            return true
        }
        return now.timeIntervalSince(lastRound) >= settings.secondRoundAfterSeconds
    }

    private func culprits(in input: GuardInput, excluding suspendedIDs: [String]) -> [ProcessGroup] {
        input.groups
            .filter { group in
                guard group.isApplication else {
                    return false
                }
                if suspendedIDs.contains(group.id) {
                    return false
                }
                if input.settings.neverPause.contains(group.id) {
                    return false
                }
                if group.displayName == "MacChill" || group.id == "dev.corami.macchill.app" {
                    return false
                }
                return group.cpuPercent >= input.settings.culpritCPUThreshold
            }
            .sorted { $0.cpuPercent > $1.cpuPercent }
    }

    private func allApps(in input: GuardInput, excluding suspendedIDs: [String]) -> [ProcessGroup] {
        input.groups
            .filter { group in
                guard group.isApplication, group.isForegroundApp else {
                    return false
                }
                if suspendedIDs.contains(group.id) {
                    return false
                }
                if input.settings.neverPause.contains(group.id) {
                    return false
                }
                if group.displayName == "MacChill" || group.id == "dev.corami.macchill.app" {
                    return false
                }
                return true
            }
            .sorted { $0.cpuPercent > $1.cpuPercent }
    }
}
