#if DEBUG
import Foundation
import OSLog
import RunalystCore

private let logger = Logger(subsystem: "com.runalyzer.Runalyst.watchkitapp", category: "WindTunnelWatch")

/// `#if DEBUG`-only Watch driver that feeds deterministic `WindTunnelPhysicsEngine` ticks
/// directly into the real `TelemetryEngine` -> `AdaptivePacingCore` -> `WatchContextStore` pipeline.
@MainActor
public final class WindTunnelWatchDriver {
    public static let shared = WindTunnelWatchDriver()

    nonisolated private static func configValue(envKey: String, defaultsKey: String) -> String? {
        if let envVal = ProcessInfo.processInfo.environment[envKey]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !envVal.isEmpty {
            return envVal
        }
        if let defVal = UserDefaults.standard.string(forKey: defaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !defVal.isEmpty {
            return defVal
        }
        return nil
    }

    nonisolated public static var isActive: Bool {
        configValue(envKey: "RUNALYST_WIND_TUNNEL_SCENARIO", defaultsKey: "windTunnelScenario") != nil
    }

    private var hasStarted = false

    private init() {}

    public func startIfNeeded() async {
        guard !hasStarted else { return }
        guard let scenarioId = Self.configValue(
            envKey: "RUNALYST_WIND_TUNNEL_SCENARIO",
            defaultsKey: "windTunnelScenario"
        ) else {
            return
        }
        hasStarted = true

        guard let scenario = WindTunnelScenarioCatalog.scenario(id: scenarioId) else {
            logger.error("WindTunnelWatchDriver: unknown scenario '\(scenarioId)'")
            return
        }

        let rawScaleStr = Self.configValue(
            envKey: "RUNALYST_WIND_TUNNEL_TIME_SCALE",
            defaultsKey: "windTunnelTimeScale"
        ) ?? "20.0"
        let rawScale = Double(rawScaleStr) ?? 20.0
        let timeScale = max(1.0, min(60.0, rawScale))
        let seedStr = Self.configValue(
            envKey: "RUNALYST_WIND_TUNNEL_SEED",
            defaultsKey: "windTunnelSeed"
        ) ?? "42"
        let seed = UInt64(seedStr) ?? 42
        let suppressAudio = timeScale > 1.5

        logger.info("WindTunnelWatchDriver: starting scenario=\(scenario.id) speed=\(timeScale)x seed=\(seed)")

        // Reset stale cached Watch context so iPhone's freshly seeded scenario context wins.
        WatchContextStore.shared.clearCachedContextForWindTunnel()
        let syncedContext = await awaitPhoneContext(for: scenario, timeoutSeconds: 12.0)

        let effectiveProfile: AthleteCalibrationProfile = syncedContext?.profile ?? AthleteCalibrationProfile(
            maxHR: scenario.runnerProfile.maxHR,
            restingHR: scenario.runnerProfile.restingHR,
            powerToHRTopQuartile: 1.85,
            isFallback: false
        )

        var intent: PacingSessionIntent
        if let syncedIntent = syncedContext?.intent, syncedIntent.sessionPlan != nil {
            intent = syncedIntent
        } else {
            let today = WatchContextStore.shared.currentDayString()
            let fallbackPlan = buildFallbackSessionPlan(from: scenario)
            let primerSeg = scenario.segments.first(where: { $0.role == .primer })
            intent = PacingSessionIntent(
                targetPaceSecondsPerKm: Int(scenario.runnerProfile.thresholdPaceSecPerKm.rounded()),
                intent: .steady,
                subjectiveDistress: false,
                validForDay: today,
                prescribedDrillTitle: primerSeg?.title ?? scenario.plannedSessionTitle,
                prescribedDrillId: primerSeg?.drillId,
                targetCadenceSPM: Int(scenario.runnerProfile.baseCadenceSPM.rounded()),
                sessionPlan: fallbackPlan
            )
        }

        let location = scenario.environment.pacingLocation
        let watchIntent = scenario.watchIntent
        let useMetric = syncedContext?.useMetricSystem
            ?? (UserDefaults.standard.object(forKey: "useMetricSystem") as? Bool ?? true)

        let engine = TelemetryEngine(
            profile: effectiveProfile,
            intent: intent,
            location: location,
            watchIntent: watchIntent,
            viewModel: PacingViewModel.shared
        )

        PacingViewModel.shared.reset(
            targetPaceSecondsPerKm: intent.targetPaceSecondsPerKm,
            adjustmentsEnabled: intent.intent != .intervals,
            targetCadenceSPM: intent.targetCadenceSPM,
            sessionPlan: intent.sessionPlan
        )
        WorkoutManager.shared.isNavigatingToGauge = true

        let startDate = Date()
        let generated = WindTunnelPhysicsEngine.generate(scenario: scenario, startDate: startDate, seed: seed)

        let initialSnap = await engine.makeInitialTrackSnapshot(
            targetPaceSecondsPerKm: intent.targetPaceSecondsPerKm,
            useMetricSystem: useMetric
        )
        PacingViewModel.shared.setTrackSnapshot(initialSnap)

        let prescribedTitle = intent.prescribedDrillTitle
        var lastPhase: WatchCompanionPhase?
        var lastSegmentTitle: String?
        var lastPublishedSimSecond = -100

        let stepIntervalNs = UInt64((1_000_000_000.0 / timeScale).rounded())

        for tick in generated.ticks {
            let dist = tick.totalDistanceMeters ?? 0.0
            if let result = await engine.ingestWindTunnelTick(
                tick,
                totalDistanceMeters: dist,
                suppressAudioFeedback: suppressAudio
            ) {
                let sec = Int(tick.elapsedSeconds)
                let snapPhase: WatchCompanionPhase = {
                    switch result.display.state {
                    case .calibrating: return .calibrating
                    case .tracking: return .running
                    case .surge: return .surge
                    case .recover: return .recover
                    }
                }()
                let stateChanged = snapPhase != lastPhase
                    || result.segmentTitle != lastSegmentTitle
                    || !result.events.isEmpty
                let shouldBroadcast = stateChanged || (sec - lastPublishedSimSecond >= 30) || sec == 0

                if shouldBroadcast {
                    lastPhase = snapPhase
                    lastSegmentTitle = result.segmentTitle
                    lastPublishedSimSecond = sec
                    let liveSnap = result.display.makeLiveSnapshot(
                        location: location,
                        runIntent: watchIntent,
                        prescribedDrillTitle: prescribedTitle,
                        isPaused: false,
                        isCompleted: false,
                        completedDebrief: nil,
                        useMetricSystem: useMetric,
                        trackSnapshot: result.trackSnapshot,
                        trajectorySummary: result.trajectorySummary,
                        segmentTitle: result.segmentTitle,
                        segmentIndexLabel: result.segmentIndexLabel,
                        segmentRemainingSeconds: result.segmentRemainingSeconds,
                        updatedAtEpochSeconds: Date().timeIntervalSince1970
                    )
                    WatchContextStore.shared.publishLiveSnapshot(liveSnap, forceImmediate: true)
                }
            }
            try? await Task.sleep(nanoseconds: stepIntervalNs)
        }

        // Finalize Watch debrief & completed snapshot
        let debrief = await engine.buildRunDebrief(
            elapsedSeconds: generated.totalDurationSeconds,
            totalDistanceMeters: generated.totalDistanceMeters,
            useMetricSystem: useMetric
        )
        let finalTrack = await engine.finalizeTrackSnapshot(
            elapsedSeconds: generated.totalDurationSeconds,
            totalDistanceMeters: generated.totalDistanceMeters,
            useMetricSystem: useMetric
        )
        let finalTrajectory = await engine.finalizeTrajectorySummary()

        PacingViewModel.shared.setTrackSnapshot(finalTrack)
        PacingViewModel.shared.setTrajectorySummary(finalTrajectory)
        PacingViewModel.shared.setCompletedDebrief(debrief)
        let dayString = WatchContextStore.shared.currentDayString()
        WatchContextStore.shared.markCompletedToday(
            dayString: dayString,
            summary: "\(debrief.distanceFormatted) • \(debrief.elapsedFormatted)"
        )

        let completedDisplay = PacingViewModel.shared.displayState
        let completedSnapshot = completedDisplay.makeLiveSnapshot(
            location: location,
            runIntent: watchIntent,
            prescribedDrillTitle: prescribedTitle,
            isPaused: false,
            isCompleted: true,
            completedDebrief: debrief,
            useMetricSystem: useMetric,
            trackSnapshot: finalTrack,
            trajectorySummary: finalTrajectory,
            segmentTitle: nil,
            segmentIndexLabel: nil,
            segmentRemainingSeconds: nil,
            updatedAtEpochSeconds: Date().timeIntervalSince1970
        )
        WatchContextStore.shared.publishLiveSnapshot(completedSnapshot, forceImmediate: true)

        let endDate = startDate.addingTimeInterval(generated.totalDurationSeconds)
        let dto = WindTunnelCompletedWorkoutDTO(
            scenarioId: scenario.id,
            seed: seed,
            startDateEpoch: startDate.timeIntervalSince1970,
            endDateEpoch: endDate.timeIntervalSince1970,
            totalDistanceMeters: generated.totalDistanceMeters,
            totalDurationSeconds: generated.totalDurationSeconds,
            isIndoor: generated.isIndoor,
            hasFootpod: generated.hasFootpod,
            primerSegmentEndOffsetSeconds: generated.primerSegmentEndOffsetSeconds,
            primerDrillId: generated.primerDrillId,
            primerTargetCadence: generated.primerTargetCadence,
            buckets: generated.buckets
        )
        WatchContextStore.shared.transferWindTunnelCompletedWorkout(dto)
        logger.info("WindTunnelWatchDriver: completed scenario=\(scenario.id) dist=\(Int(generated.totalDistanceMeters))m")
    }

    private func awaitPhoneContext(
        for scenario: WindTunnelScenario,
        timeoutSeconds: TimeInterval
    ) async -> WatchPacingContext? {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        let needsPrimer = scenario.segments.contains(where: { $0.role == .primer })
        WatchContextStore.shared.requestLatestContextIfNeeded()
        while Date() < deadline {
            if let ctx = WatchContextStore.shared.cachedContext,
               !ctx.profile.isFallback,
               ctx.isIndoorPreferred == scenario.environment.isIndoor {
                let hasPrimer = ctx.intent.sessionPlan?.segments.contains(where: { $0.role == .primer }) ?? false
                if !needsPrimer || hasPrimer {
                    return ctx
                }
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
            WatchContextStore.shared.requestLatestContextIfNeeded()
        }
        return WatchContextStore.shared.cachedContext
    }

    private func buildFallbackSessionPlan(from scenario: WindTunnelScenario) -> SessionPlan {
        var segments: [PrescribedSegment] = []
        if let primerSpec = scenario.segments.first(where: { $0.role == .primer }) {
            let primerDur = Int(scenario.segments.filter { $0.role == .primer }.reduce(0.0) { $0 + $1.durationSeconds }.rounded())
            segments.append(
                PrescribedSegment(
                    id: "wt_primer",
                    title: primerSpec.title,
                    role: .primer,
                    drillId: primerSpec.drillId,
                    durationSeconds: primerDur,
                    targetCadenceSPM: Int(scenario.runnerProfile.baseCadenceSPM.rounded())
                )
            )
        }
        let mainSpecs = scenario.segments.filter { $0.role == .mainRun }
        if let mainFirst = mainSpecs.first {
            let mainDur = Int(mainSpecs.reduce(0.0) { $0 + $1.durationSeconds }.rounded())
            segments.append(
                PrescribedSegment(
                    id: "wt_main",
                    title: scenario.plannedSessionTitle,
                    role: .mainRun,
                    drillId: mainFirst.drillId,
                    durationSeconds: mainDur,
                    targetCadenceSPM: Int(mainFirst.targetCadenceSPM.rounded())
                )
            )
        }
        return SessionPlan(segments: segments)
    }
}
#endif
