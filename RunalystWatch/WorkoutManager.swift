import Foundation
import HealthKit
import Observation
import OSLog
import RunalystCore

private let logger = Logger(subsystem: "com.runalyst.app", category: "WorkoutManager")

// MARK: - Workout Manager

/// Coordinates HealthKit workout sessions, live metrics ingestion, and the 1 Hz pacing loop.
@MainActor
@Observable
public final class WorkoutManager: NSObject {
    public static let shared = WorkoutManager()

    public private(set) var sessionState: HKWorkoutSessionState = .notStarted
    public private(set) var currentLocation: PacingLocation = .outdoor
    public private(set) var activeSessionDay: String?
    public var isNavigatingToGauge: Bool = false
    public var lastStartError: String?

    public var hasActiveSession: Bool {
        sessionState == .running || sessionState == .paused || telemetryEngine != nil
    }

    private var activeLocation: PacingLocation = .outdoor
    private var activeIntent: WatchRunIntent = .adaptiveBase
    private var activeSessionIntent: PacingSessionIntent?
    private var activeWorkoutIncludesMainRun: Bool = false
    private var activePrescribedTitle: String?
    private var isUserIntentOverride: Bool = false
    private var workoutStartDate: Date?
    private var currentSegmentStartDate: Date?
    private var recordedSegmentIndices: Set<Int> = []
    private var lastRecordedSegmentEndDate: Date?
    private var lastBroadcastPhase: WatchCompanionPhase?
    private var lastBroadcastLapNumber: Int?
    private var lastTrajectoryBroadcastSecond: Int = -100

    private let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var telemetryEngine: TelemetryEngine?
    private var tickTask: Task<Void, Never>?
    private weak var pacingViewModel: PacingViewModel?
    private var isEndingWorkout = false

    override private init() {
        super.init()
    }

    // MARK: - Permissions

    private var hasVerifiedAuthorization = false

