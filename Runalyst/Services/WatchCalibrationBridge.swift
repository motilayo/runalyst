import Foundation
import HealthKit
import Observation
import RunalystCore
import WatchConnectivity
#if canImport(WorkoutKit)
@preconcurrency import WorkoutKit
#endif

enum LaunchWatchResult: Equatable, Sendable {
    case launched
    case failed(String)
}

/// Hollow adapter bridging athlete calibration profiles and training intents to Apple Watch via WatchConnectivity.
///
/// Strictly obeys the Hollow Foundry doctrine: performs zero physiological math or threshold comparisons.
/// All calibration and intent derivation is performed exclusively by `RunalystCore`.
typealias WatchConnectivityManager = WatchCalibrationBridge

@MainActor
@Observable
final class WatchCalibrationBridge: NSObject, WCSessionDelegate {
    static let shared = WatchCalibrationBridge()

    public private(set) var isWatchPaired: Bool = false
    public private(set) var isWatchAppInstalled: Bool = false
    public private(set) var isWatchReachable: Bool = false
    public private(set) var latestWatchSnapshot: WatchLiveRunSnapshot?
    public private(set) var latestCompletedDebrief: WatchRunDebrief?

    @ObservationIgnored private var pendingContext: WatchPacingContext?
    @ObservationIgnored public private(set) var lastPublishedContext: WatchPacingContext?
    @ObservationIgnored private var latestRecentWalkMeters48h: Double?
    @ObservationIgnored private var snapshotStalenessTask: Task<Void, Never>?
    @ObservationIgnored var startWatchAppHandler: @Sendable (HKWorkoutConfiguration, @escaping @Sendable (Bool, (any Error)?) -> Void) -> Void = { configuration, completion in
        HKHealthStore().startWatchApp(with: configuration) { success, error in
            completion(success, error)
        }
    }

    static let didPurgeLegacyWorkoutKitPlansKey = "didPurgeLegacyWorkoutKitPlans"
    static let persistedContextKey = "runalyst_persisted_watch_pacing_context"
    static let persistedTodayCompletedDayKey = "runalyst_persisted_today_completed_day"
    static let persistedTodayCompletedSummaryKey = "runalyst_persisted_today_completed_summary"

