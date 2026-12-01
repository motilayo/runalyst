import Foundation
import OSLog
import RunalystCore

private let logger = Logger(subsystem: "com.runalyst.app", category: "TelemetryEngine")

// MARK: - Completed Segment Info

/// Metadata for a prescribed session segment that finished by timer, user skip, or early workout end.
public struct CompletedSegmentInfo: Sendable, Equatable {
    public let segmentIndex: Int
    public let role: SegmentRole
    public let drillId: String?
    public let endedAt: Date
    public let targetCadenceBand: String?

    public init(
        segmentIndex: Int,
        role: SegmentRole,
        drillId: String?,
        endedAt: Date,
        targetCadenceBand: String? = nil
    ) {
        self.segmentIndex = segmentIndex
        self.role = role
        self.drillId = drillId
        self.endedAt = endedAt
        self.targetCadenceBand = targetCadenceBand
    }
}

// MARK: - Telemetry Engine

/// Actor coordinating real-time 1 Hz sample alignment, staleness nulling, and core pacing ingestion.
///
/// Strictly obeys the Hollow Foundry doctrine: performs zero threshold comparisons, zero filtering,
/// and zero domain arithmetic. All math is performed exclusively by `RunalystCore`.
public actor TelemetryEngine {
    private var core: AdaptivePacingCore
    private weak var viewModel: PacingViewModel?

    private struct MetricSample: Sendable {
        var value: Double?
        var timestamp: TimeInterval?
    }

    // Per-metric latest sample caches
    private var heartRate = MetricSample()
    private var speed = MetricSample()
    private var power = MetricSample()
    private var strideLength = MetricSample()
    private var groundContactTime = MetricSample()
    private var verticalOscillation = MetricSample()
    private var pedometerCadence = MetricSample()
    private var imuCadence = MetricSample()
    private var gradeFraction = MetricSample()

    private var lastEmittedSecond: Int = -1
    private var isPaused: Bool = false
    private var lastCompletedSplit: Int = 0
    private var cumulativeDistanceMeters: Double = 0.0
    private var lastSplitElapsed: TimeInterval = 0.0
    private var latestElapsedSeconds: TimeInterval = 0.0
    private var latestDistanceMeters: Double?

    private var trackAccumulator = LiveTrackAccumulator()
    private var lastTrajectoryEmittedSecond: Int = -100
    private var lastCompletedLapCount: Int = 0
    private var latestDisplayState: PacingDisplayState?
    private var pendingCompletedSegments: [CompletedSegmentInfo] = []
    private var finalizedSegmentIndices: Set<Int> = []
    private var lastActiveSegmentRole: SegmentRole?
    private var segmentStartElapsedSeconds: Int = 0
    private var segmentStartDistanceMeters: Double = 0.0
    public private(set) var latestTrackSnapshot: LiveTrackSnapshot?
    public private(set) var latestTrajectorySummary: LiveTrajectorySummary?
    #if DEBUG
    private var windTunnelSuppressFeedback: Bool = false
    #endif

    public init(
        profile: AthleteCalibrationProfile,
        intent: PacingSessionIntent,
        location: PacingLocation,
        configuration: AdaptivePacingConfiguration? = nil,
        watchIntent: WatchRunIntent = .adaptiveBase,
        viewModel: PacingViewModel? = nil
    ) {
        let resolvedConfig: AdaptivePacingConfiguration = {
            if let configuration {
                return configuration
            }
            if intent.intent != .intervals {
                return .forWatchCompanion(
                    intent: watchIntent,
                    cadenceFloorSPM: intent.readinessHint?.calibratedCadenceFloorSPM ?? intent.targetCadenceSPM
                )
            }
            return .standard
        }()
        let initializedCore = AdaptivePacingCore(
            profile: profile,
            intent: intent,
            location: location,
            configuration: resolvedConfig
        )
        self.core = initializedCore
        self.lastActiveSegmentRole = initializedCore.activeSessionPlan?.segments.first?.role
        self.viewModel = viewModel
    }

    // MARK: - Configuration & Lifecycle

    /// Attaches the main-actor pacing view model for publication.
    public func bindViewModel(_ viewModel: PacingViewModel) {
        self.viewModel = viewModel
    }

    /// Reconfigures the core state machine for a newly started workout session.
    public func reconfigure(
        profile: AthleteCalibrationProfile,
        intent: PacingSessionIntent,
        location: PacingLocation,
        configuration: AdaptivePacingConfiguration? = nil,
        watchIntent: WatchRunIntent = .adaptiveBase
    ) async {
        let resolvedConfig: AdaptivePacingConfiguration = {
            if let configuration {
                return configuration
            }
            if intent.intent != .intervals {
                return .forWatchCompanion(
                    intent: watchIntent,
                    cadenceFloorSPM: intent.readinessHint?.calibratedCadenceFloorSPM ?? intent.targetCadenceSPM
                )
            }
            return .standard
        }()
        self.core = AdaptivePacingCore(
            profile: profile,
            intent: intent,
            location: location,
            configuration: resolvedConfig
        )
        self.lastEmittedSecond = -1
        self.isPaused = false
        self.lastCompletedSplit = 0
        self.cumulativeDistanceMeters = 0.0
        self.lastSplitElapsed = 0.0
        self.latestElapsedSeconds = 0.0
        self.latestDistanceMeters = nil
        self.trackAccumulator = LiveTrackAccumulator()
        self.lastTrajectoryEmittedSecond = -100
        self.lastCompletedLapCount = 0
        self.latestDisplayState = nil
        self.pendingCompletedSegments = []
        self.finalizedSegmentIndices = []
        self.lastActiveSegmentRole = self.core.activeSessionPlan?.segments.first?.role
        self.segmentStartElapsedSeconds = 0
        self.segmentStartDistanceMeters = 0.0
        self.latestTrackSnapshot = nil
        self.latestTrajectorySummary = nil
        self.resetSamples()
        await MainActor.run {
            FeedbackDispatcher.shared.reset()
        }
    }

    /// Sets the paused state. When paused, tick emissions are frozen and the tactile ticker is silenced.
    public func setPaused(_ paused: Bool) async {
        self.isPaused = paused
        if paused {
            await MainActor.run {
                FeedbackDispatcher.shared.pauseTactileTicker()
            }
        }
        if let display = latestDisplayState {
            let useMetric = UserDefaults.standard.object(forKey: "useMetricSystem") as? Bool
                ?? (Locale.current.measurementSystem == .metric)
            let pausedTrackSnapshot = makeSnapshot(
                SnapshotRequest(
                    display: display,
                    totalDistanceMeters: cumulativeDistanceMeters,
                    elapsedSeconds: Int(latestElapsedSeconds),
                    cadenceSPM: display.filteredCadenceSPM,
                    isCalibrating: display.isCalibrating,
                    isPaused: paused,
                    useMetricSystem: useMetric
                )
            )
            self.latestTrackSnapshot = pausedTrackSnapshot
            if let vm = viewModel {
                await MainActor.run {
                    vm.isPaused = paused
                    vm.setTrackSnapshot(pausedTrackSnapshot)
                }
            }
        }
    }

    /// Stops the active session, halts tick emission, and cancels the tactile ticker.
    public func stopSession() async {
        self.isPaused = true
        self.resetSamples()
        await MainActor.run {
            FeedbackDispatcher.shared.stopTactileTicker()
        }
    }

    /// Clears cached metric samples.
    public func resetSamples() {
        heartRate = MetricSample()
        speed = MetricSample()
        power = MetricSample()
        strideLength = MetricSample()
        groundContactTime = MetricSample()
        verticalOscillation = MetricSample()
        pedometerCadence = MetricSample()
        imuCadence = MetricSample()
        gradeFraction = MetricSample()
    }

    // MARK: - Metric Ingestion

    public func updateHeartRate(_ bpm: Double, at elapsed: TimeInterval) {
        heartRate = MetricSample(value: bpm, timestamp: elapsed)
    }

    public func updateSpeed(_ mps: Double, at elapsed: TimeInterval) {
        speed = MetricSample(value: mps, timestamp: elapsed)
    }

    public func updatePower(_ watts: Double, at elapsed: TimeInterval) {
        power = MetricSample(value: watts, timestamp: elapsed)
    }

    public func updateStrideLength(_ meters: Double, at elapsed: TimeInterval) {
        strideLength = MetricSample(value: meters, timestamp: elapsed)
    }

    public func updateGroundContactTime(_ ms: Double, at elapsed: TimeInterval) {
        groundContactTime = MetricSample(value: ms, timestamp: elapsed)
    }

    public func updateVerticalOscillation(_ cm: Double, at elapsed: TimeInterval) {
        verticalOscillation = MetricSample(value: cm, timestamp: elapsed)
    }

    public func updatePedometerCadence(_ spm: Double, at elapsed: TimeInterval) {
        pedometerCadence = MetricSample(value: spm, timestamp: elapsed)
    }

    public func updateIMUCadence(_ spm: Double, at elapsed: TimeInterval) {
        imuCadence = MetricSample(value: spm, timestamp: elapsed)
    }

    public func updateGradeFraction(_ fraction: Double, at elapsed: TimeInterval) {
        gradeFraction = MetricSample(value: fraction, timestamp: elapsed)
    }

    public func updateDistance(_ meters: Double, at elapsed: TimeInterval) {
        cumulativeDistanceMeters = max(cumulativeDistanceMeters, meters)
        latestDistanceMeters = cumulativeDistanceMeters
        latestElapsedSeconds = max(latestElapsedSeconds, elapsed)
    }

    // MARK: - Prescribed Session Plan Control

    /// Attaches a `SessionPlan` received after workout start if Core accepts it (e.g. within segment 0 settle window).
    ///
    /// - Returns: `true` if a new plan was attached and published to the presentation layer.
    @discardableResult
    public func attachSessionPlan(_ plan: SessionPlan) async -> Bool {
        guard !plan.segments.isEmpty else { return false }
        if core.activeSessionPlan == plan && core.sessionPlanCursor != nil {
            return false
        }

        let events = core.attachSessionPlan(plan)
        guard core.activeSessionPlan == plan else {
            logger.debug("attachSessionPlan: rejected by Core (outside segment 0 settle window)")
            return false
        }

        let display = core.currentDisplayState()
        self.latestDisplayState = display
        updateSegmentBoundaryIfNeeded(at: max(0, Int(latestElapsedSeconds)))
        logger.debug("attachSessionPlan: attached plan with \(plan.segments.count) segment(s)")
        await publishEventsAndDisplay(events: events, display: display)
        return true
    }

    /// Immediately skips the active segment to the next prescribed segment and dispatches transition feedback.
    @discardableResult
    public func skipToNextSegment() async -> (events: [PacingEvent], display: PacingDisplayState)? {
        guard let pre = currentSegmentSnapshot(),
              let plan = core.activeSessionPlan,
              pre.index + 1 < plan.segments.count else {
            return nil
        }

        let events = core.skipToNextSegment()
        guard !events.isEmpty else { return nil }

        recordEndedSegmentIfNeeded(
            segmentIndex: pre.index,
            role: pre.segment.role,
            drillId: pre.segment.drillId,
            endedAt: Date(),
            targetCadenceBand: pre.segment.targetCadenceBand ?? pre.segment.targetCadenceSPM.map { "\($0)" }
        )

        let display = core.currentDisplayState()
        self.latestDisplayState = display
        updateSegmentBoundaryIfNeeded(at: max(0, Int(latestElapsedSeconds)))
        logger.debug("skipToNextSegment: skipped segment \(pre.index) (\(pre.segment.title)), emitted \(events.count) event(s)")
        await publishEventsAndDisplay(events: events, display: display)
        return (events: events, display: display)
    }

    /// Returns and clears all completed segments queued by timer transitions or skips.
    public func drainCompletedSegments() -> [CompletedSegmentInfo] {
        guard !pendingCompletedSegments.isEmpty else { return [] }
        let drained = pendingCompletedSegments
        pendingCompletedSegments.removeAll()
        return drained
    }

    /// Finalizes the currently running uncompleted segment when a workout ends early.
    public func finalizeActiveSegmentOnEnd() -> CompletedSegmentInfo? {
        guard let active = currentSegmentSnapshot() else { return nil }
        guard !finalizedSegmentIndices.contains(active.index) else { return nil }
        finalizedSegmentIndices.insert(active.index)
        return CompletedSegmentInfo(
            segmentIndex: active.index,
            role: active.segment.role,
            drillId: active.segment.drillId,
            endedAt: Date(),
            targetCadenceBand: active.segment.targetCadenceBand ?? active.segment.targetCadenceSPM.map { "\($0)" }
        )
    }

    // MARK: - 1 Hz Tick Generation

    /// Emits exactly one `TelemetryTick` per whole elapsed second from `elapsedTime`.
    ///
    /// Skips tick emission if paused or if this whole second was already emitted.
    @discardableResult
    public func processTick(
        at elapsed: TimeInterval,
        distanceMeters: Double? = nil,
        isPaused pausedOverride: Bool? = nil
    ) async -> (events: [PacingEvent], display: PacingDisplayState)? {
        let tickIsPaused = pausedOverride ?? isPaused
        guard !tickIsPaused else { return nil }

        let currentSecond = Int(elapsed)
        guard currentSecond > lastEmittedSecond, currentSecond >= 0 else { return nil }
        lastEmittedSecond = currentSecond
        latestElapsedSeconds = elapsed

        if let distanceMeters {
            cumulativeDistanceMeters = max(cumulativeDistanceMeters, distanceMeters)
            latestDistanceMeters = cumulativeDistanceMeters
        }

        let tick = TelemetryTick(
            elapsedSeconds: elapsed,
            heartRateBPM: TelemetryStalenessPolicy.validValue(
                heartRate.value,
                sampleTimestamp: heartRate.timestamp,
                currentElapsed: elapsed,
                maxAgeSeconds: TelemetryStalenessPolicy.liveWorkoutMaxSampleAgeSeconds
            ),
            speedMetersPerSecond: TelemetryStalenessPolicy.validValue(
                speed.value,
                sampleTimestamp: speed.timestamp,
                currentElapsed: elapsed,
                maxAgeSeconds: TelemetryStalenessPolicy.liveWorkoutMaxSampleAgeSeconds
            ),
            powerWatts: TelemetryStalenessPolicy.validValue(
                power.value,
                sampleTimestamp: power.timestamp,
                currentElapsed: elapsed
            ),
            cadenceSPM: TelemetryStalenessPolicy.validValue(
                pedometerCadence.value,
                sampleTimestamp: pedometerCadence.timestamp,
                currentElapsed: elapsed,
                maxAgeSeconds: TelemetryStalenessPolicy.liveWorkoutMaxSampleAgeSeconds
            ),
            imuCadenceSPM: TelemetryStalenessPolicy.validValue(
                imuCadence.value,
                sampleTimestamp: imuCadence.timestamp,
                currentElapsed: elapsed
            ),
            groundContactTimeMs: TelemetryStalenessPolicy.validValue(
                groundContactTime.value,
                sampleTimestamp: groundContactTime.timestamp,
                currentElapsed: elapsed
            ),
            verticalOscillationCm: TelemetryStalenessPolicy.validValue(
                verticalOscillation.value,
                sampleTimestamp: verticalOscillation.timestamp,
                currentElapsed: elapsed
            ),
            strideLengthMeters: TelemetryStalenessPolicy.validValue(
                strideLength.value,
                sampleTimestamp: strideLength.timestamp,
                currentElapsed: elapsed
            ),
            gradeFraction: TelemetryStalenessPolicy.validValue(
                gradeFraction.value,
                sampleTimestamp: gradeFraction.timestamp,
                currentElapsed: elapsed
            ),
            totalDistanceMeters: distanceMeters ?? (cumulativeDistanceMeters > 0 ? cumulativeDistanceMeters : nil),
            isPaused: tickIsPaused
        )

        let preTickSegment = currentSegmentSnapshot()
        let result = core.ingest(tick)
        self.latestDisplayState = result.display
        updateSegmentBoundaryIfNeeded(at: currentSecond)
        var finalEvents = result.events

        if let pre = preTickSegment, didSegmentEnd(from: pre.index, events: result.events) {
            recordEndedSegmentIfNeeded(
                segmentIndex: pre.index,
                role: pre.segment.role,
                drillId: pre.segment.drillId,
                endedAt: Date(),
                targetCadenceBand: pre.segment.targetCadenceBand ?? pre.segment.targetCadenceSPM.map { "\($0)" }
            )
        }

        let useMetric = UserDefaults.standard.object(forKey: "useMetricSystem") as? Bool
            ?? (Locale.current.measurementSystem == .metric)
        let splitUnitMeters = useMetric ? 1000.0 : 1609.344
        while cumulativeDistanceMeters >= Double(lastCompletedSplit + 1) * splitUnitMeters {
            lastCompletedSplit += 1
            let splitDuration = elapsed - lastSplitElapsed
            let fallbackKmPace = result.display.filteredPaceSecondsPerKm ?? 300
            let fallbackSplitPace = useMetric
                ? fallbackKmPace
                : Int((Double(fallbackKmPace) * 1.609344).rounded())
            let splitPace = splitDuration > 0 ? Int(splitDuration) : fallbackSplitPace
            lastSplitElapsed = elapsed
            let splitEvent = PacingEvent.splitMilestone(
                splitIndex: lastCompletedSplit,
                splitPaceSecondsPerKm: splitPace
            )
            finalEvents.append(splitEvent)
        }

        if !finalEvents.isEmpty {
            logger.debug("Cue gating [sec=\(currentSecond)]: emitted \(finalEvents.count) event(s): \(finalEvents.map { String(describing: $0) }.joined(separator: ", "))")
        } else {
            let suppressionReason: String = {
                if result.display.isCalibrating {
                    let calRemaining = result.display.calibrationProgress.map { "\(Int((1.0 - $0) * 100))% remaining" } ?? "in progress"
                    return "calibrating (\(calRemaining), \(result.display.calibrationProgressFormatted))"
                } else if result.display.refractorySecondsRemaining > 0 {
                    return "refractory period active (\(result.display.refractorySecondsRemaining)s remaining)"
                } else if result.display.deviation == .onTarget {
                    return "on target (\(result.display.deviationTitle))"
                } else if core.location == .indoor {
                    return "indoor pace cue suppressed (\(result.display.deviationTitle), status: \(result.display.biometricStatusLabel))"
                } else {
                    return "drift debounce/cooldown active (\(result.display.deviationTitle))"
                }
            }()
            if currentSecond % 5 == 0 || currentSecond <= 1 {
                logger.debug("Cue gating [sec=\(currentSecond)]: cues suppressed — reason: \(suppressionReason)")
            }
        }

        let effectiveCadence = result.display.filteredCadenceSPM ?? pedometerCadence.value.map { Int($0) }
        let effectiveHeartRate = result.display.filteredHeartRateBPM ?? heartRate.value.map { Int($0) }
        let effectivePace = result.display.filteredPaceSecondsPerKm

        trackAccumulator.recordSample(
            elapsedSeconds: currentSecond,
            distanceMeters: cumulativeDistanceMeters,
            paceSecondsPerKm: effectivePace,
            heartRateBPM: effectiveHeartRate,
            cadenceSPM: effectiveCadence,
            targetPaceSecondsPerKm: result.display.targetPaceSecondsPerKm
        )

        let trackSnapshot = makeSnapshot(
            SnapshotRequest(
                display: result.display,
                totalDistanceMeters: cumulativeDistanceMeters,
                elapsedSeconds: currentSecond,
                cadenceSPM: effectiveCadence,
                isCalibrating: result.display.isCalibrating,
                isPaused: isPaused,
                useMetricSystem: useMetric
            )
        )
        self.latestTrackSnapshot = trackSnapshot

        let currentLapCount = trackAccumulator.completedLapSplits.count
        let lapJustCompleted = currentLapCount > lastCompletedLapCount
        let timeSinceTrajectory = currentSecond - lastTrajectoryEmittedSecond
        let shouldEmitTrajectory = lapJustCompleted || timeSinceTrajectory >= 10 || lastTrajectoryEmittedSecond < 0

        let trajectorySummary: LiveTrajectorySummary?
        if shouldEmitTrajectory {
            lastCompletedLapCount = currentLapCount
            lastTrajectoryEmittedSecond = currentSecond
            let summary = trackAccumulator.makeTrajectorySummary(
                targetPaceSecondsPerKm: result.display.targetPaceSecondsPerKm
            )
            self.latestTrajectorySummary = summary
            trajectorySummary = summary
        } else {
            trajectorySummary = nil
        }

        await publishEventsAndDisplay(
            events: finalEvents,
            display: result.display,
            trackSnapshot: trackSnapshot,
            trajectorySummary: trajectorySummary
        )
        return (events: finalEvents, display: result.display)
    }

    // MARK: - Segment & Feedback Dispatch Helpers

    private func currentSegmentSnapshot() -> (index: Int, segment: PrescribedSegment)? {
        guard let cursor = core.sessionPlanCursor,
              !cursor.isComplete,
              let plan = core.activeSessionPlan,
              cursor.segmentIndex >= 0,
              cursor.segmentIndex < plan.segments.count else {
            return nil
        }
        return (cursor.segmentIndex, plan.segments[cursor.segmentIndex])
    }

    private func didSegmentEnd(from previousIndex: Int, events: [PacingEvent]) -> Bool {
        let transitioned = events.contains { event in
            switch event {
            case .segmentTransition, .sessionPlanComplete:
                return true
            default:
                return false
            }
        }
        if transitioned { return true }
        guard let cursor = core.sessionPlanCursor else { return false }
        return cursor.isComplete || cursor.segmentIndex != previousIndex
    }

    private func recordEndedSegmentIfNeeded(
        segmentIndex: Int,
        role: SegmentRole,
        drillId: String?,
        endedAt: Date,
        targetCadenceBand: String? = nil
    ) {
        guard !finalizedSegmentIndices.contains(segmentIndex) else { return }
        finalizedSegmentIndices.insert(segmentIndex)
        pendingCompletedSegments.append(
            CompletedSegmentInfo(
                segmentIndex: segmentIndex,
                role: role,
                drillId: drillId,
                endedAt: endedAt,
                targetCadenceBand: targetCadenceBand
            )
        )
    }

    private func publishEventsAndDisplay(
        events: [PacingEvent],
        display: PacingDisplayState,
        trackSnapshot: LiveTrackSnapshot? = nil,
        trajectorySummary: LiveTrajectorySummary? = nil
    ) async {
        let resolvedTrack: LiveTrackSnapshot
        if let trackSnapshot {
            resolvedTrack = trackSnapshot
        } else {
            let useMetric = UserDefaults.standard.object(forKey: "useMetricSystem") as? Bool
                ?? (Locale.current.measurementSystem == .metric)
            let currentSecond = max(0, Int(latestElapsedSeconds))
            let effectiveCadence = display.filteredCadenceSPM ?? pedometerCadence.value.map { Int($0) }
            let snapshot = makeSnapshot(
                SnapshotRequest(
                    display: display,
                    totalDistanceMeters: cumulativeDistanceMeters,
                    elapsedSeconds: currentSecond,
                    cadenceSPM: effectiveCadence,
                    isCalibrating: display.isCalibrating,
                    isPaused: isPaused,
                    useMetricSystem: useMetric
                )
            )
            self.latestTrackSnapshot = snapshot
            resolvedTrack = snapshot
        }

        if let vm = viewModel {
            #if DEBUG
            let suppressFeedback = windTunnelSuppressFeedback
            #else
            let suppressFeedback = false
            #endif
            await vm.update(
                events: events,
                display: display,
                trackSnapshot: resolvedTrack,
                trajectorySummary: trajectorySummary,
                suppressFeedback: suppressFeedback
            )
            if !suppressFeedback {
                let paused = self.isPaused
                await MainActor.run {
                    if paused {
                        FeedbackDispatcher.shared.pauseTactileTicker()
                    } else {
                        FeedbackDispatcher.shared.updateTactileCue(display.activeTactileCue)
                    }
                }
            }
        } else {
            #if DEBUG
            if !windTunnelSuppressFeedback {
                let activeCue = self.isPaused ? nil : display.activeTactileCue
                await MainActor.run {
                    FeedbackDispatcher.shared.dispatch(events: events, activeTactileCue: activeCue)
                }
            }
            #else
            let activeCue = self.isPaused ? nil : display.activeTactileCue
            await MainActor.run {
                FeedbackDispatcher.shared.dispatch(events: events, activeTactileCue: activeCue)
            }
            #endif
        }
    }

    // MARK: - Post-Run Debrief & Track Finalization

    /// Builds a deterministic, unit-aware post-run debrief summary from the core engine.
    public func buildRunDebrief(
        elapsedSeconds: TimeInterval,
        totalDistanceMeters: Double?,
        useMetricSystem: Bool
    ) -> WatchRunDebrief {
        let finalElapsed = elapsedSeconds > 0 ? elapsedSeconds : latestElapsedSeconds
        let finalDistance = totalDistanceMeters ?? latestDistanceMeters ?? cumulativeDistanceMeters
        return core.buildRunDebrief(
            elapsedSeconds: finalElapsed,
            totalDistanceMeters: finalDistance,
            useMetricSystem: useMetricSystem
        )
    }

    /// Produces the final trajectory summary upon workout completion.
    public func finalizeTrajectorySummary() -> LiveTrajectorySummary {
        let targetPace = latestDisplayState?.targetPaceSecondsPerKm
        let summary = trackAccumulator.makeTrajectorySummary(targetPaceSecondsPerKm: targetPace)
        self.latestTrajectorySummary = summary
        return summary
    }

    /// Produces the final track snapshot upon workout completion.
    public func finalizeTrackSnapshot(
        elapsedSeconds: TimeInterval,
        totalDistanceMeters: Double?,
        useMetricSystem: Bool
    ) -> LiveTrackSnapshot {
        let finalDistance = totalDistanceMeters ?? latestDistanceMeters ?? cumulativeDistanceMeters
        let finalElapsed = elapsedSeconds > 0 ? Int(elapsedSeconds) : Int(latestElapsedSeconds)
        let activeRole = currentSegmentSnapshot()?.segment.role
        let ghostElapsed = activeRole != nil ? max(0, finalElapsed - segmentStartElapsedSeconds) : finalElapsed
        let ghostDist = activeRole != nil ? max(0.0, finalDistance - segmentStartDistanceMeters) : finalDistance
        let display = latestDisplayState
        let finalSnapshot = trackAccumulator.makeTrackSnapshot(
            totalDistanceMeters: finalDistance,
            elapsedSeconds: finalElapsed,
            cadenceSPM: display?.filteredCadenceSPM,
            targetPaceSecondsPerKm: display?.targetPaceSecondsPerKm,
            isCalibrating: false,
            isPaused: false,
            isCompleted: true,
            statusToken: display?.biometricStatusToken ?? .neutral,
            useMetricSystem: useMetricSystem,
            isIndoor: core.location == .indoor,
            ghostElapsedSeconds: ghostElapsed,
            ghostDistanceMeters: ghostDist,
            activeStepLabel: display?.activeStepLabel,
            activeStepRemainingFormatted: display?.activeStepRemainingFormatted,
            activeTargetCadenceSPM: display?.activeTargetCadenceSPM,
            indoorAnchorLabel: display.map { resolveAnchorLabel(for: $0) },
            elapsedFormatted: display?.elapsedTimeFormatted ?? LiveTrackCalculator.formatDuration(seconds: finalElapsed)
        )
        self.latestTrackSnapshot = finalSnapshot
        return finalSnapshot
    }

    /// Creates an initial track snapshot before first tick processing.
    public func makeInitialTrackSnapshot(
        targetPaceSecondsPerKm: Int?,
        useMetricSystem: Bool
    ) -> LiveTrackSnapshot {
        let display = core.currentDisplayState()
        self.latestDisplayState = display
        let initial = makeSnapshot(
            SnapshotRequest(
                display: display,
                totalDistanceMeters: 0.0,
                elapsedSeconds: 0,
                cadenceSPM: nil,
                targetPaceOverride: display.targetPaceSecondsPerKm ?? targetPaceSecondsPerKm,
                isCalibrating: display.isCalibrating,
                isPaused: false,
                useMetricSystem: useMetricSystem
            )
        )
        self.latestTrackSnapshot = initial
        return initial
    }

    // MARK: - Track Snapshot & Segment Boundary Helpers

    private struct SnapshotRequest {
        let display: PacingDisplayState
        let totalDistanceMeters: Double
        let elapsedSeconds: Int
        let cadenceSPM: Int?
        var targetPaceOverride: Int?
        let isCalibrating: Bool
        let isPaused: Bool
        let useMetricSystem: Bool
    }

    private func updateSegmentBoundaryIfNeeded(at elapsedSeconds: Int) {
        let activeRole = currentSegmentSnapshot()?.segment.role
        if activeRole != lastActiveSegmentRole {
            lastActiveSegmentRole = activeRole
            segmentStartElapsedSeconds = elapsedSeconds
            segmentStartDistanceMeters = cumulativeDistanceMeters
        }
    }

    private func resolveAnchorLabel(for display: PacingDisplayState) -> String {
        if display.isCalibrating {
            return display.biometricStatusLabel
        }
        if let targetCadence = display.targetCadenceSPM, targetCadence > 0 {
            return "\(targetCadence) SPM"
        }
        if let ceiling = core.targetHRZoneCeilingBPM, ceiling > 0 {
            return "<\(ceiling) BPM"
        }
        return display.biometricStatusLabel
    }

    private func makeSnapshot(_ request: SnapshotRequest) -> LiveTrackSnapshot {
        let activeRole = currentSegmentSnapshot()?.segment.role
        let ghostElapsed = activeRole != nil
            ? max(0, request.elapsedSeconds - segmentStartElapsedSeconds)
            : request.elapsedSeconds
        let ghostDist = activeRole != nil
            ? max(0.0, request.totalDistanceMeters - segmentStartDistanceMeters)
            : request.totalDistanceMeters

        return trackAccumulator.makeTrackSnapshot(
            totalDistanceMeters: request.totalDistanceMeters,
            elapsedSeconds: request.elapsedSeconds,
            cadenceSPM: request.cadenceSPM,
            targetPaceSecondsPerKm: request.targetPaceOverride ?? request.display.targetPaceSecondsPerKm,
            isCalibrating: request.isCalibrating,
            isPaused: request.isPaused,
            statusToken: request.display.biometricStatusToken,
            useMetricSystem: request.useMetricSystem,
            isIndoor: core.location == .indoor,
            ghostElapsedSeconds: ghostElapsed,
            ghostDistanceMeters: ghostDist,
            activeStepLabel: request.display.activeStepLabel,
            activeStepRemainingFormatted: request.display.activeStepRemainingFormatted,
            activeTargetCadenceSPM: request.display.activeTargetCadenceSPM,
            indoorAnchorLabel: resolveAnchorLabel(for: request.display),
            elapsedFormatted: request.display.elapsedTimeFormatted
        )
    }

    #if DEBUG
    /// Injects a deterministic Wind Tunnel telemetry tick directly through `processTick`, bypassing sensor hardware.
    public func ingestWindTunnelTick(
        _ tick: TelemetryTick,
        totalDistanceMeters: Double,
        suppressAudioFeedback: Bool = true
    ) async -> (
        events: [PacingEvent],
        display: PacingDisplayState,
        trackSnapshot: LiveTrackSnapshot,
        trajectorySummary: LiveTrajectorySummary?,
        segmentTitle: String?,
        segmentIndexLabel: String?,
        segmentRemainingSeconds: Int?
    )? {
        windTunnelSuppressFeedback = suppressAudioFeedback
        if let hr = tick.heartRateBPM { updateHeartRate(hr, at: tick.elapsedSeconds) }
        if let sp = tick.speedMetersPerSecond { updateSpeed(sp, at: tick.elapsedSeconds) }
        if let pw = tick.powerWatts { updatePower(pw, at: tick.elapsedSeconds) }
        if let sl = tick.strideLengthMeters { updateStrideLength(sl, at: tick.elapsedSeconds) }
        if let gct = tick.groundContactTimeMs { updateGroundContactTime(gct, at: tick.elapsedSeconds) }
        if let vo = tick.verticalOscillationCm { updateVerticalOscillation(vo, at: tick.elapsedSeconds) }
        if let cad = tick.cadenceSPM { updatePedometerCadence(cad, at: tick.elapsedSeconds) }
        if let imu = tick.imuCadenceSPM { updateIMUCadence(imu, at: tick.elapsedSeconds) }
        if let grade = tick.gradeFraction { updateGradeFraction(grade, at: tick.elapsedSeconds) }

        guard let tickResult = await processTick(
            at: tick.elapsedSeconds,
            distanceMeters: totalDistanceMeters,
            isPaused: tick.isPaused
        ) else {
            return nil
        }

        let snap = latestTrackSnapshot ?? makeSnapshot(
            SnapshotRequest(
                display: tickResult.display,
                totalDistanceMeters: totalDistanceMeters,
                elapsedSeconds: Int(tick.elapsedSeconds),
                cadenceSPM: tickResult.display.filteredCadenceSPM,
                isCalibrating: tickResult.display.isCalibrating,
                isPaused: tick.isPaused,
                useMetricSystem: UserDefaults.standard.object(forKey: "useMetricSystem") as? Bool ?? true
            )
        )

        return (
            events: tickResult.events,
            display: tickResult.display,
            trackSnapshot: snap,
            trajectorySummary: latestTrajectorySummary,
            segmentTitle: tickResult.display.segmentTitle,
            segmentIndexLabel: tickResult.display.segmentIndexLabel,
            segmentRemainingSeconds: tickResult.display.segmentRemainingSeconds
        )
    }

    public func currentAdaptiveLocation() -> PacingLocation {
        core.location
    }
    #endif
}