    private var typesToShare: Set<HKSampleType> {
        [
            HKObjectType.workoutType(),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.heartRate),
            HKQuantityType(.stepCount),
            HKQuantityType(.runningSpeed),
            HKQuantityType(.runningPower),
            HKQuantityType(.runningStrideLength),
            HKQuantityType(.runningGroundContactTime),
            HKQuantityType(.runningVerticalOscillation)
        ]
    }

    private var typesToRead: Set<HKObjectType> {
        [
            HKObjectType.workoutType(),
            HKQuantityType(.heartRate),
            HKQuantityType(.stepCount),
            HKQuantityType(.runningSpeed),
            HKQuantityType(.runningPower),
            HKQuantityType(.runningStrideLength),
            HKQuantityType(.runningGroundContactTime),
            HKQuantityType(.runningVerticalOscillation),
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.activeEnergyBurned),
            HKCharacteristicType(.dateOfBirth)
        ]
    }

    public func requestAuthorizationIfNeeded() async -> Bool {
        guard !hasVerifiedAuthorization, HKHealthStore.isHealthDataAvailable() else {
            return HKHealthStore.isHealthDataAvailable()
        }
        return await requestAuthorization()
    }

    public func requestAuthorization() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }

        do {
            let status = try await healthStore.statusForAuthorizationRequest(toShare: typesToShare, read: typesToRead)
            if status == .shouldRequest {
                try await healthStore.requestAuthorization(toShare: typesToShare, read: typesToRead)
            }
            hasVerifiedAuthorization = true
            return true
        } catch {
            return false
        }
    }

    // MARK: - Session Control

    public func currentAthleteAge() -> Int? {
        athleteAge()
    }

    public func startWorkout(
        location: PacingLocation,
        intent: WatchRunIntent? = nil,
        sessionIntent: PacingSessionIntent? = nil,
        targetPaceSecondsPerKm: Int? = nil,
        viewModel: PacingViewModel
    ) async {
        guard sessionState != .running && sessionState != .paused else { return }
        self.lastStartError = nil

        self.currentLocation = location
        self.activeLocation = location

        let baseResolved = WatchContextStore.shared.resolveSession(
            runIntent: intent,
            selectedPace: targetPaceSecondsPerKm,
            fallbackAge: athleteAge(),
            isExplicitOverride: intent != nil
        )
        let rawSessionIntent: PacingSessionIntent = {
            if intent != nil {
                return baseResolved.intent
            }
            if let sessionIntent {
                return sessionIntent
            }
            return baseResolved.intent
        }()
        let adaptedPlan = rawSessionIntent.sessionPlan.map {
            SessionPlanCore.adaptingLocation($0, to: location)
        }
        let effectiveSessionIntent = PacingSessionIntent(
            targetPaceSecondsPerKm: rawSessionIntent.targetPaceSecondsPerKm,
            intent: rawSessionIntent.intent,
            subjectiveDistress: rawSessionIntent.subjectiveDistress,
            validForDay: rawSessionIntent.validForDay,
            prescribedDrillTitle: rawSessionIntent.prescribedDrillTitle,
            prescribedDrillId: rawSessionIntent.prescribedDrillId,
            targetCadenceSPM: rawSessionIntent.targetCadenceSPM,
            prescribedDurationMinutes: rawSessionIntent.prescribedDurationMinutes,
            readinessHint: rawSessionIntent.readinessHint,
            sessionPlan: adaptedPlan
        )
        let effectivePace = effectiveSessionIntent.targetPaceSecondsPerKm ?? targetPaceSecondsPerKm

        viewModel.reset(
            targetPaceSecondsPerKm: effectivePace,
            adjustmentsEnabled: effectiveSessionIntent.intent != .intervals,
            targetCadenceSPM: effectiveSessionIntent.targetCadenceSPM,
            sessionPlan: effectiveSessionIntent.sessionPlan
        )

        let effectiveWatchIntent = intent ?? WatchRunIntent.matching(intentKind: effectiveSessionIntent.intent)
        self.activeIntent = effectiveWatchIntent
        self.activeSessionIntent = effectiveSessionIntent
        self.activeWorkoutIncludesMainRun = effectiveSessionIntent.sessionPlan?.segments.first?.role == .mainRun
        self.pacingViewModel = viewModel
        self.activePrescribedTitle = effectiveSessionIntent.prescribedDrillTitle
        self.activeSessionDay = effectiveSessionIntent.validForDay
        self.isUserIntentOverride = (intent != nil) && baseResolved.isUserIntentOverride

        logger.debug("startWorkout: isIndoor=\(location == .indoor), intentPassed=\(intent != nil), sessionIntentPassed=\(sessionIntent != nil), hasSessionPlan=\(effectiveSessionIntent.sessionPlan != nil), segmentCount=\(effectiveSessionIntent.sessionPlan?.segments.count ?? 0), targetCadenceSPM=\(effectiveSessionIntent.targetCadenceSPM?.description ?? "nil"), targetPaceSecondsPerKm=\(effectivePace?.description ?? "nil"), prescribedDrillTitle=\(effectiveSessionIntent.prescribedDrillTitle ?? "nil")")

        let engine = TelemetryEngine(
            profile: baseResolved.profile,
            intent: effectiveSessionIntent,
            location: location,
            watchIntent: effectiveWatchIntent,
            viewModel: viewModel
        )
        self.telemetryEngine = engine

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .running
        configuration.locationType = (location == .indoor) ? .indoor : .outdoor

        do {
            let session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()

            session.delegate = self
            builder.delegate = self
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)

            self.session = session
            self.builder = builder

            let startDate = Date()
            self.workoutStartDate = startDate
            self.currentSegmentStartDate = startDate
            self.recordedSegmentIndices = []
            self.lastRecordedSegmentEndDate = nil

            session.startActivity(with: startDate)
            try await builder.beginCollection(at: startDate)

            MotionStreamService.shared.startStreaming(
                location: location,
                telemetryEngine: engine,
                startTime: startDate
            )

            let useMetric = UserDefaults.standard.object(forKey: "useMetricSystem") as? Bool
                ?? (Locale.current.measurementSystem == .metric)
            let initialTrack = await engine.makeInitialTrackSnapshot(
                targetPaceSecondsPerKm: effectivePace,
                useMetricSystem: useMetric
            )
            viewModel.setTrackSnapshot(initialTrack)
            self.lastBroadcastLapNumber = 1
            self.lastTrajectoryBroadcastSecond = -100

            startTickLoop(engine: engine, builder: builder)
            self.sessionState = .running
            self.isNavigatingToGauge = true
            broadcastLiveSnapshot(forceImmediate: true)
        } catch {
            self.session = nil
            self.builder = nil
            self.telemetryEngine = nil
            self.activeSessionIntent = nil
            self.activeWorkoutIncludesMainRun = false
            self.activeSessionDay = nil
            self.workoutStartDate = nil
            self.currentSegmentStartDate = nil
            self.recordedSegmentIndices = []
            self.lastRecordedSegmentEndDate = nil
            self.isUserIntentOverride = false
            self.lastStartError = "Unable to start workout. Check Health permissions."
        }
    }

    public func recoverActiveWorkoutIfNeeded(viewModel: PacingViewModel) async {
        guard sessionState != .running && sessionState != .paused else { return }
        guard let recoveredSession = try? await healthStore.recoverActiveWorkoutSession() else { return }

        let builder = recoveredSession.associatedWorkoutBuilder()
        recoveredSession.delegate = self
        builder.delegate = self
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: recoveredSession.workoutConfiguration)

        self.session = recoveredSession
        self.builder = builder

        let location: PacingLocation = (recoveredSession.workoutConfiguration.locationType == .indoor) ? .indoor : .outdoor
        self.currentLocation = location
        self.activeLocation = location

        let resolved = WatchContextStore.shared.resolveSession(fallbackAge: athleteAge())
        let effectiveIntent = WatchRunIntent.matching(intentKind: resolved.intent.intent)
        self.activeIntent = effectiveIntent
        self.activeSessionIntent = resolved.intent
        self.activeWorkoutIncludesMainRun = resolved.intent.sessionPlan?.segments.first?.role == .mainRun
        self.pacingViewModel = viewModel
        self.activePrescribedTitle = resolved.prescribedDrillTitle
        self.activeSessionDay = resolved.intent.validForDay
        self.isUserIntentOverride = false

        let recoveryStartDate = recoveredSession.startDate ?? Date()
        self.workoutStartDate = recoveryStartDate
        self.currentSegmentStartDate = recoveryStartDate
        self.recordedSegmentIndices = []
        self.lastRecordedSegmentEndDate = nil

        viewModel.reset(
            targetPaceSecondsPerKm: resolved.intent.targetPaceSecondsPerKm,
            adjustmentsEnabled: resolved.intent.intent != .intervals,
            targetCadenceSPM: resolved.intent.targetCadenceSPM,
            sessionPlan: resolved.intent.sessionPlan
        )

        let engine = TelemetryEngine(
            profile: resolved.profile,
            intent: resolved.intent,
            location: location,
            watchIntent: effectiveIntent,
            viewModel: viewModel
        )
        self.telemetryEngine = engine

        if recoveredSession.state == .paused {
            viewModel.isPaused = true
            await engine.setPaused(true)
        }

        startTickLoop(engine: engine, builder: builder)
        if let startDate = recoveredSession.startDate {
            MotionStreamService.shared.startStreaming(
                location: location,
                telemetryEngine: engine,
                startTime: startDate
            )
        }

        self.sessionState = (recoveredSession.state == .paused) ? .paused : .running
        self.lastBroadcastLapNumber = 1
        self.lastTrajectoryBroadcastSecond = -100
        self.isNavigatingToGauge = true
        broadcastLiveSnapshot(forceImmediate: true)
    }

    /// Attaches a `SessionPlan` received mid-session via `WCSession` while eligible.
    public func attachSessionPlan(_ plan: SessionPlan, intent: PacingSessionIntent? = nil) async {
        guard hasActiveSession, !isUserIntentOverride, let engine = telemetryEngine else { return }
        let attached = await engine.attachSessionPlan(plan)
        guard attached else { return }

        if let intent {
            self.activeIntent = WatchRunIntent.matching(intentKind: intent.intent)
            self.activeSessionIntent = intent
            self.activePrescribedTitle = intent.prescribedDrillTitle ?? plan.segments.first?.title
        } else if self.activePrescribedTitle == nil {
            self.activePrescribedTitle = plan.segments.first?.title
        }
        if plan.segments.first?.role == .mainRun {
            self.activeWorkoutIncludesMainRun = true
        }
        if currentSegmentStartDate == nil {
            currentSegmentStartDate = workoutStartDate ?? Date()
        }
        broadcastLiveSnapshot(forceImmediate: true)
    }

    /// Immediately skips the active prescribed segment to the next segment, recording its `.segment` event.
    public func skipToNextSegment() async {
        guard sessionState == .running || sessionState == .paused,
              let engine = telemetryEngine,
              let builder else { return }

        let result = await engine.skipToNextSegment()
        _ = await recordPendingCompletedSegments(from: engine, builder: builder)
        if result != nil {
            broadcastLiveSnapshot(forceImmediate: true)
        }
    }

    public func pauseWorkout() {
        guard let session, session.state == .running else { return }
        session.pause()
        MotionStreamService.shared.pauseStreaming()
        pacingViewModel?.isPaused = true
        Task {
            await telemetryEngine?.setPaused(true)
        }
        self.sessionState = .paused
        broadcastLiveSnapshot(forceImmediate: true)
    }

    public func resumeWorkout() {
        guard let session, session.state == .paused, let sessionObj = self.session else { return }
        session.resume()
        pacingViewModel?.isPaused = false
        if let startDate = sessionObj.startDate, let engine = telemetryEngine {
            MotionStreamService.shared.resumeStreaming(
                location: currentLocation,
                telemetryEngine: engine,
                startTime: startDate
            )
        }
        Task {
            await telemetryEngine?.setPaused(false)
        }
        self.sessionState = .running
        broadcastLiveSnapshot(forceImmediate: true)
    }

    @discardableResult
    public func endWorkout() async -> WatchRunDebrief? {
        guard !isEndingWorkout else { return pacingViewModel?.completedDebrief }
        guard let session, let builder else { return nil }
        isEndingWorkout = true
        defer { isEndingWorkout = false }
        tickTask?.cancel()
        await tickTask?.value
        tickTask = nil

        if let engine = telemetryEngine {
            _ = await recordPendingCompletedSegments(from: engine, builder: builder)
            if let activeSegment = await engine.finalizeActiveSegmentOnEnd() {
                await recordCompletedSegment(activeSegment, on: builder)
            }
        }

        let elapsed = builder.elapsedTime
        let totalDistance = builder.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter())
        let useMetric = UserDefaults.standard.object(forKey: "useMetricSystem") as? Bool
            ?? (Locale.current.measurementSystem == .metric)

        let debrief = await telemetryEngine?.buildRunDebrief(
            elapsedSeconds: elapsed,
            totalDistanceMeters: totalDistance,
            useMetricSystem: useMetric
        )

        pacingViewModel?.isPaused = false

        if let finalTrajectory = await telemetryEngine?.finalizeTrajectorySummary() {
            pacingViewModel?.setTrajectorySummary(finalTrajectory)
        }
        if let finalTrack = await telemetryEngine?.finalizeTrackSnapshot(
            elapsedSeconds: elapsed,
            totalDistanceMeters: totalDistance,
            useMetricSystem: useMetric
        ) {
            pacingViewModel?.setTrackSnapshot(finalTrack)
        }

        MotionStreamService.shared.stopStreaming()
        session.end()

        let endCollectionDate = max(lastRecordedSegmentEndDate ?? Date(), Date())
        let shouldDiscard = elapsed < 10.0 && (totalDistance ?? 0.0) < 10.0
        do {
            try await builder.endCollection(at: endCollectionDate)
            if shouldDiscard {
                builder.discardWorkout()
            } else {
                try await builder.finishWorkout()
            }
        } catch {
            // Finish failed safely
        }

        if let debrief,
           !shouldDiscard,
           activeSessionIntent?.sessionPlan == nil || activeWorkoutIncludesMainRun || elapsed > 1200.0 {
            let dayString = WatchContextStore.shared.currentDayString()
            let summary = "\(debrief.distanceFormatted) • \(debrief.elapsedFormatted)"
            WatchContextStore.shared.markCompletedToday(dayString: dayString, summary: summary)
        }

        self.session = nil
        self.builder = nil
        self.telemetryEngine = nil
        self.sessionState = .ended
        self.activeSessionIntent = nil
        self.activeWorkoutIncludesMainRun = false
        self.activeSessionDay = nil
        self.isUserIntentOverride = false
        self.workoutStartDate = nil
        self.currentSegmentStartDate = nil
        self.recordedSegmentIndices = []
        self.lastRecordedSegmentEndDate = nil

        pacingViewModel?.setCompletedDebrief(debrief)
        broadcastLiveSnapshot(forceImmediate: true, isCompleted: true, completedDebrief: debrief)

        return debrief
    }

    // MARK: - Live Companion Streaming

    private func broadcastLiveSnapshot(
        forceImmediate: Bool = false,
        isCompleted: Bool = false,
        completedDebrief: WatchRunDebrief? = nil
    ) {
        guard let displayState = pacingViewModel?.displayState else { return }
        let isPaused = (sessionState == .paused)
        let useMetric = UserDefaults.standard.object(forKey: "useMetricSystem") as? Bool
            ?? (Locale.current.measurementSystem == .metric)

        let trackSnapshot = pacingViewModel?.latestTrackSnapshot
        let currentLap = trackSnapshot?.lapNumber ?? 1
        let isLapCompletion = lastBroadcastLapNumber.map { currentLap > $0 } ?? false
        let currentSecond = Int(builder?.elapsedTime ?? 0)
        let isTenSec = (lastTrajectoryBroadcastSecond < 0) || (currentSecond - lastTrajectoryBroadcastSecond >= 10)
        let shouldAttachTrajectory = isCompleted || isLapCompletion || isTenSec

        let trajectoryToSend: LiveTrajectorySummary?
        if shouldAttachTrajectory {
            trajectoryToSend = pacingViewModel?.latestTrajectorySummary
            lastTrajectoryBroadcastSecond = currentSecond
            lastBroadcastLapNumber = currentLap
        } else {
            trajectoryToSend = nil
        }

        // Once a structured SessionPlan finishes (segmentTitle becomes nil), omit the initial primer drill title
        // so Live Activities and companion headers do not revert to the primer name during open cooldown.
        let isStructuredPlanComplete = (activeSessionIntent?.sessionPlan != nil) && (displayState.segmentTitle == nil)
        let snapshotPrescribedTitle = isStructuredPlanComplete ? nil : activePrescribedTitle

        let snapshot = displayState.makeLiveSnapshot(
            location: activeLocation,
            runIntent: activeIntent,
            prescribedDrillTitle: snapshotPrescribedTitle,
            isPaused: isPaused,
            isCompleted: isCompleted,
            completedDebrief: completedDebrief,
            useMetricSystem: useMetric,
            trackSnapshot: trackSnapshot,
            trajectorySummary: trajectoryToSend,
            segmentTitle: isCompleted ? nil : displayState.segmentTitle,
            segmentIndexLabel: isCompleted ? nil : displayState.segmentIndexLabel,
            segmentRemainingSeconds: isCompleted ? nil : displayState.segmentRemainingSeconds,
            updatedAtEpochSeconds: Date().timeIntervalSince1970
        )
        let shouldForce = forceImmediate || (snapshot.phase != lastBroadcastPhase) || isLapCompletion
        WatchContextStore.shared.publishLiveSnapshot(snapshot, forceImmediate: shouldForce)
        lastBroadcastPhase = snapshot.phase
    }

    // MARK: - Remote Companion Commands

    public func handleRemoteCommand(_ commandString: String) {
        guard let command = WatchRemoteCommand(rawValue: commandString) else { return }
        handleRemoteCommand(command)
    }

    public func handleRemoteCommand(_ command: WatchRemoteCommand) {
        switch command {
        case .pauseWorkout:
            pauseWorkout()
        case .resumeWorkout:
            resumeWorkout()
        case .endWorkout:
            Task { @MainActor in
                _ = await self.endWorkout()
            }
        case .toggleVoiceCues:
            let current = UserDefaults.standard.object(forKey: "watchVoiceCuesEnabled") as? Bool ?? true
            UserDefaults.standard.set(!current, forKey: "watchVoiceCuesEnabled")
        case .requestContextSync:
            break
        }
    }

    // MARK: - 1 Hz Tick Loop & Segment Events

    private func startTickLoop(engine: TelemetryEngine, builder: HKLiveWorkoutBuilder) {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000) // 0.5s check interval
                guard !Task.isCancelled else { break }
                guard let self, self.sessionState == .running else { continue }
                let elapsed = builder.elapsedTime
                let distanceMeters = builder.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter())
                let isPaused = (self.sessionState == .paused)
                let tickResult = await engine.processTick(
                    at: elapsed,
                    distanceMeters: distanceMeters,
                    isPaused: isPaused
                )
                let recordedSegments = await self.recordPendingCompletedSegments(from: engine, builder: builder)
                if tickResult != nil || recordedSegments {
                    self.broadcastLiveSnapshot(forceImmediate: recordedSegments)
                }
            }
        }
    }

    @discardableResult
    private func recordPendingCompletedSegments(
        from engine: TelemetryEngine,
        builder: HKLiveWorkoutBuilder
    ) async -> Bool {
        let completed = await engine.drainCompletedSegments()
        guard !completed.isEmpty else { return false }
        for segment in completed {
            await recordCompletedSegment(segment, on: builder)
        }
        return true
    }

    private func recordCompletedSegment(
        _ segment: CompletedSegmentInfo,
        on builder: HKLiveWorkoutBuilder
    ) async {
        guard !recordedSegmentIndices.contains(segment.segmentIndex) else { return }
        recordedSegmentIndices.insert(segment.segmentIndex)
        if segment.role == .mainRun {
            activeWorkoutIncludesMainRun = true
        }

        let start = currentSegmentStartDate ?? workoutStartDate ?? segment.endedAt
        let end = max(start, segment.endedAt)
        let interval = DateInterval(start: start, end: end)
        var metadata: [String: String] = [
            "RunalystSegmentRole": segment.role.rawValue,
            "RunalystDrillId": segment.drillId ?? ""
        ]
        if let targetCadence = segment.targetCadenceBand?.trimmingCharacters(in: .whitespacesAndNewlines),
           !targetCadence.isEmpty {
            metadata["RunalystTargetCadence"] = targetCadence
        }
        let event = HKWorkoutEvent(type: .segment, dateInterval: interval, metadata: metadata)

        currentSegmentStartDate = end
        lastRecordedSegmentEndDate = max(lastRecordedSegmentEndDate ?? end, end)

        do {
            try await builder.addWorkoutEvents([event])
            logger.debug("recordCompletedSegment: added .segment event index=\(segment.segmentIndex), role=\(segment.role.rawValue), drillId=\(segment.drillId ?? ""), duration=\(interval.duration)s")
        } catch {
            logger.error("recordCompletedSegment: failed to add .segment event index=\(segment.segmentIndex): \(error.localizedDescription)")
        }
    }

    private func athleteAge() -> Int? {
        do {
            let birthComponents = try healthStore.dateOfBirthComponents()
            guard let birthYear = birthComponents.year else { return nil }
            let currentYear = Calendar.current.component(.year, from: Date())
            return currentYear - birthYear
        } catch {
            return nil
        }
    }
}