    /// One-time cleanup removing any legacy WorkoutKit plans scheduled by prior app versions.
    static func purgeLegacyWorkoutKitPlansIfNeeded(
        userDefaults: UserDefaults = .standard,
        removeAllWorkouts: @escaping @Sendable () async -> Void = {
            #if canImport(WorkoutKit)
            if #available(iOS 17.0, *) {
                await WorkoutScheduler.shared.removeAllWorkouts()
            }
            #endif
        }
    ) async {
        guard !userDefaults.bool(forKey: didPurgeLegacyWorkoutKitPlansKey) else { return }
        await removeAllWorkouts()
        userDefaults.set(true, forKey: didPurgeLegacyWorkoutKitPlansKey)
    }

    override private init() {
        super.init()
        self.lastPublishedContext = restorePersistedContext()
        activateSession()
    }

    /// Restores the last persisted `WatchPacingContext` from `UserDefaults`, if available.
    func restorePersistedContext(from defaults: UserDefaults = .standard) -> WatchPacingContext? {
        guard let data = defaults.data(forKey: Self.persistedContextKey),
              let decoded = try? JSONDecoder().decode(WatchPacingContext.self, from: data) else {
            return nil
        }
        return decoded
    }

    /// Persists the active `WatchPacingContext` JSON so background Watch wakes reply instantaneously with calibrated state.
    func persistContext(_ context: WatchPacingContext, to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(context) {
            defaults.set(data, forKey: Self.persistedContextKey)
        }
        if context.isTodayCompleted {
            defaults.set(context.intent.validForDay, forKey: Self.persistedTodayCompletedDayKey)
            if let label = context.completedSummaryLabel {
                defaults.set(label, forKey: Self.persistedTodayCompletedSummaryKey)
            } else {
                defaults.removeObject(forKey: Self.persistedTodayCompletedSummaryKey)
            }
        }
    }

    /// Clears persisted `WatchPacingContext` cache entries (used when resetting store state).
    func clearPersistedContext(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: Self.persistedContextKey)
        defaults.removeObject(forKey: Self.persistedTodayCompletedDayKey)
        defaults.removeObject(forKey: Self.persistedTodayCompletedSummaryKey)
        self.lastPublishedContext = nil
        self.pendingContext = nil
    }

    /// Builds a calibrated `WatchPacingContext` from persisted `MacroProfile` and cached today-completion state
    /// when in-memory context is empty after a background process wake.
    func hydrateContextFromPersistedState(
        isIndoorPreferred: Bool? = nil,
        now: Date = Date(),
        defaults: UserDefaults = .standard
    ) -> WatchPacingContext {
        let indoorPref = isIndoorPreferred ?? defaults.bool(forKey: "preferredWorkoutIsIndoor")
        let metricPref = defaults.object(forKey: "useMetricSystem") as? Bool
            ?? (Locale.current.measurementSystem == .metric)
        let voicePref = defaults.object(forKey: "watchVoiceCuesEnabled") as? Bool ?? true

        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        let dayString = AthleteCalibrationCore.formatDayString(date: now, calendar: calendar)

        if let restored = restorePersistedContext(from: defaults) {
            let storedDayMatch = defaults.string(forKey: Self.persistedTodayCompletedDayKey) == dayString
            let cachedCompletion = DailyTrainingStateStore.shared.cachedTodayCompletion(for: dayString)
            let isCompletedToday: Bool
            let summaryToday: String?
            if restored.intent.validForDay == dayString {
                isCompletedToday = cachedCompletion?.isCompleted ?? (restored.isTodayCompleted || storedDayMatch)
                summaryToday = cachedCompletion?.summary
                    ?? restored.completedSummaryLabel
                    ?? (storedDayMatch ? defaults.string(forKey: Self.persistedTodayCompletedSummaryKey) : nil)
                let refreshedIntent = PacingSessionIntent(
                    targetPaceSecondsPerKm: restored.intent.targetPaceSecondsPerKm,
                    intent: restored.intent.intent,
                    subjectiveDistress: restored.intent.subjectiveDistress,
                    validForDay: dayString,
                    prescribedDrillTitle: restored.intent.prescribedDrillTitle,
                    prescribedDrillId: restored.intent.prescribedDrillId,
                    targetCadenceSPM: restored.intent.targetCadenceSPM,
                    prescribedDurationMinutes: restored.intent.prescribedDurationMinutes,
                    readinessHint: restored.intent.readinessHint,
                    sessionPlan: restored.intent.sessionPlan
                )
                return WatchPacingContext(
                    schemaVersion: restored.schemaVersion,
                    profile: restored.profile,
                    intent: refreshedIntent,
                    isIndoorPreferred: indoorPref,
                    useMetricSystem: metricPref,
                    watchVoiceCuesEnabled: voicePref,
                    isTodayCompleted: isCompletedToday,
                    completedSummaryLabel: summaryToday
                )
            } else {
                // New calendar day: preserve calibrated AthleteCalibrationProfile rather than reverting to fallback!
                let resolvedCompletion = cachedCompletion?.isCompleted ?? storedDayMatch
                let resolvedSummary = cachedCompletion?.summary
                    ?? (storedDayMatch ? defaults.string(forKey: Self.persistedTodayCompletedSummaryKey) : nil)
                let dayIntent = PacingSessionIntent(
                    targetPaceSecondsPerKm: restored.intent.targetPaceSecondsPerKm,
                    intent: restored.intent.intent,
                    subjectiveDistress: false,
                    validForDay: dayString,
                    readinessHint: restored.intent.readinessHint
                )
                return WatchPacingContext(
                    schemaVersion: WatchPacingContext.currentSchemaVersion,
                    profile: restored.profile,
                    intent: dayIntent,
                    isIndoorPreferred: indoorPref,
                    useMetricSystem: metricPref,
                    watchVoiceCuesEnabled: voicePref,
                    isTodayCompleted: resolvedCompletion,
                    completedSummaryLabel: resolvedSummary
                )
            }
        }

        let rawAge = defaults.integer(forKey: "runnerAge")
        let age: Int? = rawAge > 0 ? rawAge : nil
        let cachedRHR = defaults.array(forKey: "cachedRestingHRSamples") as? [Double] ?? []

        let persistedMacro: MacroProfile? = {
            guard let data = defaults.data(forKey: MacroProfile.storageKey) else { return nil }
            return try? JSONDecoder().decode(MacroProfile.self, from: data)
        }()

        let profile = AthleteCalibrationCore.hydrateFromMacroProfile(
            baselineHR: persistedMacro?.baselineHR,
            restingHRSamples: cachedRHR,
            age: age
        )

        let cachedCompletion = DailyTrainingStateStore.shared.cachedTodayCompletion(for: dayString)
        let storedDayMatch = defaults.string(forKey: Self.persistedTodayCompletedDayKey) == dayString
        let isCompleted = cachedCompletion?.isCompleted ?? storedDayMatch
        let summary = cachedCompletion?.summary
            ?? (storedDayMatch ? defaults.string(forKey: Self.persistedTodayCompletedSummaryKey) : nil)

        let intent = PacingSessionIntent(
            targetPaceSecondsPerKm: persistedMacro?.baselinePace.map { Int($0.rounded()) },
            intent: .steady,
            validForDay: dayString
        )
        return WatchPacingContext(
            schemaVersion: WatchPacingContext.currentSchemaVersion,
            profile: profile,
            intent: intent,
            isIndoorPreferred: indoorPref,
            useMetricSystem: metricPref,
            watchVoiceCuesEnabled: voicePref,
            isTodayCompleted: isCompleted,
            completedSummaryLabel: summary
        )
    }

    private func activateSession() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        refreshSessionState(session)
    }

    private func refreshSessionState(_ session: WCSession) {
        guard WCSession.isSupported() else { return }
        self.isWatchPaired = session.isPaired
        self.isWatchAppInstalled = session.isWatchAppInstalled
        let reachableChanged = self.isWatchReachable != session.isReachable
        self.isWatchReachable = session.isReachable
        if reachableChanged {
            LiveActivityManager.shared.handleReachabilityUpdate(session.isReachable)
        }
    }

    private var defaultMetricPreference: Bool {
        UserDefaults.standard.object(forKey: "useMetricSystem") as? Bool ?? (Locale.current.measurementSystem == .metric)
    }

    private var defaultVoiceCuesPreference: Bool {
        UserDefaults.standard.object(forKey: "watchVoiceCuesEnabled") as? Bool ?? true
    }

    // MARK: - Publishing API

    /// Publishes a pre-built `WatchPacingContext` to the paired Apple Watch.
    func publish(context: WatchPacingContext, forceTransfer: Bool = false) {
        let resolvedContext: WatchPacingContext
        if context.useMetricSystem == nil || context.watchVoiceCuesEnabled == nil {
            resolvedContext = WatchPacingContext(
                schemaVersion: context.schemaVersion,
                profile: context.profile,
                intent: context.intent,
                isIndoorPreferred: context.isIndoorPreferred,
                useMetricSystem: context.useMetricSystem ?? defaultMetricPreference,
                watchVoiceCuesEnabled: context.watchVoiceCuesEnabled ?? defaultVoiceCuesPreference,
                isTodayCompleted: context.isTodayCompleted,
                completedSummaryLabel: context.completedSummaryLabel
            )
        } else {
            resolvedContext = context
        }

        let previousContext = self.lastPublishedContext
        self.lastPublishedContext = resolvedContext
        persistContext(resolvedContext)

        guard WCSession.isSupported() else { return }
        let session = WCSession.default

        refreshSessionState(session)
        self.lastPublishedContext = resolvedContext

        guard session.activationState == .activated else {
            self.pendingContext = resolvedContext
            if session.activationState == .notActivated {
                session.activate()
            }
            return
        }

        // Silent exit if watch is not paired or watch app not installed
        guard session.isPaired, session.isWatchAppInstalled else { return }

        // Skip redundant transfers if unchanged, unless forced or watch is reachable
        if !forceTransfer, let last = previousContext, last == resolvedContext, !isWatchReachable {
            return
        }

        do {
            let data = try JSONEncoder().encode(resolvedContext)
            try? session.updateApplicationContext(["pacingContext": data])
            if isWatchReachable {
                session.sendMessage(["pacingContext": data], replyHandler: nil, errorHandler: nil)
            }
            self.pendingContext = nil
        } catch {
            // Silently handle transport failure with zero user disruption
        }
    }

    /// Sends updated pacing context to Apple Watch, ensuring `isIndoorPreferred`, `useMetricSystem`, and `watchVoiceCuesEnabled` are synchronized immediately.
    func sendPacingContext(isIndoorPreferred: Bool? = nil) {
        let indoorPref = isIndoorPreferred ?? UserDefaults.standard.bool(forKey: "preferredWorkoutIsIndoor")
        let metricPref = defaultMetricPreference
        let voicePref = defaultVoiceCuesPreference

        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        let todayDay = AthleteCalibrationCore.formatDayString(date: Date(), calendar: calendar)

        if let current = lastPublishedContext, current.intent.validForDay == todayDay {
            let cachedCompletion = DailyTrainingStateStore.shared.cachedTodayCompletion(for: todayDay)
            let updated = WatchPacingContext(
                schemaVersion: current.schemaVersion,
                profile: current.profile,
                intent: current.intent,
                isIndoorPreferred: indoorPref,
                useMetricSystem: metricPref,
                watchVoiceCuesEnabled: voicePref,
                isTodayCompleted: cachedCompletion?.isCompleted ?? current.isTodayCompleted,
                completedSummaryLabel: cachedCompletion?.summary ?? current.completedSummaryLabel
            )
            publish(context: updated)
        } else {
            let hydrated = hydrateContextFromPersistedState(isIndoorPreferred: indoorPref)
            publish(context: hydrated)
        }
    }

    /// Derives athlete calibration profile and session intent via `AthleteCalibrationCore` and publishes to Apple Watch.
    func publishContext(
        runs: [RunRecord],
        restingHRSamples: [Double] = [],
        age: Int? = nil,
        spec: PlannedSessionSpec? = nil,
        subjectiveDistress: Bool = false,
        now: Date = Date(),
        targetPaceSecondsPerKm: Int? = nil,
        isIndoorPreferred: Bool? = nil,
        readinessHint: WatchReadinessHint? = nil,
        dailyState: DailyTrainingState? = nil,
        forceTransfer: Bool = false
    ) {
        let cachedAge = UserDefaults.standard.integer(forKey: "runnerAge")
        let effectiveAge = age ?? (cachedAge > 0 ? cachedAge : nil)
        let cachedRHR = UserDefaults.standard.array(forKey: "cachedRestingHRSamples") as? [Double] ?? []
        let effectiveRestingHR = restingHRSamples.isEmpty ? cachedRHR : restingHRSamples

        let buckets: [TelemetryBucket] = runs.flatMap { run -> [TelemetryBucket] in
            let sub = run.subRunCalibrationBuckets()
            if !sub.isEmpty {
                return sub
            }
            return [
                TelemetryBucket(
                    timestamp: run.date,
                    durationSeconds: run.duration,
                    distanceMeters: run.totalDistanceMeters,
                    paceSecondsPerKm: run.workingAvgPace > 0 ? run.workingAvgPace : run.rawAvgPace,
                    cadenceSPM: run.workingAvgCadence > 0 ? run.workingAvgCadence : run.rawAvgCadence,
                    heartRateBPM: run.workingAvgHeartRate > 0 ? run.workingAvgHeartRate : run.rawAvgHeartRate,
                    groundContactTimeMs: nil,
                    verticalOscillationCm: run.workingAvgVerticalOscillation ?? run.rawAvgVerticalOscillation,
                    strideLengthMeters: run.workingAvgStrideLength ?? run.rawAvgStrideLength,
                    elevationGainMeters: nil,
                    powerWatts: nil
                )
            ]
        }

        let profile = AthleteCalibrationCore.makeProfile(
            buckets: buckets,
            restingHRSamples: effectiveRestingHR,
            age: effectiveAge,
            windowEnd: now
        )

        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        let dayString = AthleteCalibrationCore.formatDayString(date: now, calendar: calendar)

        let userHeight: Double = {
            let stored = UserDefaults.standard.double(forKey: "userHeightCm")
            return stored > 0 ? stored : 175.0
        }()

        let subjectiveOverrideToday = UserDefaults.standard.bool(forKey: "subjectiveFatigueOverrideToday")
        let effectiveInputDistress = subjectiveDistress || subjectiveOverrideToday

        let resolvedSynthesis: (state: DailyTrainingState, effectiveDistress: Bool)? = {
            if let dailyState {
                let effective = effectiveInputDistress
                    || SessionSynthesisEngine.hasRecentSubjectiveFeedback(runRecords: runs, now: now)
                return (dailyState, effective)
            }
            guard spec == nil else {
                return nil
            }
            return SessionSynthesisEngine.synthesizeDailyStateForWatch(
                runRecords: runs,
                subjectiveDistress: effectiveInputDistress,
                now: now
            )
        }()
        let effectiveDistress = resolvedSynthesis?.effectiveDistress ?? effectiveInputDistress

        let resolvedReadinessHint: WatchReadinessHint = {
            if let hint = readinessHint {
                if hint.recentWalkMeters48h == nil, let cachedWalk = latestRecentWalkMeters48h {
                    return WatchReadinessHint(
                        daysSinceLastRun: hint.daysSinceLastRun,
                        recentWalkMeters48h: cachedWalk,
                        hadRecentCadenceFade: hint.hadRecentCadenceFade,
                        hadRecentBounce: hint.hadRecentBounce,
                        calibratedCadenceFloorSPM: hint.calibratedCadenceFloorSPM,
                        isClearedForQuality: hint.isClearedForQuality
                    )
                }
                return hint
            }
            return SessionSynthesisEngine.buildWatchReadinessHint(
                runRecords: runs,
                userHeightCm: userHeight,
                recentWalkMeters48h: latestRecentWalkMeters48h,
                subjectiveDistress: effectiveDistress,
                now: now
            )
        }()

        let indoorPref = isIndoorPreferred ?? UserDefaults.standard.bool(forKey: "preferredWorkoutIsIndoor")
        let location: PacingLocation = indoorPref ? .indoor : .outdoor
        let isTodayCompleted = (resolvedSynthesis?.state.isTodayCompleted == true)
        let completedSummaryLabel: String? = {
            guard isTodayCompleted,
                  case .completedToday(let completedRun, _) = resolvedSynthesis?.state else {
                return nil
            }
            let dist = completedRun.distanceFormatted.trimmingCharacters(in: .whitespacesAndNewlines)
            let type = completedRun.workoutType.trimmingCharacters(in: .whitespacesAndNewlines)
            if !dist.isEmpty && !type.isEmpty {
                return "\(dist) • \(type)"
            }
            if !dist.isEmpty {
                return dist
            }
            return type.isEmpty ? nil : type
        }()

        let todaySession = resolvedSynthesis?.state.todaySession
        let effectiveSpec: PlannedSessionSpec? = isTodayCompleted
            ? nil
            : (spec ?? todaySession?.toPlannedSessionSpec())
        let resolvedSessionPlan: SessionPlan? = todaySession.flatMap { session in
            SessionSynthesisEngine.makeSessionPlan(
                for: session,
                profile: profile,
                readinessHint: resolvedReadinessHint,
                subjectiveDistress: effectiveDistress,
                location: location
            )
        }
        let isPrimerCompleted = (todaySession?.completedPrimerRun != nil)
        let primerDurationMinutes: Int? = todaySession.map { session in
            session.isTrimmed
                ? session.primerDrillId.defaultDuration.rawValue
                : DrillScheduleCore.canonicalTemplateMinutes(forRawMinutes: session.primerDurationMinutes)
        }
        let mainRunDurationMinutes = todaySession?.mainRunDurationMinutes
        let resolvedReadinessState = todaySession?.resolvedReadinessState.rawValue

        let intent = AthleteCalibrationCore.makeIntent(
            spec: effectiveSpec,
            subjectiveDistress: effectiveDistress,
            day: dayString,
            targetPaceSecondsPerKm: targetPaceSecondsPerKm,
            readinessHint: resolvedReadinessHint,
            profile: profile,
            readinessState: resolvedReadinessState,
            isPrimerCompleted: isPrimerCompleted,
            primerDurationMinutes: primerDurationMinutes,
            mainRunDurationMinutes: mainRunDurationMinutes,
            sessionPlan: resolvedSessionPlan,
            location: location
        )

        let context = WatchPacingContext(
            schemaVersion: WatchPacingContext.currentSchemaVersion,
            profile: profile,
            intent: intent,
            isIndoorPreferred: indoorPref,
            useMetricSystem: defaultMetricPreference,
            watchVoiceCuesEnabled: defaultVoiceCuesPreference,
            isTodayCompleted: isTodayCompleted,
            completedSummaryLabel: completedSummaryLabel
        )

        publish(context: context, forceTransfer: forceTransfer)

        // When async context allows, query 48h walking distance read-only from HealthKitManager and update
        if resolvedReadinessHint.recentWalkMeters48h == nil {
            Task { @MainActor [weak self] in
                guard let self else { return }
                let walkMeters = await HealthKitManager.shared.fetchRecentWalkingDistanceMeters(windowHours: 48)
                guard walkMeters > 0 else { return }
                self.latestRecentWalkMeters48h = walkMeters
                self.updateRecentWalkingMeters(walkMeters)
            }
        }
        Task { await self.refreshHealthKitCalibrationStatsIfNeeded() }
    }

    /// Asynchronously derives athlete calibration and session intent, fetching 48-hour walking load before publishing to Apple Watch.
    func publishContextWithWalkingLoad(
        runs: [RunRecord],
        restingHRSamples: [Double] = [],
        age: Int? = nil,
        spec: PlannedSessionSpec? = nil,
        subjectiveDistress: Bool = false,
        now: Date = Date(),
        targetPaceSecondsPerKm: Int? = nil,
        isIndoorPreferred: Bool? = nil,
        readinessHint: WatchReadinessHint? = nil,
        dailyState: DailyTrainingState? = nil
    ) async {
        let walkMeters: Double? = if let existing = readinessHint?.recentWalkMeters48h {
            existing
        } else {
            await {
                let meters = await HealthKitManager.shared.fetchRecentWalkingDistanceMeters(windowHours: 48)
                return meters > 0 ? meters : nil
            }()
        }
        if let walkMeters {
            self.latestRecentWalkMeters48h = walkMeters
        }
        let userHeight: Double = {
            let stored = UserDefaults.standard.double(forKey: "userHeightCm")
            return stored > 0 ? stored : 175.0
        }()
        let hintToPublish = readinessHint.map { hint in
            WatchReadinessHint(
                daysSinceLastRun: hint.daysSinceLastRun,
                recentWalkMeters48h: walkMeters ?? hint.recentWalkMeters48h,
                hadRecentCadenceFade: hint.hadRecentCadenceFade,
                hadRecentBounce: hint.hadRecentBounce,
                calibratedCadenceFloorSPM: hint.calibratedCadenceFloorSPM,
                isClearedForQuality: hint.isClearedForQuality
            )
        } ?? SessionSynthesisEngine.buildWatchReadinessHint(
            runRecords: runs,
            userHeightCm: userHeight,
            recentWalkMeters48h: walkMeters,
            subjectiveDistress: subjectiveDistress,
            now: now
        )
        publishContext(
            runs: runs,
            restingHRSamples: restingHRSamples,
            age: age,
            spec: spec,
            subjectiveDistress: subjectiveDistress,
            now: now,
            targetPaceSecondsPerKm: targetPaceSecondsPerKm,
            isIndoorPreferred: isIndoorPreferred,
            readinessHint: hintToPublish,
            dailyState: dailyState
        )
    }

    /// Updates the published context with fresh walking load when received asynchronously.
    func updateRecentWalkingMeters(_ meters: Double) {
        guard let current = lastPublishedContext else { return }
        let currentHint = current.intent.readinessHint
        guard currentHint?.recentWalkMeters48h != meters else { return }
        let updatedHint = WatchReadinessHint(
            daysSinceLastRun: currentHint?.daysSinceLastRun,
            recentWalkMeters48h: meters,
            hadRecentCadenceFade: currentHint?.hadRecentCadenceFade ?? false,
            hadRecentBounce: currentHint?.hadRecentBounce ?? false,
            calibratedCadenceFloorSPM: currentHint?.calibratedCadenceFloorSPM,
            isClearedForQuality: currentHint?.isClearedForQuality ?? true
        )
        let updatedIntent = PacingSessionIntent(
            targetPaceSecondsPerKm: current.intent.targetPaceSecondsPerKm,
            intent: current.intent.intent,
            subjectiveDistress: current.intent.subjectiveDistress,
            validForDay: current.intent.validForDay,
            prescribedDrillTitle: current.intent.prescribedDrillTitle,
            prescribedDrillId: current.intent.prescribedDrillId,
            targetCadenceSPM: current.intent.targetCadenceSPM,
            prescribedDurationMinutes: current.intent.prescribedDurationMinutes,
            readinessHint: updatedHint,
            sessionPlan: current.intent.sessionPlan
        )
        let updatedContext = WatchPacingContext(
            schemaVersion: current.schemaVersion,
            profile: current.profile,
            intent: updatedIntent,
            isIndoorPreferred: current.isIndoorPreferred,
            useMetricSystem: current.useMetricSystem,
            watchVoiceCuesEnabled: current.watchVoiceCuesEnabled,
            isTodayCompleted: current.isTodayCompleted,
            completedSummaryLabel: current.completedSummaryLabel
        )
        publish(context: updatedContext)
    }

    /// Publishes a structured drill intent directly to Apple Watch for execution in RunalystWatch.
    func publishDrillIntent(
        dto: DrillPrescriptionDTO,
        subjectiveDistress: Bool = false,
        now: Date = Date(),
        isIndoorPreferred: Bool? = nil,
        readinessHint: WatchReadinessHint? = nil
    ) {
        let fallbackAge = { let a = UserDefaults.standard.integer(forKey: "runnerAge"); return a > 0 ? a : nil }()
        let profile = lastPublishedContext?.profile ?? AthleteCalibrationCore.fallbackProfile(age: fallbackAge)
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        let dayString = AthleteCalibrationCore.formatDayString(date: now, calendar: calendar)

        let indoorPref = isIndoorPreferred ?? dto.isIndoor ?? UserDefaults.standard.bool(forKey: "preferredWorkoutIsIndoor")
        let location: PacingLocation = indoorPref ? .indoor : .outdoor
        let effectiveHint = readinessHint ?? lastPublishedContext?.intent.readinessHint
        let intent = AthleteCalibrationCore.makeDrillIntent(
            title: dto.title,
            drillId: dto.preRunDrillId,
            targetCadence: dto.targetCadence,
            durationMinutes: dto.durationMinutes,
            day: dayString,
            subjectiveDistress: subjectiveDistress,
            readinessHint: effectiveHint,
            profile: profile,
            readinessState: dto.readinessState,
            location: location
        )

        let context = WatchPacingContext(
            schemaVersion: WatchPacingContext.currentSchemaVersion,
            profile: profile,
            intent: intent,
            isIndoorPreferred: indoorPref,
            useMetricSystem: defaultMetricPreference,
            watchVoiceCuesEnabled: defaultVoiceCuesPreference
        )

        publish(context: context, forceTransfer: true)
    }

    /// Re-evaluates today's `DailyTrainingState` (or uses a provided state), attaches today's unified `SessionPlan`,
    /// and force-publishes the context to Apple Watch immediately.
    @discardableResult
    func republishTodaySessionPlan(
        runs: [RunRecord],
        activeGoal: String? = nil,
        experienceLevel: String? = nil,
        useMetric: Bool? = nil,
        userHeightCm: Double? = nil,
        isIndoorPreferred: Bool? = nil,
        subjectiveDistress: Bool = false,
        dailyState: DailyTrainingState? = nil,
        now: Date = Date()
    ) -> DailyTrainingState {
        if let dailyState {
            let userHeight: Double = {
                if let userHeightCm { return userHeightCm }
                let stored = UserDefaults.standard.double(forKey: "userHeightCm")
                return stored > 0 ? stored : 175.0
            }()
            let effectiveDistress = subjectiveDistress
                || SessionSynthesisEngine.hasRecentSubjectiveFeedback(runRecords: runs, now: now)
            let readinessHint = SessionSynthesisEngine.buildWatchReadinessHint(
                runRecords: runs,
                userHeightCm: userHeight,
                recentWalkMeters48h: latestRecentWalkMeters48h,
                subjectiveDistress: effectiveDistress,
                now: now
            )
            publishContext(
                runs: runs,
                spec: dailyState.todaySession?.toPlannedSessionSpec(),
                subjectiveDistress: effectiveDistress,
                now: now,
                isIndoorPreferred: isIndoorPreferred,
                readinessHint: readinessHint,
                dailyState: dailyState,
                forceTransfer: true
            )
            return dailyState
        }

        return SessionSynthesisEngine.republishTodaySessionPlan(
            runRecords: runs,
            activeGoal: activeGoal,
            experienceLevel: experienceLevel,
            useMetric: useMetric,
            userHeightCm: userHeightCm,
            isIndoorPreferred: isIndoorPreferred,
            subjectiveDistress: subjectiveDistress,
            now: now
        )
    }

    /// Re-publishes today's unified `SessionPlan` immediately and launches the companion workout on Apple Watch.
    @discardableResult
    func startTodaySession(
        runs: [RunRecord],
        activeGoal: String? = nil,
        experienceLevel: String? = nil,
        useMetric: Bool? = nil,
        userHeightCm: Double? = nil,
        isIndoor: Bool? = nil,
        subjectiveDistress: Bool = false,
        dailyState: DailyTrainingState? = nil,
        now: Date = Date()
    ) async -> LaunchWatchResult {
        let indoorPref = isIndoor ?? UserDefaults.standard.bool(forKey: "preferredWorkoutIsIndoor")
        let state = republishTodaySessionPlan(
            runs: runs,
            activeGoal: activeGoal,
            experienceLevel: experienceLevel,
            useMetric: useMetric,
            userHeightCm: userHeightCm,
            isIndoorPreferred: indoorPref,
            subjectiveDistress: subjectiveDistress,
            dailyState: dailyState,
            now: now
        )

        guard let todaySession = state.todaySession, !todaySession.isRestDay else {
            return .failed("No active training session scheduled for today.")
        }

        guard HKHealthStore.isHealthDataAvailable() else {
            return .failed("Health data is unavailable on this device.")
        }

        return await performWatchWorkoutLaunch(isIndoor: indoorPref)
    }

    /// Launches the active companion workout on Apple Watch via HealthKit handoff.
    @discardableResult
    func launchWatchWorkout(isIndoor: Bool? = nil) async -> LaunchWatchResult {
        guard HKHealthStore.isHealthDataAvailable() else {
            return .failed("Health data is unavailable on this device.")
        }
        let indoorPref = isIndoor ?? UserDefaults.standard.bool(forKey: "preferredWorkoutIsIndoor")

        if let existing = lastPublishedContext {
            let updated = WatchPacingContext(
                schemaVersion: existing.schemaVersion,
                profile: existing.profile,
                intent: existing.intent,
                isIndoorPreferred: indoorPref,
                useMetricSystem: existing.useMetricSystem,
                watchVoiceCuesEnabled: existing.watchVoiceCuesEnabled,
                isTodayCompleted: existing.isTodayCompleted,
                completedSummaryLabel: existing.completedSummaryLabel
            )
            publish(context: updated, forceTransfer: true)
        } else {
            sendPacingContext(isIndoorPreferred: indoorPref)
        }

        return await performWatchWorkoutLaunch(isIndoor: indoorPref)
    }

    private func performWatchWorkoutLaunch(isIndoor: Bool) async -> LaunchWatchResult {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .running
        configuration.locationType = isIndoor ? .indoor : .outdoor

        let starter = startWatchAppHandler
        return await withCheckedContinuation { continuation in
            starter(configuration) { success, error in
                if success && error == nil {
                    continuation.resume(returning: .launched)
                } else {
                    let message = error?.localizedDescription ?? "Open Runalyst on your Apple Watch to start."
                    continuation.resume(returning: .failed(message))
                }
            }
        }
    }

    // MARK: - Remote Control Commands & Snapshot Reception

    /// Sends a remote control command (pause, resume, end) to the active workout on Apple Watch.
    func sendRemoteCommand(_ command: WatchRemoteCommand) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        refreshSessionState(session)
        guard session.activationState == .activated, isWatchReachable else { return }
        session.sendMessage(["remoteCommand": command.rawValue], replyHandler: nil, errorHandler: nil)
    }

    /// Dismisses the completed workout debrief banner.
    func dismissCompletedDebrief() {
        let existing = UserDefaults.standard.double(forKey: "lastDismissedWatchSnapshotEpoch")
        if let current = latestWatchSnapshot, current.phase == .completed {
            UserDefaults.standard.set(max(existing, current.updatedAtEpochSeconds), forKey: "lastDismissedWatchSnapshotEpoch")
        } else if latestCompletedDebrief != nil {
            UserDefaults.standard.set(max(existing, Date().timeIntervalSince1970), forKey: "lastDismissedWatchSnapshotEpoch")
        }

        self.latestCompletedDebrief = nil
        if self.latestWatchSnapshot?.phase == .completed {
            self.latestWatchSnapshot = nil
            LiveActivityManager.shared.handleSnapshotUpdate(nil, isWatchReachable: self.isWatchReachable)
        }
        self.snapshotStalenessTask?.cancel()
        self.snapshotStalenessTask = nil
    }

    /// Refreshes snapshot staleness and clears `latestWatchSnapshot` if stale.
    @discardableResult
    func refreshStalenessIfNeeded(now: Date = Date()) -> Bool {
        if let snapshot = latestWatchSnapshot, snapshot.isStale(at: now.timeIntervalSince1970) {
            latestWatchSnapshot = nil
            snapshotStalenessTask?.cancel()
            snapshotStalenessTask = nil
            LiveActivityManager.shared.cleanUpStaleActivity()
            return true
        }
        return false
    }

    private func scheduleStalenessTimer(for snapshot: WatchLiveRunSnapshot) {
        snapshotStalenessTask?.cancel()
        snapshotStalenessTask = nil

        guard snapshot.phase != .completed && !snapshot.isPaused else {
            return
        }

        snapshotStalenessTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 46_000_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.refreshStalenessIfNeeded()
        }
    }

    /// Processes an incoming raw `WatchLiveRunSnapshot` JSON payload from Apple Watch.
    func handleReceivedLiveSnapshotData(_ data: Data) {
        guard let snapshot = try? JSONDecoder().decode(WatchLiveRunSnapshot.self, from: data) else {
            return
        }
        guard snapshot.isSupportedSchema else { return }
        if snapshot.isStale(at: Date().timeIntervalSince1970) {
            return
        }
        if snapshot.phase == .completed,
           let lastDismissed = UserDefaults.standard.object(forKey: "lastDismissedWatchSnapshotEpoch") as? TimeInterval,
           snapshot.updatedAtEpochSeconds <= lastDismissed {
            return
        }
        if let existing = latestWatchSnapshot, snapshot.updatedAtEpochSeconds < existing.updatedAtEpochSeconds {
            return
        }
        self.latestWatchSnapshot = snapshot
        if snapshot.phase == .completed, let debrief = snapshot.completedDebrief {
            self.latestCompletedDebrief = debrief
        }
        #if DEBUG
        WindTunnelPhoneDriver.shared.recordLiveSnapshot(snapshot)
        #endif
        scheduleStalenessTimer(for: snapshot)
        LiveActivityManager.shared.handleSnapshotUpdate(snapshot, isWatchReachable: self.isWatchReachable)
    }

    // MARK: - WCSessionDelegate

    private func publishPendingContext() {
        guard let pending = self.pendingContext else { return }
        publish(context: pending)
    }

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        guard activationState == .activated else { return }
        Task { @MainActor in
            self.refreshSessionState(WCSession.default)
            self.publishPendingContext()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.refreshSessionState(WCSession.default)
        }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.refreshSessionState(WCSession.default)
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        let snapshotData = applicationContext["watchLiveSnapshot"] as? Data
        let windTunnelData = applicationContext["windTunnelCompletedWorkout"] as? Data
        Task { @MainActor in
            if let snapshotData {
                self.handleReceivedLiveSnapshotData(snapshotData)
            }
            #if DEBUG
            if let windTunnelData {
                await WindTunnelPhoneDriver.shared.handleCompletedWorkoutData(windTunnelData)
            }
            #endif
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveUserInfo userInfo: [String: Any] = [:]
    ) {
        let snapshotData = userInfo["watchLiveSnapshot"] as? Data
        let windTunnelData = userInfo["windTunnelCompletedWorkout"] as? Data
        Task { @MainActor in
            if let snapshotData {
                self.handleReceivedLiveSnapshotData(snapshotData)
            }
            #if DEBUG
            if let windTunnelData {
                await WindTunnelPhoneDriver.shared.handleCompletedWorkoutData(windTunnelData)
            }
            #endif
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any]
    ) {
        let snapshotData = message["watchLiveSnapshot"] as? Data
        let remoteCommandString = message["remoteCommand"] as? String
        let windTunnelData = message["windTunnelCompletedWorkout"] as? Data
        Task { @MainActor in
            if let snapshotData {
                self.handleReceivedLiveSnapshotData(snapshotData)
            }
            #if DEBUG
            if let windTunnelData {
                await WindTunnelPhoneDriver.shared.handleCompletedWorkoutData(windTunnelData)
            }
            #endif
            if remoteCommandString == WatchRemoteCommand.requestContextSync.rawValue {
                self.sendPacingContext()
            }
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        let snapshotData = message["watchLiveSnapshot"] as? Data
        let remoteCommandString = message["remoteCommand"] as? String
        let voiceCueText = message["voiceCueText"] as? String
        let voiceCueLanguage = message["voiceCueLanguage"] as? String
        let windTunnelData = message["windTunnelCompletedWorkout"] as? Data
        let replyBox = UncheckedReplyBox(send: replyHandler)

        Task { @MainActor in
            if let snapshotData {
                self.handleReceivedLiveSnapshotData(snapshotData)
            }
            #if DEBUG
            if let windTunnelData {
                replyBox.send(["windTunnelAck": true])
                await WindTunnelPhoneDriver.shared.handleCompletedWorkoutData(windTunnelData)
                return
            }
            #endif

            if let text = voiceCueText {
                let spoken = CompanionVoiceRelay.shared.speakIfHeadphonesConnected(text: text, language: voiceCueLanguage)
                replyBox.send(["spoken": spoken])
                return
            }

            if remoteCommandString == WatchRemoteCommand.requestContextSync.rawValue {
                self.sendPacingContext()
                if let existing = self.lastPublishedContext {
                    self.publish(context: existing, forceTransfer: true)
                }
                var reply: [String: Any] = ["status": "ok"]
                if let ctx = self.lastPublishedContext,
                   let data = try? JSONEncoder().encode(ctx) {
                    reply["pacingContext"] = data
                }
                replyBox.send(reply)
                return
            }

            replyBox.send([:])
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // Reactivate for multi-watch switching
        WCSession.default.activate()
    }
}

private struct UncheckedReplyBox: @unchecked Sendable {
    let send: ([String: Any]) -> Void
}