// MARK: - HKWorkoutSessionDelegate & HKLiveWorkoutBuilderDelegate

extension WorkoutManager: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    nonisolated public func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        Task { @MainActor in
            let previousState = self.sessionState
            self.sessionState = toState
            if toState == .paused && previousState != .paused {
                MotionStreamService.shared.pauseStreaming()
                self.pacingViewModel?.isPaused = true
                await self.telemetryEngine?.setPaused(true)
                self.broadcastLiveSnapshot(forceImmediate: true)
            } else if toState == .running && previousState == .paused {
                self.pacingViewModel?.isPaused = false
                if let startDate = workoutSession.startDate, let engine = self.telemetryEngine {
                    MotionStreamService.shared.resumeStreaming(
                        location: self.currentLocation,
                        telemetryEngine: engine,
                        startTime: startDate
                    )
                }
                await self.telemetryEngine?.setPaused(false)
                self.broadcastLiveSnapshot(forceImmediate: true)
            }
        }
    }

    nonisolated public func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        Task { @MainActor in
            self.sessionState = .ended
        }
    }

    nonisolated public func workoutBuilder(
        _ workoutBuilder: HKLiveWorkoutBuilder,
        didCollectDataOf collectedTypes: Set<HKSampleType>
    ) {
        Task { @MainActor in
            self.handleCollectedData(workoutBuilder: workoutBuilder, collectedTypes: collectedTypes)
        }
    }

    nonisolated public func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    private func handleCollectedData(
        workoutBuilder: HKLiveWorkoutBuilder,
        collectedTypes: Set<HKSampleType>
    ) {
        guard let engine = telemetryEngine else { return }
        let elapsed = workoutBuilder.elapsedTime

        for type in collectedTypes {
            guard let quantityType = type as? HKQuantityType else { continue }
            let statistics = workoutBuilder.statistics(for: quantityType)

            switch quantityType {
            case HKQuantityType(.heartRate):
                if let hr = statistics?.mostRecentQuantity()?.doubleValue(for: HKUnit(from: "count/min")) {
                    Task { await engine.updateHeartRate(hr, at: elapsed) }
                }

            case HKQuantityType(.runningSpeed):
                if let speed = statistics?.mostRecentQuantity()?.doubleValue(for: .meter().unitDivided(by: .second())) {
                    Task { await engine.updateSpeed(speed, at: elapsed) }
                }

            case HKQuantityType(.runningPower):
                if let watts = statistics?.mostRecentQuantity()?.doubleValue(for: .watt()) {
                    Task { await engine.updatePower(watts, at: elapsed) }
                }

            case HKQuantityType(.runningStrideLength):
                if let meters = statistics?.mostRecentQuantity()?.doubleValue(for: .meter()) {
                    Task { await engine.updateStrideLength(meters, at: elapsed) }
                }

            case HKQuantityType(.runningGroundContactTime):
                if let gct = statistics?.mostRecentQuantity()?.doubleValue(for: .secondUnit(with: .milli)) {
                    Task { await engine.updateGroundContactTime(gct, at: elapsed) }
                }

            case HKQuantityType(.runningVerticalOscillation):
                if let cm = statistics?.mostRecentQuantity()?.doubleValue(for: .meterUnit(with: .centi)) {
                    Task { await engine.updateVerticalOscillation(cm, at: elapsed) }
                }

            case HKQuantityType(.distanceWalkingRunning):
                if let meters = statistics?.sumQuantity()?.doubleValue(for: .meter()) {
                    Task { await engine.updateDistance(meters, at: elapsed) }
                }

            default:
                break
            }
        }
    }
}
