import Foundation
import SwiftData
import RunalystCore

/// Represents a day in the weekly microcycle lookahead horizon.
struct MicrocycleDay: Identifiable, Sendable, Equatable {
    let id: String
    let dayLabel: String       // e.g. "Tomorrow", "Thu", "Fri", "Sat", "Sun"
    let sessionTitle: String   // e.g. "4x800m Threshold", "6 mi Easy Run", "Rest Day", "10x1 min Hill Repeats", "Long Run 13 mi"
    let iconName: String       // e.g. "flag.fill", "tree.fill", "bed.double.fill", "mountain.2.fill", "figure.run"
    let isRestDay: Bool
    var date: Date?
    var plannedSession: PlannedSession?
}

/// Pure, date-addressable planned training session.
public struct PlannedSession: Sendable, Equatable, Codable {
    public enum Kind: String, Sendable, Codable {
        case run
        case rest
    }
    public let kind: Kind
    public let intent: DailySessionIntent
    public let title: String
    public let minutesLow: Int
    public let minutesHigh: Int
    public let paceBand: String?
    public let hrCap: String?
    public let cadenceFloor: Int?
    public let primerTitle: String?
    public let adjustmentTriggers: [String]
    public let provisional: Bool

    public init(
        kind: Kind = .run,
        intent: DailySessionIntent? = nil,
        title: String,
        minutesLow: Int,
        minutesHigh: Int,
        paceBand: String? = nil,
        hrCap: String? = nil,
        cadenceFloor: Int? = nil,
        primerTitle: String? = nil,
        adjustmentTriggers: [String] = [],
        provisional: Bool = false
    ) {
        let resolvedIntent = intent ?? (kind == .rest ? .fullRest : .train)
        self.intent = resolvedIntent
        self.kind = resolvedIntent == .fullRest ? .rest : .run
        self.title = title
        self.minutesLow = minutesLow
        self.minutesHigh = minutesHigh
        self.paceBand = paceBand
        self.hrCap = hrCap
        self.cadenceFloor = cadenceFloor
        self.primerTitle = primerTitle
        self.adjustmentTriggers = adjustmentTriggers
        self.provisional = provisional
    }
}

/// Structured multi-part prescribed session synthesized deterministically.
struct PrescribedDailySession: Sendable, Equatable {
    let targetGoal: String
    let sessionTitle: String
    var durationBand: String
    let paceBand: String
    let hrCap: String
    let cadenceFloor: Int
    let groundedRationale: String
    let readinessStateText: String
    let readinessTriggerLead: String?
    let primerDrillId: PreRunDrillId
    let primerDrillTitle: String
    let primerTargetCadence: String
    let primerWorkDescription: String
    let primerPhasesDuration: String
    let isTrimmed: Bool
    let microcycle: [MicrocycleDay]
    var mainSessionTemplateId: PreRunDrillId = .zone2Run
    var mainRunDurationMinutes: Int = 30
    var primerDurationMinutes: Int = 10
    var completedPrimerRun: RunRecordSnapshot?
    var intent: DailySessionIntent = .train
    var isRestDay: Bool {
        intent == .fullRest
    }
    var dayLabel: String?
    var isToday: Bool = false
    var readinessState: ReadinessState = .productive
    var athleteBaselineCadence: Int?
    var paceRange: PaceRange?

    /// Total planned duration for the entire workout (Primer + Main Run).
    var totalDurationMinutes: Int {
        if intent == .fullRest { return 0 }
        return primerDurationMinutes + mainRunDurationMinutes
    }

    /// Remaining duration left to run today (drops primer once completed).
    var remainingDurationMinutes: Int {
        if intent == .fullRest { return 0 }
        let activePrimer = (completedPrimerRun != nil) ? 0 : primerDurationMinutes
        return activePrimer + mainRunDurationMinutes
    }

    init(
        targetGoal: String,
        sessionTitle: String,
        durationBand: String,
        paceBand: String,
        hrCap: String,
        cadenceFloor: Int,
        groundedRationale: String,
        readinessStateText: String,
        readinessTriggerLead: String? = nil,
        primerDrillId: PreRunDrillId,
        primerDrillTitle: String,
        primerTargetCadence: String,
        primerWorkDescription: String,
        primerPhasesDuration: String,
        isTrimmed: Bool,
        microcycle: [MicrocycleDay],
        mainSessionTemplateId: PreRunDrillId = .zone2Run,
        mainRunDurationMinutes: Int = 30,
        primerDurationMinutes: Int? = nil,
        completedPrimerRun: RunRecordSnapshot? = nil,
        intent: DailySessionIntent? = nil,
        isRestDay: Bool? = nil,
        dayLabel: String? = nil,
        isToday: Bool = false,
        readinessState: ReadinessState = .productive,
        athleteBaselineCadence: Int? = nil,
        paceRange: PaceRange? = nil
    ) {
        self.targetGoal = targetGoal
        self.sessionTitle = sessionTitle
        self.durationBand = durationBand
        self.paceBand = paceBand
        self.hrCap = hrCap
        self.cadenceFloor = cadenceFloor
        self.groundedRationale = groundedRationale
        self.readinessStateText = readinessStateText
        self.readinessTriggerLead = readinessTriggerLead
        self.primerDrillId = primerDrillId
        self.primerDrillTitle = primerDrillTitle
        self.primerTargetCadence = primerTargetCadence
        self.primerWorkDescription = primerWorkDescription
        self.primerPhasesDuration = primerPhasesDuration
        self.isTrimmed = isTrimmed
        self.microcycle = microcycle
        self.mainSessionTemplateId = mainSessionTemplateId
        self.mainRunDurationMinutes = mainRunDurationMinutes
        self.completedPrimerRun = completedPrimerRun
        if let intent {
            self.intent = intent
        } else if let isRestDay, isRestDay {
            self.intent = .fullRest
        } else {
            self.intent = .train
        }

        if let primerDurationMinutes {
            self.primerDurationMinutes = primerDurationMinutes
        } else if self.intent == .fullRest {
            self.primerDurationMinutes = 0
        } else {
            if primerPhasesDuration.contains("15") {
                self.primerDurationMinutes = 15
            } else if primerPhasesDuration.contains("12") {
                self.primerDurationMinutes = 12
            } else if primerPhasesDuration.contains("10") {
                self.primerDurationMinutes = 10
            } else if primerPhasesDuration.contains("7") || primerPhasesDuration.contains("8") {
                self.primerDurationMinutes = 8
            } else if primerPhasesDuration.contains("5") {
                self.primerDurationMinutes = 5
            } else {
                self.primerDurationMinutes = primerDrillId.defaultDuration.rawValue
            }
        }

        self.dayLabel = dayLabel
        self.isToday = isToday
        self.readinessState = readinessState
        self.athleteBaselineCadence = athleteBaselineCadence
        self.paceRange = paceRange
    }

    /// Resolves the canonical readiness state deterministically from explicit state or status text.
    var resolvedReadinessState: ReadinessState {
        if readinessState != .productive {
            return readinessState
        }
        if readinessStateText.localizedCaseInsensitiveContains("Deload") {
            return .deload
        }
        if isTrimmed || readinessStateText.localizedCaseInsensitiveContains("Fatigue") || readinessStateText.localizedCaseInsensitiveContains("Recovery") {
            return .acuteFatigue
        }
        return .productive
    }

    /// Backwards compatibility alias for code expecting `mainRunDrillId`.
    var mainRunDrillId: PreRunDrillId {
        get { mainSessionTemplateId }
        set { mainSessionTemplateId = newValue }
    }

    /// Pure presentation coherence adapter forwarding prescription dimensions to `RunalystCore`.
    var directivePresentation: SessionDirectivePresentation {
        SessionDirectivePresentation(
            intent: intent,
            sessionTitle: sessionTitle,
            durationBand: durationBand,
            paceBand: paceBand,
            hrCap: hrCap,
            groundedRationale: groundedRationale
        )
    }

    /// Converts this prescribed daily session into a pure `PlannedSessionSpec` for RunalystCore and watch calibration.
    public func toPlannedSessionSpec() -> PlannedSessionSpec {
        let minutes = isRestDay ? 0 : (completedPrimerRun != nil ? remainingDurationMinutes : totalDurationMinutes)
        return PlannedSessionSpec(
            kind: isRestDay ? "rest" : "run",
            intent: intent,
            title: sessionTitle,
            minutesLow: minutes,
            minutesHigh: minutes,
            paceBand: isRestDay ? nil : paceBand,
            hrCap: hrCap,
            cadenceFloor: cadenceFloor > 0 ? cadenceFloor : nil,
            primerTitle: isRestDay ? nil : primerDrillTitle,
            adjustmentTriggers: isTrimmed ? ["readiness_adjusted"] : [],
            provisional: false
        )
    }
}

/// Lightweight snapshot of today's completed run for thread safety and fast rendering.
struct RunRecordSnapshot: Identifiable, Sendable, Equatable {
    let id: UUID
    let date: Date
    let workoutType: String
    let durationFormatted: String
    let distanceFormatted: String
    let letterGrade: String
    let isIndoor: Bool
    var isPrimerDrill: Bool = false
    var additionalCompletedRuns: [RunRecordSnapshot] = []
    var sourceRunRecordID: UUID?

    /// Returns the completed primer snapshot surfaced within today's completed session, if any.
    var completedPrimerRun: RunRecordSnapshot? {
        if isPrimerDrill { return self }
        return additionalCompletedRuns.first(where: \.isPrimerDrill)
    }

    /// All workouts completed today in chronological order (e.g. Pre-Run Primer followed by Main Run).
    var allCompletedRunsToday: [RunRecordSnapshot] {
        guard !additionalCompletedRuns.isEmpty else { return [self] }
        var strippedSelf = self
        strippedSelf.additionalCompletedRuns = []
        return ([strippedSelf] + additionalCompletedRuns).sorted { $0.date < $1.date }
    }
}

/// The runner's daily session state machine.
enum DailyTrainingState: Sendable, Equatable {
    case preRun(session: PrescribedDailySession)
    case completedToday(
        completedRun: RunRecordSnapshot,
        tomorrowSession: PrescribedDailySession
    )

    public var completedPrimerRun: RunRecordSnapshot? {
        switch self {
        case .preRun(let session):
            return session.completedPrimerRun
        case .completedToday(let completedRun, _):
            return completedRun.completedPrimerRun
        }
    }

    public var activeSession: PrescribedDailySession {
        switch self {
        case .preRun(let session):
            return session
        case .completedToday(_, let tomorrow):
            return tomorrow
        }
    }

    public var upcomingMicrocycle: [MicrocycleDay] {
        activeSession.microcycle
    }

    public var isTodayCompleted: Bool {
        switch self {
        case .preRun:
            return false
        case .completedToday:
            return true
        }
    }

    public var todaySession: PrescribedDailySession? {
        switch self {
        case .preRun(let session):
            return session
        case .completedToday:
            return nil
        }
    }

    public var tomorrowSession: PrescribedDailySession? {
        switch self {
        case .preRun:
            return nil
        case .completedToday(_, let tomorrow):
            return tomorrow
        }
    }
}

/// Swift Deterministic Session Synthesis Engine.
/// Single source of truth powering the dedicated Workouts tab, Dashboard Directive card, and AI Coach state.
enum SessionSynthesisEngine {

    /// Pure, deterministic calculation of target cadence band for a pre-run primer
    /// decoupled from goal-specific branching (enforcing 3NF parameterization).
    public static func targetCadenceBand(
        for primer: PreRunDrillId,
        state: ReadinessState,
        baseCadence: Int
    ) -> String {
        let corePrimer = PrimerDrillKey(identifier: primer.rawValue) ?? .strides
        return SessionSynthesisCore.targetCadenceBand(
            for: corePrimer,
            isAcuteFatigue: state == .acuteFatigue,
            isDeload: state == .deload,
            baseCadence: baseCadence
        )
    }

    /// Derives calibrated heart rate zone ceilings from bucketed telemetry in historical runs.
    /// Strictly obeys the Reverse Air-Gap: returns nil when only fallback thresholds are available.
    public static func calibratedCeilings(from runRecords: [RunRecord], now: Date = Date()) -> CalibratedZoneCeilings? {
        let buckets = runRecords.filter { !$0.isDeleted }.flatMap { $0.subRunCalibrationBuckets() }
        guard !buckets.isEmpty else { return nil }
        let cachedRHR = UserDefaults.standard.array(forKey: "cachedRestingHRSamples") as? [Double] ?? []
        let cachedAge = UserDefaults.standard.integer(forKey: "runnerAge")
        let profile = AthleteCalibrationCore.makeProfile(
            buckets: buckets,
            restingHRSamples: cachedRHR,
            age: cachedAge > 0 ? cachedAge : nil,
            windowEnd: now
        )
        guard !profile.isFallback else { return nil }
        return profile.zoneCeilings()
    }

    /// Derives calibrated heart rate zone ceilings for a single run record by querying historical runs from its ModelContext.
    @MainActor
    public static func calibratedCeilings(for runRecord: RunRecord, now: Date = Date()) -> CalibratedZoneCeilings? {
        if let context = runRecord.modelContext {
            let descriptor = FetchDescriptor<RunRecord>()
            let runs = (try? context.fetch(descriptor)) ?? [runRecord]
            return calibratedCeilings(from: runs, now: now)
        }
        return calibratedCeilings(from: [runRecord], now: now)
    }

    /// Determines whether a workout recorded today is strictly a short pre-run primer drill
    /// rather than the day's main aerobic or quality run.
    @MainActor
    static func isShortPrimerWorkout(_ run: RunRecord) -> Bool {
        run.isPrimerWorkout
    }

    /// Determines whether the runner submitted subjective distress, pain, or "too hard" feedback within the trailing 48 hours.
    @MainActor
    static func hasRecentSubjectiveFeedback(runRecords: [RunRecord], now: Date = Date()) -> Bool {
        let cutoff = now.addingTimeInterval(-48 * 3600)

        // 1. Check RunRecord tags for explicit distress, pain, or excessive effort
        let hasDistressTag = runRecords.contains { run in
            guard !run.isDeleted && run.date >= cutoff && run.date <= now else { return false }
            return run.tags.contains { tag in
                let lower = tag.lowercased()
                return lower.contains("pain")
                    || lower.contains("distress")
                    || lower.contains("toohard")
                    || lower.contains("too hard")
                    || lower.contains("injury")
                    || lower.contains("subjectivedistress")
            }
        }
        if hasDistressTag { return true }

        // 2. Query SwiftData ModelContext for recent TrainingCorrection effort/pain overrides
        if let context = runRecords.first(where: { $0.modelContext != nil })?.modelContext {
            let descriptor = FetchDescriptor<TrainingCorrection>()
            if let corrections = try? context.fetch(descriptor) {
                let hasDistressCorrection = corrections.contains { correction in
                    guard correction.createdAt >= cutoff && correction.createdAt <= now else { return false }
                    let label = correction.correctedLabel.lowercased()
                    let orig = correction.originalLabel.lowercased()
                    let isPainOrHard = label.contains("pain")
                        || label.contains("too hard")
                        || label.contains("distress")
                        || label.contains("injury")
                    let isQualityDowngrade = (orig.contains("interval") || orig.contains("tempo") || orig.contains("surge"))
                        && (label.contains("recovery") || label.contains("easy"))
                    return isPainOrHard || isQualityDowngrade
                }
                if hasDistressCorrection { return true }
            }
        }

        return false
    }

    /// Canonical predicate determining whether completed runs on a calendar day satisfy the day's training session.
    /// An athlete completes today's training if they log a primary non-primer run of >= 20 min (1200s),
    /// or achieve a cumulative workout volume of >= 30 min (1800s).
    @MainActor
    public static func isWorkoutDayComplete(runs: [RunRecord]) -> Bool {
        let active = runs.filter { !$0.isDeleted }
        let partitioned = active.flatMap { $0.toPartitionedSynthesisSamples() }
        return SessionSynthesisCore.isWorkoutDayComplete(runs: partitioned)
    }

    /// Synthesizes the athlete's daily state machine deterministically and publishes today's unified Watch context.
    @MainActor
    static func evaluateDailyState(
        runRecords: [RunRecord],
        activeGoal: String = "Base Building",
        experienceLevel: String = "Intermediate",
        useMetric: Bool = true,
        userHeightCm: Double = 175.0,
        subjectiveDistress: Bool = false,
        isIndoorPreferred: Bool? = nil,
        forceWatchTransfer: Bool = false,
        now: Date = Date()
    ) -> DailyTrainingState {
        let context = SynthesisContext(
            activeGoal: activeGoal,
            experienceLevel: experienceLevel,
            useMetric: useMetric,
            userHeightCm: userHeightCm,
            now: now
        )
        let (resolvedState, effectiveDistress) = synthesizeDailyStateSnapshot(
            runRecords: runRecords,
            context: context,
            subjectiveDistress: subjectiveDistress
        )

        let readinessHint = buildWatchReadinessHint(
            runRecords: runRecords,
            userHeightCm: userHeightCm,
            subjectiveDistress: effectiveDistress,
            now: now
        )
        WatchCalibrationBridge.shared.publishContext(
            runs: runRecords,
            spec: resolvedState.todaySession?.toPlannedSessionSpec(),
            subjectiveDistress: effectiveDistress,
            now: now,
            isIndoorPreferred: isIndoorPreferred,
            readinessHint: readinessHint,
            dailyState: resolvedState,
            forceTransfer: forceWatchTransfer
        )

        return resolvedState
    }

    /// Invalidates cached daily state, re-evaluates today's `DailyTrainingState`,
    /// and force-publishes today's unified `SessionPlan` to Apple Watch immediately.
    @MainActor
    @discardableResult
    static func republishTodaySessionPlan(
        runRecords: [RunRecord],
        activeGoal: String? = nil,
        experienceLevel: String? = nil,
        useMetric: Bool? = nil,
        userHeightCm: Double? = nil,
        isIndoorPreferred: Bool? = nil,
        subjectiveDistress: Bool = false,
        now: Date = Date()
    ) -> DailyTrainingState {
        let defaults = UserDefaults.standard
        let resolvedGoal = activeGoal ?? defaults.string(forKey: "trainingGoal") ?? "Base Building"
        let resolvedMetric = useMetric
            ?? (defaults.object(forKey: "useMetricSystem") as? Bool
                ?? (Locale.current.measurementSystem == .metric))
        let computedProfile: RunnerProfile? = (experienceLevel == nil || userHeightCm == nil)
            ? RunnerProfile.compute(from: runRecords, trainingGoal: resolvedGoal, now: now)
            : nil
        let resolvedExperience = experienceLevel ?? computedProfile?.experienceLevel ?? "Intermediate"
        let resolvedHeight = userHeightCm ?? computedProfile?.userHeightCm ?? 175.0

        DailyTrainingStateStore.shared.invalidate()
        return DailyTrainingStateStore.shared.resolveState(
            runRecords: runRecords,
            activeGoal: resolvedGoal,
            experienceLevel: resolvedExperience,
            useMetric: resolvedMetric,
            userHeightCm: resolvedHeight,
            isIndoorPreferred: isIndoorPreferred,
            subjectiveDistress: subjectiveDistress,
            forceWatchPublish: true,
            now: now
        )
    }

    /// Evaluates today's `DailyTrainingState` using current persisted user preferences without triggering a Watch publish.
    @MainActor
    static func synthesizeDailyStateForWatch(
        runRecords: [RunRecord],
        subjectiveDistress: Bool = false,
        now: Date = Date()
    ) -> (state: DailyTrainingState, effectiveDistress: Bool) {
        let defaults = UserDefaults.standard
        let activeGoal = defaults.string(forKey: "trainingGoal") ?? "Base Building"
        let useMetric = defaults.object(forKey: "useMetricSystem") as? Bool
            ?? (Locale.current.measurementSystem == .metric)
        let profile = RunnerProfile.compute(from: runRecords, trainingGoal: activeGoal, now: now)
        let context = SynthesisContext(
            activeGoal: activeGoal,
            experienceLevel: profile.experienceLevel,
            useMetric: useMetric,
            userHeightCm: profile.userHeightCm,
            now: now
        )
        return synthesizeDailyStateSnapshot(
            runRecords: runRecords,
            context: context,
            subjectiveDistress: subjectiveDistress
        )
    }

    /// Synthesizes today's `DailyTrainingState` and effective subjective distress flag without Watch side effects.
    @MainActor
    private static func synthesizeDailyStateSnapshot(
        runRecords: [RunRecord],
        context: SynthesisContext,
        subjectiveDistress: Bool
    ) -> (state: DailyTrainingState, effectiveDistress: Bool) {
        let now = context.now
        let calendar = Calendar.current
        let todayRuns = runRecords
            .filter { calendar.isDate($0.date, inSameDayAs: now) && !$0.isDeleted }
            .sorted { $0.date < $1.date }

        let feedbackDistress = hasRecentSubjectiveFeedback(runRecords: runRecords, now: now)
        let effectiveDistress = subjectiveDistress || feedbackDistress

        // 1. If today has no completed workouts, remain in .preRun
        let resolvedState: DailyTrainingState = {
            guard !todayRuns.isEmpty else {
                let todaySession = synthesizePreRunPrescription(
                    runRecords: runRecords,
                    activeGoal: context.activeGoal,
                    experienceLevel: context.experienceLevel,
                    useMetric: context.useMetric,
                    userHeightCm: context.userHeightCm,
                    subjectiveDistress: effectiveDistress,
                    now: now
                )
                return .preRun(session: todaySession)
            }

            // 2. If the runner completed a primer or partial run that does not yet satisfy a full day's completion:
            // Keep today's session in .preRun with the primer attached so the runner can start/complete the main run!
            if !isWorkoutDayComplete(runs: todayRuns) {
                let priorRuns = runRecords.filter { !calendar.isDate($0.date, inSameDayAs: now) && !$0.isDeleted }
                var todaySession = synthesizePreRunPrescription(
                    runRecords: priorRuns,
                    activeGoal: context.activeGoal,
                    experienceLevel: context.experienceLevel,
                    useMetric: context.useMetric,
                    userHeightCm: context.userHeightCm,
                    subjectiveDistress: effectiveDistress,
                    now: now
                )
                if let completedPrimer = todayRuns.first(where: { isShortPrimerWorkout($0) })
                    ?? todayRuns.first(where: { ($0.primerSegmentEndOffsetSeconds ?? 0) > 0 })
                    ?? todayRuns.first {
                    if let offset = completedPrimer.primerSegmentEndOffsetSeconds, offset > 0 {
                        let baselineCadence = completedPrimer.computeHistoricalBaselineCadence(in: runRecords)
                        todaySession.completedPrimerRun = buildPrimerSliceSnapshot(
                            from: completedPrimer,
                            primerEndOffset: offset,
                            baselineCadence: baselineCadence,
                            useMetric: context.useMetric
                        )
                        let primerMins = max(1, Int(round(min(completedPrimer.duration, offset) / 60.0)))
                        todaySession.primerDurationMinutes = primerMins
                    } else {
                        todaySession.completedPrimerRun = buildSnapshot(from: completedPrimer, useMetric: context.useMetric)
                        let primerMins = max(1, Int(round(completedPrimer.duration / 60.0)))
                        todaySession.primerDurationMinutes = primerMins
                    }
                    todaySession.durationBand = "\(todaySession.mainRunDurationMinutes) Min"
                }
                return .preRun(session: todaySession)
            }

            // 3. Main Run satisfied: transition to .completedToday and prepare tomorrow's prescription
            if let primaryRun = todayRuns.max(by: { $0.duration < $1.duration }) ?? todayRuns.last {
                let expandedSnapshots = todayRuns.flatMap { run in
                    buildSnapshots(
                        from: run,
                        baselineCadence: run.computeHistoricalBaselineCadence(in: runRecords),
                        useMetric: context.useMetric
                    )
                }
                var primarySnapshot = expandedSnapshots.first(where: {
                    $0.sourceRunRecordID == primaryRun.id && !$0.isPrimerDrill
                }) ?? expandedSnapshots.first(where: {
                    $0.sourceRunRecordID == primaryRun.id
                }) ?? buildSnapshot(from: primaryRun, useMetric: context.useMetric)
                let otherSnapshots = expandedSnapshots.filter { $0.id != primarySnapshot.id }
                primarySnapshot.additionalCompletedRuns = otherSnapshots

                let dailyLoad = SessionSynthesisCore.cumulativeDailyLoad(runsOnDay: todayRuns.map { $0.toSynthesisSample() })
                let tomorrowSession = synthesizeTomorrowPrescription(
                    todayRun: primaryRun,
                    runRecords: runRecords,
                    context: context,
                    cumulativeLoad: dailyLoad,
                    subjectiveDistress: effectiveDistress
                )
                return .completedToday(completedRun: primarySnapshot, tomorrowSession: tomorrowSession)
            }

            // 4. Fallback Pre-Run State
            let todaySession = synthesizePreRunPrescription(
                runRecords: runRecords,
                activeGoal: context.activeGoal,
                experienceLevel: context.experienceLevel,
                useMetric: context.useMetric,
                userHeightCm: context.userHeightCm,
                subjectiveDistress: effectiveDistress,
                now: now
            )
            return .preRun(session: todaySession)
        }()

        return (resolvedState, effectiveDistress)
    }

    /// Builds today's unified `SessionPlan` from a prescribed session via `SessionPlanCore.makePlan`,
    /// using `DrillScheduleCore.schedule` for any pending primer and calibrated HR ceiling & `TrainingZoneCore` pace band for the main run.
    static func makeSessionPlan(
        for session: PrescribedDailySession,
        profile: AthleteCalibrationProfile?,
        readinessHint: WatchReadinessHint? = nil,
        subjectiveDistress: Bool = false,
        location: PacingLocation = .outdoor
    ) -> SessionPlan? {
        guard !session.isRestDay, session.intent != .fullRest else {
            return nil
        }

        let isPrimerCompleted = (session.completedPrimerRun != nil)
        let primerDurationMins = session.isTrimmed
            ? session.primerDrillId.defaultDuration.rawValue
            : DrillScheduleCore.canonicalTemplateMinutes(forRawMinutes: session.primerDurationMinutes)

        let cleanPrimerBand = PreRunDrill.normalizeCadenceTargetString(session.primerTargetCadence)
        let primerTargetSPM: Int? = {
            guard !session.primerDrillId.isHeartRateTargeted else { return nil }
            let nums = cleanPrimerBand
                .components(separatedBy: CharacterSet.decimalDigits.inverted)
                .filter { !$0.isEmpty }
                .compactMap { Int($0) }
            if nums.count >= 2 {
                return (nums[0] + nums[1]) / 2
            }
            return nums.first
        }()
        let primerTargetBand: String? = (session.primerDrillId.isHeartRateTargeted || cleanPrimerBand.isEmpty)
            ? nil
            : cleanPrimerBand

        let mainIntensityZone = intensityZone(for: session, subjectiveDistress: subjectiveDistress)
        let resolvedMainHRCeiling: Int? = {
            if subjectiveDistress {
                if let profile, !profile.isFallback {
                    return SessionPlanCore.ceilingBPM(for: .zone1Flush, profile: profile)
                }
                if session.intent == .recoveryFlush,
                   let parsed = SessionPlanCore.parseHRCap(from: session.hrCap) {
                    return parsed
                }
                return profile.map { SessionPlanCore.ceilingBPM(for: .zone1Flush, profile: $0) }
            }
            if let profile, !profile.isFallback {
                return SessionPlanCore.ceilingBPM(for: mainIntensityZone, profile: profile)
            }
            return SessionPlanCore.parseHRCap(from: session.hrCap)
                ?? profile.map { SessionPlanCore.ceilingBPM(for: mainIntensityZone, profile: $0) }
        }()

        return SessionPlanCore.makePlan(
            spec: session.toPlannedSessionSpec(),
            profile: profile,
            readinessHint: readinessHint,
            readinessState: session.resolvedReadinessState.rawValue,
            subjectiveDistress: subjectiveDistress,
            isPrimerCompleted: isPrimerCompleted,
            primerDurationMinutes: primerDurationMins,
            primerTargetCadenceSPM: primerTargetSPM,
            primerTargetCadenceBand: primerTargetBand,
            mainRunDurationMinutes: session.mainRunDurationMinutes,
            mainRunTargetCadenceSPM: session.cadenceFloor > 0 ? session.cadenceFloor : nil,
            paceRange: session.paceRange,
            intensityZone: mainIntensityZone,
            hrCeilingBPM: resolvedMainHRCeiling,
            location: location
        )
    }

    /// Maps a `PrescribedDailySession` to its primary `SessionIntensityZone` for Watch plan execution.
    static func intensityZone(
        for session: PrescribedDailySession,
        subjectiveDistress: Bool = false
    ) -> SessionIntensityZone {
        if session.isRestDay || session.intent == .fullRest {
            return .rest
        }
        if subjectiveDistress
            || session.intent == .recoveryFlush
            || session.mainSessionTemplateId == .recoveryJog
            || session.mainSessionTemplateId == .aerobicFlush {
            return .zone1Flush
        }
        if session.mainSessionTemplateId == .rhythmIntervals {
            return .zone5Interval
        }
        if session.mainSessionTemplateId == .tempoSurges {
            return .zone4Tempo
        }
        if session.sessionTitle.localizedCaseInsensitiveContains("Steady")
            || session.sessionTitle.localizedCaseInsensitiveContains("Progression") {
            return .zone3Steady
        }
        return .zone2Base
    }

    // MARK: - Watch Readiness Hint Derivation

    /// Builds a deterministic `WatchReadinessHint` conveying days-since-last-run, walking volume, and biomechanical limiters to Apple Watch.
    @MainActor
    public static func buildWatchReadinessHint(
        runRecords: [RunRecord],
        userHeightCm: Double = 175.0,
        recentWalkMeters48h: Double? = nil,
        subjectiveDistress: Bool = false,
        now: Date = Date()
    ) -> WatchReadinessHint {
        let pastRuns = runRecords
            .filter { !$0.isDeleted && $0.date <= now }
            .sorted { $0.date > $1.date }

        let daysSinceLastRun: Int? = pastRuns.first.map { latest in
            let calendar = Calendar.current
            let startOfNow = calendar.startOfDay(for: now)
            let startOfLatest = calendar.startOfDay(for: latest.date)
            let calendarDays = calendar.dateComponents([.day], from: startOfLatest, to: startOfNow).day ?? 0
            let timeDays = Int(now.timeIntervalSince(latest.date) / 86400.0)
            return max(0, max(calendarDays, timeDays))
        }

        let calibratedFloor = SessionSynthesisCore.heightAdjustedCadenceFloor(heightCm: userHeightCm)
        let recentRun = pastRuns.first

        let limiters = SessionSynthesisCore.detectRecentLimiters(
            verticalRatio: recentRun?.verticalRatio,
            verticalOscillationCm: recentRun?.workingAvgVerticalOscillation ?? recentRun?.rawAvgVerticalOscillation,
            cadenceSPM: recentRun?.workingAvgCadence ?? 0.0,
            cadenceFloor: calibratedFloor,
            hasCadenceFadeTag: recentRun?.framboiseTags.contains(FramboiseReadinessTag.cadenceFade) ?? false
                || recentRun?.tags.contains(where: {
                    $0.localizedCaseInsensitiveContains("cadencefade")
                        || $0 == FramboiseReadinessTag.cadenceFade
                }) ?? false,
            cadenceSlope: recentRun?.cadenceSlope,
            splitCadences: recentRun?.splits.map(\.avgCadence) ?? []
        )

        let readiness = ReadinessEvaluator.assess(runRecords: runRecords, now: now)
        let synthesisSamples = pastRuns.map { $0.toSynthesisSample() }
        let driftEval = evaluateBoundedCardiacDrift(
            in: pastRuns,
            samples: synthesisSamples,
            readiness: readiness,
            now: now
        )
        let hadCardiacDrift = driftEval.hadDrift

        let feedbackDistress = hasRecentSubjectiveFeedback(runRecords: runRecords, now: now)
        let effectiveDistress = subjectiveDistress || feedbackDistress
        let trajectory = SessionSynthesisCore.evaluate30DayTrajectory(from: synthesisSamples, now: now)
        let isClearedForQuality = !effectiveDistress
            && !SessionSynthesisCore.shouldDowngradeForStrain(
                readinessState: readiness.state.rawValue,
                trajectoryVerdict: trajectory.verdict,
                hadCardiacDrift: hadCardiacDrift,
                subjectiveDistress: effectiveDistress
            )

        return WatchReadinessHint(
            daysSinceLastRun: daysSinceLastRun,
            recentWalkMeters48h: recentWalkMeters48h,
            hadRecentCadenceFade: limiters.hadCadenceFade,
            hadRecentBounce: limiters.hadExcessiveBounce,
            calibratedCadenceFloorSPM: calibratedFloor,
            isClearedForQuality: isClearedForQuality
        )
    }

    /// Asynchronously builds a `WatchReadinessHint` by querying trailing 48-hour walking distance from `HealthKitManager`.
    @MainActor
    public static func buildWatchReadinessHint(
        runRecords: [RunRecord],
        userHeightCm: Double = 175.0,
        subjectiveDistress: Bool = false,
        now: Date = Date()
    ) async -> WatchReadinessHint {
        let walkMeters = await HealthKitManager.shared.fetchRecentWalkingDistanceMeters(windowHours: 48)
        let recentWalk = walkMeters > 0 ? walkMeters : nil
        return buildWatchReadinessHint(
            runRecords: runRecords,
            userHeightCm: userHeightCm,
            recentWalkMeters48h: recentWalk,
            subjectiveDistress: subjectiveDistress,
            now: now
        )
    }

    @MainActor
    private static func evaluateBoundedCardiacDrift(
        in runs: [RunRecord],
        samples: [SynthesisRunSample],
        readiness: ReadinessAssessment,
        now: Date
    ) -> (hadDrift: Bool, driftBPM: Int, driftRecord: RunRecord?) {
        guard let boundedDriftSample = SessionSynthesisCore.recentBoundedDriftRun(
            runs: samples,
            withinHours: 48.0,
            of: now
        ),
        let recent = runs.first(where: { $0.id == boundedDriftSample.id }) else {
            return (false, 0, nil)
        }

        let splits = recent.splits
        if splits.count >= 2 {
            let splitTuples = splits.map { (pace: $0.paceSecondsPerKm, hr: Int($0.avgHeartRate.rounded())) }
            if let splitDrift = SessionHorizonCore.evaluateSteadyStateSplitDrift(
                splits: splitTuples,
                isIntervalOrTempo: recent.isIntervalOrTempoSession,
                isIndoor: recent.isIndoor ?? false,
                splitDistancesMeters: splits.map(\.distanceMeters)
            ) {
                return (true, splitDrift, recent)
            }
            return (false, 0, recent)
        }

        let hasExplicitTag = recent.tags.contains(where: {
            $0.localizedCaseInsensitiveContains("cardiacdrift")
                || $0.localizedCaseInsensitiveContains("fatiguedrift")
                || $0 == "Cardiac Drift"
        })
        if hasExplicitTag || readiness.triggers.contains(.cardiacDrift) {
            return (true, 18, recent)
        }
        return (false, 0, recent)
    }

    // MARK: - Pre-Run Synthesis

    @MainActor
    private static func synthesizePreRunPrescription(
        runRecords: [RunRecord],
        activeGoal: String,
        experienceLevel: String,
        useMetric: Bool,
        userHeightCm: Double = 175.0,
        subjectiveDistress: Bool = false,
        now: Date
    ) -> PrescribedDailySession {
        let readiness = ReadinessEvaluator.assess(runRecords: runRecords, now: now)
        let weightedBase = computeWeightedBaseline(from: runRecords, priorTo: now)
        let basePace = weightedBase.pace
        let baseCadence = weightedBase.cadence

        let calibratedCadenceFloor = SessionSynthesisCore.heightAdjustedCadenceFloor(heightCm: userHeightCm)
        let ceilings = calibratedCeilings(from: runRecords, now: now)

        let activeRuns = runRecords.filter { !$0.isDeleted && $0.date <= now }
        let synthesisSamples = activeRuns.map { $0.toSynthesisSample() }
        let recentRun = activeRuns.sorted(by: { $0.date > $1.date }).first
        let driftEval = evaluateBoundedCardiacDrift(
            in: activeRuns,
            samples: synthesisSamples,
            readiness: readiness,
            now: now
        )
        let hadCardiacDrift = driftEval.hadDrift
        let driftBPM = driftEval.driftBPM

        // 48-hour quality stimulus check
        let hadRecentQualityStimulus = SessionSynthesisCore.hasRecentQualityStimulus(runs: synthesisSamples, withinHours: 48.0, of: now)

        // 7-day stimulus & recovery clock evaluation
        let cal = Calendar.current
        let snapshots = activeRuns.map(ReadinessRunSnapshot.init(run:))
        let recoveryTimeline = RecoveryTimeline.build(runs: snapshots, readiness: readiness, now: now)
        let sevenDaysAgo = cal.date(byAdding: .day, value: -7, to: now) ?? now.addingTimeInterval(-7 * 86400.0)
        let hardSessionsLast7d = synthesisSamples.filter { sample in
            guard sample.date >= sevenDaysAgo && sample.date <= now else { return false }
            if sample.isPrimer && sample.percentZone4 < 0.25 { return false }
            let dt = sample.detectedType.lowercased()
            let isQuality = dt.contains("interval") || dt.contains("fartlek") || dt.contains("tempo") || dt.contains("pyramid") || dt.contains("progression") || dt.contains("surge")
            return sample.percentZone4 >= 0.35 || isQuality
        }.count
        let trajectory = SessionSynthesisCore.evaluate30DayTrajectory(from: synthesisSamples, now: now)
        let shouldDowngradeStrain = SessionSynthesisCore.shouldDowngradeForStrain(
            readinessState: readiness.state.rawValue,
            trajectoryVerdict: trajectory.verdict,
            hadCardiacDrift: hadCardiacDrift,
            subjectiveDistress: subjectiveDistress
        )
        let readyForQuality = !shouldDowngradeStrain
            && (readiness.state == .productive)
            && recoveryTimeline.readyForHard
            && (hardSessionsLast7d < 2)
            && !hadRecentQualityStimulus

        let sessionTitle: String
        let paceBand: String
        let paceRange: PaceRange
        let hrCap: String
        let cadenceFloor: Int
        let rationale: String
        let readinessStatus: String
        let primerDrillId: PreRunDrillId
        let primerTitle: String
        let primerWork: String
        var primerDuration: String
        let isTrimmed: Bool
        let mainSessionTemplateId: PreRunDrillId
        let mainRunDurationMinutes: Int

        // Biomechanical Limiter Detection on Recent Run (Closed-Loop Primer Selection)
        let limiterRun = recentRun ?? activeRuns.sorted(by: { $0.date > $1.date }).first
        let limiters = SessionSynthesisCore.detectRecentLimiters(
            verticalRatio: limiterRun?.verticalRatio,
            verticalOscillationCm: limiterRun?.workingAvgVerticalOscillation ?? limiterRun?.rawAvgVerticalOscillation,
            cadenceSPM: limiterRun?.workingAvgCadence ?? 0.0,
            cadenceFloor: calibratedCadenceFloor,
            hasCadenceFadeTag: limiterRun?.framboiseTags.contains(FramboiseReadinessTag.cadenceFade) ?? false,
            cadenceSlope: limiterRun?.cadenceSlope,
            splitCadences: limiterRun?.splits.map(\.avgCadence) ?? []
        )
        let recentHadExcessiveBounce = limiters.hadExcessiveBounce
        let recentHadCadenceFade = limiters.hadCadenceFade

        // Evaluate Streak & 48-Hour Volume Compression
        let streakSummary = StreakAndVolumeSummary.evaluate(
            runs: runRecords,
            experienceLevel: experienceLevel,
            trainingGoal: activeGoal,
            now: now
        )

        if streakSummary.shouldRecommendRestDay {
            let sessionTitle = "Rest & Structural Recovery Day"
            let durationBand = "Full Rest Day"
            let paceBand = "No Pacing Target"
            let hrCap = "HR: Rest / < 125 BPM"
            let cadenceFloor = 0
            let rationale = streakSummary.restDayReason ?? "Scheduled rest day to consolidate aerobic adaptations and protect tendons."
            let readinessStatus = "Scheduled Structural Recovery"
            let primerDrillId: PreRunDrillId = .recoveryJog
            let primerTitle = "Rest & Mobility"
            let primerTarget = "Rest"
            let primerWork = "Full rest • Mobility or gentle walking only"
            let primerDuration = "0 min"

            let remainingHours = recoveryTimeline.readyForHard ? 0.0 : max(0.0, recoveryTimeline.requiredHours - (recoveryTimeline.hoursSinceLastHard ?? 0.0))
            let microcycle = generateMicrocycle(
                activeGoal: activeGoal,
                now: now,
                runRecords: runRecords,
                useMetric: useMetric,
                isRecoveryWindow: true,
                startsAfterTomorrow: false,
                recoveryHoursRemaining: remainingHours,
                hasRecentLongRun: false,
                consecutiveRunDays: streakSummary.consecutiveRunDays,
                isTomorrowRest: true,
                subjectiveDistress: subjectiveDistress
            )

            return PrescribedDailySession(
                targetGoal: activeGoal,
                sessionTitle: sessionTitle,
                durationBand: durationBand,
                paceBand: paceBand,
                hrCap: hrCap,
                cadenceFloor: cadenceFloor,
                groundedRationale: rationale,
                readinessStateText: readinessStatus,
                readinessTriggerLead: streakSummary.volumeRatio48h >= streakSummary.volumeCompressionThreshold
                    ? "48-Hour Volume Compression (\(Int(round(streakSummary.volumeRatio48h * 100)))% of weekly baseline)"
                    : "Consecutive Day Streak Cap Reached (\(streakSummary.consecutiveRunDays) Days)",
                primerDrillId: primerDrillId,
                primerDrillTitle: primerTitle,
                primerTargetCadence: primerTarget,
                primerWorkDescription: primerWork,
                primerPhasesDuration: primerDuration,
                isTrimmed: true,
                microcycle: microcycle,
                mainSessionTemplateId: .recoveryJog,
                mainRunDurationMinutes: 0,
                primerDurationMinutes: 0,
                completedPrimerRun: nil,
                intent: .fullRest,
                dayLabel: "Today",
                isToday: true,
                readinessState: .acuteFatigue,
                athleteBaselineCadence: baseCadence
            )
        }

        let fitnessAnchorPace = resolveFitnessAnchorPace(from: runRecords, priorTo: now, fallbackBaselinePace: basePace)
        let zones = TrainingZoneCore.calculateZones(anchorPaceSecPerKm: fitnessAnchorPace, activeGoal: activeGoal)

        if readiness.state == .acuteFatigue || subjectiveDistress {
            readinessStatus = subjectiveDistress
                ? "Subjective Distress Override (Recovery Prescribed)"
                : "Active Recovery Window (Acute Fatigue)"

            sessionTitle = "Zone 1 Active Recovery Flush"
            mainRunDurationMinutes = 20
            mainSessionTemplateId = .recoveryJog
            paceRange = zones.zone1Recovery
            paceBand = paceRange.formatted(useMetric: useMetric)
            hrCap = "HR: < \(ceilings?.zone1RecoveryBPM ?? 135) BPM"
            cadenceFloor = max(140, calibratedCadenceFloor - 6)

            rationale = subjectiveDistress
                ? "Subjective distress reported. Today focuses strictly on gentle active recovery to prioritize safety."
                : "Recent high-load training requires active recovery to consolidate neuromuscular adaptations while protecting your mechanics."

            primerDrillId = .cadencePyramids
            primerTitle = "Cadence Pyramids"
            primerWork = "2 x 30 sec work • 45 sec walk • Moderate / Zone 3"
            primerDuration = "7 min"
            isTrimmed = true
        } else if readiness.state == .deload {
            readinessStatus = "Deload Week (Consolidation)"
            sessionTitle = "Zone 2 Easy Aerobic Maintenance"
            mainRunDurationMinutes = 30
            mainSessionTemplateId = .zone2Run
            paceRange = zones.zone2AerobicBase
            paceBand = paceRange.formatted(useMetric: useMetric)
            hrCap = "HR: < \(ceilings?.zone2BaseBPM ?? 150) BPM"
            cadenceFloor = calibratedCadenceFloor

            rationale = "Deload phase in progress. Mileage is reduced to clear accumulated fatigue while maintaining sharp leg turnover."

            primerDrillId = .strides
            primerTitle = "Strides"
            primerWork = "3 x 20 sec strides • 90 sec walk"
            primerDuration = "12m 30s"
            isTrimmed = true
        } else if trajectory.verdict == .easeUp {
            readinessStatus = "Cumulative Strain (Ease Up on Volume)"
            sessionTitle = "Zone 2 Easy Aerobic Maintenance"
            let (_, baseMins) = aerobicDurationForExperience(experienceLevel)
            mainRunDurationMinutes = max(20, Int((Double(baseMins) * 0.80).rounded()))
            mainSessionTemplateId = .zone2Run
            paceRange = zones.zone2AerobicBase
            paceBand = paceRange.formatted(useMetric: useMetric)
            hrCap = "HR: < \(ceilings?.zone2BaseBPM ?? 150) BPM"
            cadenceFloor = calibratedCadenceFloor

            rationale = "Cumulative strain detected across your 30-day efficiency trend. Volume and intensity are downgraded to easy aerobic maintenance to absorb fatigue safely."

            primerDrillId = recentHadCadenceFade ? .rhythmIntervals : .cadencePyramids
            primerTitle = primerDrillId == .rhythmIntervals ? "Rhythm Intervals" : "Cadence Pyramids"
            primerWork = "2 x 30 sec work • 45 sec walk • Moderate / Zone 3"
            primerDuration = "7 min"
            isTrimmed = true
        } else if hadCardiacDrift {
            readinessStatus = "Aerobic Step-Down (Post-\(driftEval.driftRecord?.detectedTypeRaw ?? "Workout") Drift)"
            sessionTitle = "Zone 2 Easy Aerobic Base"
            let (_, baseMins) = aerobicDurationForExperience(experienceLevel)
            mainRunDurationMinutes = min(35, max(30, baseMins))
            mainSessionTemplateId = .zone2Run
            paceRange = zones.zone2AerobicBase
            paceBand = paceRange.formatted(useMetric: useMetric)
            hrCap = "HR: < \(ceilings?.zone2BaseBPM ?? 152) BPM"
            cadenceFloor = calibratedCadenceFloor

            let recentName = driftEval.driftRecord?.detectedTypeRaw ?? "workout"
            let recentRef = relativeWorkoutReference(for: driftEval.driftRecord?.date, relativeTo: now, workoutType: recentName)
            let goalPhrasing: String = {
                if activeGoal.localizedCaseInsensitiveContains("Base") {
                    return "builds your aerobic foundation"
                } else if activeGoal.localizedCaseInsensitiveContains("5K") {
                    return "supports muscular recovery while preserving aerobic rhythm for your 5K"
                } else {
                    return "supports muscular recovery while preserving aerobic rhythm for your \(activeGoal) progression"
                }
            }()
            rationale = "\(recentRef) showed +\(driftBPM) BPM cardiac drift. Today steps down to Zone 2 easy aerobic volume and \(goalPhrasing) without stressing your nervous system."

            primerDrillId = recentHadExcessiveBounce ? .cadencePyramids : (recentHadCadenceFade ? .rhythmIntervals : .strides)
            primerTitle = primerDrillId == .cadencePyramids ? "Cadence Pyramids" : (primerDrillId == .rhythmIntervals ? "Rhythm Intervals" : "Strides")
            primerWork = primerDrillId == .strides ? "4 x 15 sec strides • 45 sec walk" : "4 x 30 sec work • 45 sec walk"
            primerDuration = "10 min"
            isTrimmed = false
        } else if readyForQuality {
            // Cleared for Quality Stimulus
            readinessStatus = "Productive Training (Ready for Quality)"
            isTrimmed = false

            if activeGoal.localizedCaseInsensitiveContains("5K") {
                sessionTitle = "5K Rhythm Intervals"
                mainRunDurationMinutes = 30
                mainSessionTemplateId = .rhythmIntervals
                paceRange = zones.zone5Interval
                paceBand = paceRange.formatted(useMetric: useMetric)
                hrCap = "HR: < \(ceilings?.zone5IntervalBPM ?? 168) BPM"
                cadenceFloor = max(160, calibratedCadenceFloor)
                rationale = "Cleared for quality work. Today targets your 5K race pace turnover with crisp aerobic interval reps."

                primerDrillId = recentHadExcessiveBounce ? .cadencePyramids : (recentHadCadenceFade ? .rhythmIntervals : .strides)
                primerTitle = primerDrillId == .cadencePyramids ? "Cadence Pyramids" : (primerDrillId == .rhythmIntervals ? "Rhythm Intervals" : "Strides")
                primerWork = primerDrillId == .strides ? "4 x 15 sec strides • 45 sec walk" : (primerDrillId == .cadencePyramids ? "4 x 30 sec work • 45 sec walk" : "4 x 30 sec work • 45 sec jog float")
                primerDuration = "10 min drill"
            } else if activeGoal.localizedCaseInsensitiveContains("10K") {
                sessionTitle = "10K Threshold Surges"
                mainRunDurationMinutes = 35
                mainSessionTemplateId = .tempoSurges
                paceRange = zones.zone4Threshold
                paceBand = paceRange.formatted(useMetric: useMetric)
                hrCap = "HR: < \(ceilings?.zone4TempoBPM ?? 165) BPM"
                cadenceFloor = max(155, calibratedCadenceFloor)
                rationale = "Cleared for quality work. Today targets lactate threshold resistance with controlled tempo surges."

                primerDrillId = recentHadCadenceFade ? .rhythmIntervals : (recentHadExcessiveBounce ? .cadencePyramids : .tempoSurges)
                primerTitle = primerDrillId == .tempoSurges ? "Tempo Surges" : (primerDrillId == .rhythmIntervals ? "Rhythm Intervals" : "Cadence Pyramids")
                primerWork = "4 x 30 sec work • 45 sec recovery"
                primerDuration = "10 min drill"
            } else if activeGoal.localizedCaseInsensitiveContains("Half") || activeGoal.localizedCaseInsensitiveContains("Marathon") {
                if hardSessionsLast7d == 0 {
                    sessionTitle = "Lactate Threshold Tempo Surges"
                    mainRunDurationMinutes = 35
                    mainSessionTemplateId = .tempoSurges
                    paceRange = zones.zone4Threshold
                    paceBand = paceRange.formatted(useMetric: useMetric)
                    hrCap = "HR: < \(ceilings?.zone4TempoBPM ?? 162) BPM"
                    cadenceFloor = calibratedCadenceFloor
                    rationale = "Cleared for quality work. Today introduces threshold surges to elevate metabolic efficiency toward \(activeGoal)."

                    primerDrillId = recentHadExcessiveBounce ? .cadencePyramids : (recentHadCadenceFade ? .rhythmIntervals : .strides)
                    primerTitle = primerDrillId == .cadencePyramids ? "Cadence Pyramids" : (primerDrillId == .rhythmIntervals ? "Rhythm Intervals" : "Strides")
                    primerWork = primerDrillId == .strides ? "4 x 15 sec strides • 45 sec walk" : "4 x 30 sec work • 45 sec walk"
                    primerDuration = "10 min drill"
                } else {
                    // Polarized Base Consolidation for Half/Full
                    sessionTitle = "Zone 2 Easy Aerobic Base"
                    let (_, mins) = aerobicDurationForExperience(experienceLevel)
                    mainRunDurationMinutes = mins
                    mainSessionTemplateId = .zone2Run
                    paceRange = zones.zone2AerobicBase
                    paceBand = paceRange.formatted(useMetric: useMetric)
                    hrCap = "HR: < \(ceilings?.zone2BaseBPM ?? 152) BPM"
                    cadenceFloor = calibratedCadenceFloor
                    rationale = "Quality stimulus already banked for the week. Today maintains polarized aerobic development at conversational pace toward \(activeGoal)."

                    primerDrillId = recentHadExcessiveBounce ? .cadencePyramids : (recentHadCadenceFade ? .rhythmIntervals : .strides)
                    primerTitle = primerDrillId == .strides ? "Strides" : (primerDrillId == .rhythmIntervals ? "Rhythm Intervals" : "Cadence Pyramids")
                    primerWork = "4 x 30 sec work • 45 sec walk"
                    primerDuration = "10 min drill"
                }
            } else {
                // Base Building / Default Aerobic Progression
                sessionTitle = "Zone 2 Easy Aerobic Base"
                let (_, mins) = aerobicDurationForExperience(experienceLevel)
                mainRunDurationMinutes = mins
                mainSessionTemplateId = .zone2Run
                paceRange = zones.zone2AerobicBase
                paceBand = paceRange.formatted(useMetric: useMetric)
                hrCap = "HR: < \(ceilings?.zone2BaseBPM ?? 152) BPM"
                cadenceFloor = calibratedCadenceFloor
                var baseRationale = "Aerobic foundation primed. Build continuous capillary density and fat oxidation capacity toward \(activeGoal)."
                if recentHadExcessiveBounce {
                    baseRationale += " Primer focuses on Cadence Pyramids to eliminate vertical oscillation bounce and protect joints."
                } else if recentHadCadenceFade {
                    baseRationale += " Primer focuses on Rhythm Intervals to build cadence fatigue resistance."
                }
                rationale = baseRationale

                primerDrillId = recentHadExcessiveBounce ? .cadencePyramids : (recentHadCadenceFade ? .rhythmIntervals : .strides)
                primerTitle = primerDrillId == .cadencePyramids ? "Cadence Pyramids" : (primerDrillId == .rhythmIntervals ? "Rhythm Intervals" : "Strides")
                primerWork = primerDrillId == .strides ? "4 x 15 sec strides • 45 sec walk" : "4 x 30 sec work • 45 sec walk"
                primerDuration = "10 min drill"
            }
        } else {
            // 80/20 Polarized Guardrail (banked hard sessions or recent quality stimulus in effect)
            readinessStatus = "Productive Training (Aerobic Consolidation)"
            isTrimmed = false

            let weekday = cal.component(.weekday, from: now)
            let weekdayTemplate = SessionHorizonCore.templateSpecForWeekday(
                weekday: weekday,
                activeGoal: activeGoal,
                experienceLevel: experienceLevel,
                useMetric: useMetric
            )

            let isLongRunDay = weekdayTemplate.title.localizedCaseInsensitiveContains("Long")

            if isLongRunDay {
                sessionTitle = "Zone 2 Long Aerobic Endurance"
                mainRunDurationMinutes = weekdayTemplate.minutesHigh > 0 ? weekdayTemplate.minutesHigh : 50
            } else {
                sessionTitle = "Zone 2 Easy Aerobic Base"
                let (_, mins) = aerobicDurationForExperience(experienceLevel)
                mainRunDurationMinutes = mins
            }

            mainSessionTemplateId = .zone2Run
            paceRange = zones.zone2AerobicBase
            paceBand = paceRange.formatted(useMetric: useMetric)
            hrCap = "HR: < \(ceilings?.zone2BaseBPM ?? 152) BPM"
            cadenceFloor = calibratedCadenceFloor
            var polarizedRationale = hadRecentQualityStimulus
                ? "Quality stimulus already banked recently. Today maintains 80/20 polarized aerobic balance to consolidate fitness without overloading your nervous system."
                : "Quality stimulus already banked for the week. Today maintains 80/20 polarized aerobic balance to consolidate fitness without overloading your nervous system."
            if recentHadExcessiveBounce {
                polarizedRationale += " Primer focuses on Cadence Pyramids to eliminate vertical oscillation bounce and protect joints."
            } else if recentHadCadenceFade {
                polarizedRationale += " Primer focuses on Rhythm Intervals to build cadence fatigue resistance."
            }
            rationale = polarizedRationale

            primerDrillId = recentHadExcessiveBounce ? .cadencePyramids : (recentHadCadenceFade ? .rhythmIntervals : .strides)
            primerTitle = primerDrillId == .cadencePyramids ? "Cadence Pyramids" : (primerDrillId == .rhythmIntervals ? "Rhythm Intervals" : "Strides")
            primerWork = primerDrillId == .strides ? "4 x 15 sec strides • 45 sec walk" : "4 x 30 sec work • 45 sec walk"
            primerDuration = "10 min drill"
        }

        let resolvedTodayReadiness: ReadinessState = {
            if readiness.state == .acuteFatigue || subjectiveDistress || trajectory.verdict == .easeUp {
                return .acuteFatigue
            } else if readiness.state == .deload {
                return .deload
            } else {
                return .productive
            }
        }()

        let primerTarget = targetCadenceBand(for: primerDrillId, state: resolvedTodayReadiness, baseCadence: baseCadence)

        let isRecovery = (readiness.state == .acuteFatigue || subjectiveDistress || trajectory.verdict == .easeUp)

        // Deterministically compute exact primer duration directly from biomechanical phase geometry
        let isIndoorPreferred = UserDefaults.standard.bool(forKey: "preferredWorkoutIsIndoor")
        let dynamicPrimer = PreRunDrill(
            id: primerDrillId,
            previousCadence: calibratedCadenceFloor,
            targetCadence: primerTarget,
            readinessState: resolvedTodayReadiness,
            isIndoor: isIndoorPreferred
        )
        let totalPrimerSecs = dynamicPrimer.totalPhasesDurationSeconds
        let primerMins = totalPrimerSecs / 60
        let primerSecsRemainder = totalPrimerSecs % 60
        primerDuration = primerSecsRemainder == 0 ? "\(primerMins) min" : "\(primerMins)m \(primerSecsRemainder)s"

        let threeDaysAgo = cal.date(byAdding: .day, value: -3, to: now) ?? now.addingTimeInterval(-3 * 86400)
        let microcycle = generateMicrocycle(
            activeGoal: activeGoal,
            now: now,
            runRecords: runRecords,
            useMetric: useMetric,
            isRecoveryWindow: isRecovery,
            recoveryHoursRemaining: recoveryTimeline.readyForHard ? 0 : (recoveryTimeline.requiredHours - (recoveryTimeline.hoursSinceLastHard ?? 0)),
            hasRecentLongRun: runRecords.contains(where: { !$0.isDeleted && $0.date <= now && $0.date >= threeDaysAgo && ($0.detectedTypeRaw == "Long Run" || $0.totalDistanceMeters >= 12000.0) }),
            consecutiveRunDays: streakSummary.consecutiveRunDays,
            isTomorrowRest: false,
            subjectiveDistress: subjectiveDistress
        )

        let todayIntent: DailySessionIntent = {
            if streakSummary.shouldRecommendRestDay {
                return .fullRest
            } else if readiness.state == .acuteFatigue || subjectiveDistress {
                return .recoveryFlush
            } else {
                return .train
            }
        }()

        let totalSessionMins = (todayIntent == .fullRest) ? 0 : (primerMins + mainRunDurationMinutes)
        let effectiveDurationBand: String = {
            if todayIntent == .fullRest {
                return "Full Rest Day"
            }
            return "\(totalSessionMins) Min"
        }()

        return PrescribedDailySession(
            targetGoal: activeGoal,
            sessionTitle: sessionTitle,
            durationBand: effectiveDurationBand,
            paceBand: paceBand,
            hrCap: hrCap,
            cadenceFloor: cadenceFloor,
            groundedRationale: rationale,
            readinessStateText: readinessStatus,
            readinessTriggerLead: subjectiveDistress
                ? "Subjective distress reported within trailing 48 hours."
                : (hadCardiacDrift
                    ? "\(relativeWorkoutReference(for: driftEval.driftRecord?.date, relativeTo: now, workoutType: "run")) exhibited +\(driftBPM) BPM cardiac drift."
                    : (trajectory.verdict == .easeUp
                        ? "Cumulative Strain — 30-day efficiency trend suggests easing volume."
                        : nil)),
            primerDrillId: primerDrillId,
            primerDrillTitle: primerTitle,
            primerTargetCadence: primerTarget,
            primerWorkDescription: primerWork,
            primerPhasesDuration: primerDuration,
            isTrimmed: isTrimmed,
            microcycle: microcycle,
            mainSessionTemplateId: mainSessionTemplateId,
            mainRunDurationMinutes: mainRunDurationMinutes,
            primerDurationMinutes: todayIntent == .fullRest ? 0 : primerMins,
            completedPrimerRun: nil,
            intent: todayIntent,
            dayLabel: "Today",
            isToday: true,
            readinessState: resolvedTodayReadiness,
            athleteBaselineCadence: baseCadence,
            paceRange: paceRange
        )
    }

    static func aerobicDurationForExperience(_ level: String) -> (band: String, minutes: Int) {
        SessionSynthesisCore.aerobicDurationForExperience(level)
    }

    public struct SynthesisContext: Sendable {
        public let activeGoal: String
        public let experienceLevel: String
        public let useMetric: Bool
        public let userHeightCm: Double
        public let now: Date

        public init(activeGoal: String, experienceLevel: String, useMetric: Bool, userHeightCm: Double = 175.0, now: Date = Date()) {
            self.activeGoal = activeGoal
            self.experienceLevel = experienceLevel
            self.useMetric = useMetric
            self.userHeightCm = userHeightCm
            self.now = now
        }
    }

    // MARK: - Tomorrow's Synthesis (Post-Run State)

    @MainActor
    private static func synthesizeTomorrowPrescription(
        todayRun: RunRecord,
        runRecords: [RunRecord],
        context: SynthesisContext,
        cumulativeLoad: SessionSynthesisCore.CumulativeDailyLoad? = nil,
        subjectiveDistress: Bool = false
    ) -> PrescribedDailySession {
        let weightedBase = computeWeightedBaseline(from: runRecords, priorTo: todayRun.date)
        let rollingBasePace = weightedBase.pace
        let rollingBaseCadence = weightedBase.cadence

        let calibratedCadenceFloor = SessionSynthesisCore.heightAdjustedCadenceFloor(heightCm: context.userHeightCm)
        let ceilings = calibratedCeilings(from: runRecords, now: context.now)

        let basePace = rollingBasePace
        let baseCadence = rollingBaseCadence

        // Evaluate Streak & 48-Hour Volume Compression
        let streakSummary = StreakAndVolumeSummary.evaluate(
            runs: runRecords,
            experienceLevel: context.experienceLevel,
            trainingGoal: context.activeGoal,
            now: context.now
        )

        if streakSummary.shouldRecommendRestDay {
            let tomorrowTitle = "Rest & Structural Recovery Day"
            let durationBand = "Full Rest Day"
            let paceBand = "No Pacing Target"
            let hrCap = "HR: Rest / < 125 BPM"
            let cadenceFloor = 0
            let rationale = streakSummary.restDayReason ?? "Scheduled rest day to consolidate aerobic adaptations and protect tendons."
            let readinessState = "Scheduled Structural Recovery"
            let triggerLead = streakSummary.volumeRatio48h >= streakSummary.volumeCompressionThreshold
                ? "48-Hour Volume Compression (\(Int(round(streakSummary.volumeRatio48h * 100)))% of weekly baseline)"
                : "Consecutive Day Streak Cap Reached (\(streakSummary.consecutiveRunDays) Days)"

            let primerDrillId: PreRunDrillId = .recoveryJog
            let primerTitle = "Rest & Mobility"
            let primerTarget = "Rest"
            let primerWork = "Full rest • Mobility or gentle walk optional"
            let primerDuration = "0 min"

            let tomorrowDate = Calendar.current.date(byAdding: .day, value: 1, to: context.now) ?? context.now
            let tomorrowWeekday = TrainingCalendar.weekdayFormatter.string(from: tomorrowDate)
            let microcycle = generateMicrocycle(
                activeGoal: context.activeGoal,
                now: context.now,
                runRecords: runRecords,
                profile: RunnerProfile.compute(from: runRecords, trainingGoal: context.activeGoal, now: context.now),
                useMetric: context.useMetric,
                isRecoveryWindow: true,
                startsAfterTomorrow: true,
                recoveryHoursRemaining: 24.0,
                hasRecentLongRun: false,
                consecutiveRunDays: streakSummary.consecutiveRunDays,
                isTomorrowRest: true,
                subjectiveDistress: subjectiveDistress
            )

            return PrescribedDailySession(
                targetGoal: context.activeGoal,
                sessionTitle: tomorrowTitle,
                durationBand: durationBand,
                paceBand: paceBand,
                hrCap: hrCap,
                cadenceFloor: cadenceFloor,
                groundedRationale: rationale,
                readinessStateText: readinessState,
                readinessTriggerLead: triggerLead,
                primerDrillId: primerDrillId,
                primerDrillTitle: primerTitle,
                primerTargetCadence: primerTarget,
                primerWorkDescription: primerWork,
                primerPhasesDuration: primerDuration,
                isTrimmed: true,
                microcycle: microcycle,
                mainSessionTemplateId: .recoveryJog,
                mainRunDurationMinutes: 0,
                primerDurationMinutes: 0,
                completedPrimerRun: nil,
                intent: .fullRest,
                dayLabel: tomorrowWeekday,
                isToday: false,
                readinessState: .acuteFatigue,
                athleteBaselineCadence: baseCadence
            )
        }

        let readiness = ReadinessEvaluator.assess(runRecords: runRecords, now: context.now)
        let needsRecoveryFlush = subjectiveDistress || readiness.state == .acuteFatigue

        let wasHardSession: Bool = {
            if subjectiveDistress {
                return true
            }
            if let load = cumulativeLoad {
                if load.hasHighIntensityOrLongDuration {
                    return true
                }
                if load.maxPercentZone4 >= 0.35 {
                    return true
                }
            }
            if isShortPrimerWorkout(todayRun) && todayRun.percentZone4 < 0.25 {
                return false
            }
            let isHardType = todayRun.percentZone4 >= 0.35
                || todayRun.duration >= 4500.0
                || todayRun.detectedTypeRaw == "Intervals"
                || todayRun.detectedTypeRaw == "Fartlek"
                || todayRun.detectedTypeRaw == "Tempo Run"
                || todayRun.detectedTypeRaw == "Tempo"
                || todayRun.detectedTypeRaw == "Pyramids"
                || todayRun.detectedTypeRaw == "Hill Repeats"
                || todayRun.detectedTypeRaw == "Long Run"
            let isStandaloneDrill = (todayRun.primerSegmentEndOffsetSeconds == nil) || todayRun.isPrimerWorkout
            let isHardDrill = isStandaloneDrill && (todayRun.prescribedDrillName.map {
                $0.localizedCaseInsensitiveContains("Surges") || $0.localizedCaseInsensitiveContains("Intervals")
            } ?? false)
            return isHardType || isHardDrill
        }()

        let tomorrowTitle = needsRecoveryFlush ? "Zone 1 Active Recovery Flush" : "Zone 2 Easy Aerobic Base"
        let (_, aerobicMins) = aerobicDurationForExperience(context.experienceLevel)
        let mainRunDurationMinutes = needsRecoveryFlush
            ? 20
            : (wasHardSession ? min(35, max(30, aerobicMins)) : aerobicMins)

        let tomorrowAnchorPace = resolveFitnessAnchorPace(
            from: runRecords,
            priorTo: todayRun.date,
            fallbackBaselinePace: basePace
        )
        let zones = TrainingZoneCore.calculateZones(anchorPaceSecPerKm: tomorrowAnchorPace, activeGoal: context.activeGoal)
        let paceBand = needsRecoveryFlush
            ? zones.zone1Recovery.formatted(useMetric: context.useMetric)
            : zones.zone2AerobicBase.formatted(useMetric: context.useMetric)
        let hrCap = needsRecoveryFlush ? "HR: < \(ceilings?.zone1RecoveryBPM ?? 135) BPM" : "HR: < \(ceilings?.zone2BaseBPM ?? 150) BPM"
        let cadenceFloor = needsRecoveryFlush ? max(140, calibratedCadenceFloor - 6) : calibratedCadenceFloor
        let tomorrowIntent: DailySessionIntent = needsRecoveryFlush ? .recoveryFlush : .train

        let rationale: String = {
            if needsRecoveryFlush {
                return "Today's \(todayRun.detectedTypeRaw) workout combined with elevated training stress calls for an active recovery flush tomorrow to clear fatigue and protect your legs."
            } else if wasHardSession {
                return "Today's \(todayRun.detectedTypeRaw) workout banked strong neuromuscular stimulus. Tomorrow steps down to Zone 2 easy aerobic running to absorb the work and protect your mechanics."
            } else {
                return "Building continuous consistency toward \(context.activeGoal). Tomorrow keeps aerobic volume progressing at conversational intensity."
            }
        }()

        let limiters = SessionSynthesisCore.detectRecentLimiters(
            verticalRatio: todayRun.verticalRatio,
            verticalOscillationCm: todayRun.workingAvgVerticalOscillation ?? todayRun.rawAvgVerticalOscillation,
            cadenceSPM: todayRun.workingAvgCadence,
            cadenceFloor: calibratedCadenceFloor,
            hasCadenceFadeTag: todayRun.framboiseTags.contains(FramboiseReadinessTag.cadenceFade),
            cadenceSlope: todayRun.cadenceSlope,
            splitCadences: todayRun.splits.map(\.avgCadence)
        )
        let todayHadExcessiveBounce = limiters.hadExcessiveBounce
        let todayHadCadenceFade = limiters.hadCadenceFade

        let primerDrillId: PreRunDrillId
        let primerTitle: String
        let primerWork: String

        if needsRecoveryFlush {
            primerDrillId = .cadencePyramids
            primerTitle = "Cadence Pyramids"
            primerWork = "2 x 30 sec work • 45 sec walk • Gentle"
        } else if todayHadExcessiveBounce {
            primerDrillId = .cadencePyramids
            primerTitle = "Cadence Pyramids"
            primerWork = "4 x 30 sec work • 45 sec walk"
        } else if todayHadCadenceFade {
            primerDrillId = .rhythmIntervals
            primerTitle = "Rhythm Intervals"
            primerWork = "4 x 30 sec work • 45 sec jog"
        } else {
            primerDrillId = .strides
            primerTitle = "Strides"
            primerWork = "4 x 15 sec strides • 45 sec walk"
        }

        let tomorrowReadinessState: ReadinessState = needsRecoveryFlush ? .acuteFatigue : .productive
        let primerTarget = targetCadenceBand(for: primerDrillId, state: tomorrowReadinessState, baseCadence: baseCadence)

        let isIndoorPreferred = UserDefaults.standard.bool(forKey: "preferredWorkoutIsIndoor")
        let tomorrowPrimerDrill = PreRunDrill(
            id: primerDrillId,
            previousCadence: calibratedCadenceFloor,
            targetCadence: primerTarget,
            readinessState: tomorrowReadinessState,
            isIndoor: isIndoorPreferred
        )
        let totalTomorrowPrimerSecs = tomorrowPrimerDrill.generatePhases().reduce(0) { $0 + $1.durationSeconds }
        let tomorrowPrimerMins = totalTomorrowPrimerSecs / 60
        let tomorrowPrimerSecs = totalTomorrowPrimerSecs % 60
        let primerDuration = tomorrowPrimerSecs == 0 ? "\(tomorrowPrimerMins) min" : "\(tomorrowPrimerMins)m \(tomorrowPrimerSecs)s"

        let tomorrowDate = Calendar.current.date(byAdding: .day, value: 1, to: context.now) ?? context.now
        let tomorrowWeekday = TrainingCalendar.weekdayFormatter.string(from: tomorrowDate)
        let microcycle = generateMicrocycle(
            activeGoal: context.activeGoal,
            now: context.now,
            runRecords: runRecords,
            profile: RunnerProfile.compute(from: runRecords, trainingGoal: context.activeGoal, now: context.now),
            useMetric: context.useMetric,
            isRecoveryWindow: needsRecoveryFlush,
            startsAfterTomorrow: true,
            recoveryHoursRemaining: (needsRecoveryFlush || wasHardSession) ? 48.0 : 0.0,
            hasRecentLongRun: false,
            consecutiveRunDays: streakSummary.consecutiveRunDays,
            isTomorrowRest: false,
            subjectiveDistress: subjectiveDistress
        )

        let totalTomorrowMins = (tomorrowIntent == .fullRest) ? 0 : (tomorrowPrimerMins + mainRunDurationMinutes)
        let effectiveTomorrowDurationBand: String = {
            if tomorrowIntent == .fullRest {
                return "Full Rest Day"
            }
            return "\(totalTomorrowMins) Min"
        }()

        return PrescribedDailySession(
            targetGoal: context.activeGoal,
            sessionTitle: tomorrowTitle,
            durationBand: effectiveTomorrowDurationBand,
            paceBand: paceBand,
            hrCap: hrCap,
            cadenceFloor: cadenceFloor,
            groundedRationale: rationale,
            readinessStateText: needsRecoveryFlush
                ? "Scheduled Active Recovery Window"
                : (wasHardSession ? "Aerobic Consolidation (Step-Down)" : "Aerobic Progression"),
            readinessTriggerLead: {
                guard needsRecoveryFlush || wasHardSession else { return nil }
                if subjectiveDistress {
                    return "Subjective distress override applied."
                }
                if let load = cumulativeLoad, load.runCount > 1 {
                    return "Today's \(load.runCount) sessions generated substantial cumulative training load (\(Int(load.totalDurationSeconds / 60)) min)."
                }
                return "Today's \(todayRun.detectedTypeRaw) generated substantial training load."
            }(),
            primerDrillId: primerDrillId,
            primerDrillTitle: primerTitle,
            primerTargetCadence: primerTarget,
            primerWorkDescription: primerWork,
            primerPhasesDuration: primerDuration,
            isTrimmed: needsRecoveryFlush,
            microcycle: microcycle,
            mainSessionTemplateId: needsRecoveryFlush ? .recoveryJog : .zone2Run,
            mainRunDurationMinutes: mainRunDurationMinutes,
            primerDurationMinutes: tomorrowIntent == .fullRest ? 0 : tomorrowPrimerMins,
            completedPrimerRun: nil,
            intent: tomorrowIntent,
            dayLabel: tomorrowWeekday,
            isToday: false,
            readinessState: tomorrowReadinessState,
            athleteBaselineCadence: baseCadence
        )
    }

    // MARK: - Snapshot & Utilities

    @MainActor
    private static func buildSnapshot(from run: RunRecord, useMetric: Bool) -> RunRecordSnapshot {
        let durMin = Int(run.duration) / 60
        let durSec = Int(run.duration) % 60
        let durStr = String(format: "%d:%02d", durMin, durSec)

        let distMeters = run.totalDistanceMeters > 0 ? run.totalDistanceMeters : run.effectiveWorkingDistanceMeters
        let distStr: String
        if useMetric {
            distStr = String(format: "%.2f km", distMeters / 1000.0)
        } else {
            distStr = String(format: "%.2f mi", distMeters / 1609.344)
        }

        let gradeInput = RunGradeInput(
            type: run.detectedTypeRaw,
            isHard: run.detectedTypeRaw.localizedCaseInsensitiveContains("Interval") || run.detectedTypeRaw.localizedCaseInsensitiveContains("Tempo"),
            percentZone4: run.percentZone4,
            cadence: Int(run.workingAvgCadence.rounded()),
            workPaces: [],
            paceDeltaVsBaseline: nil,
            hrDeltaVsBaseline: nil,
            cadenceFade: run.framboiseTags.contains(FramboiseReadinessTag.cadenceFade),
            cardiacDrift: run.framboiseTags.contains(FramboiseReadinessTag.cardiacDrift)
        )
        let grade = RunGrade.evaluate(gradeInput).grade

        let prefix = (run.isIndoor == true) ? "Indoor " : ""
        let isPrimer = isShortPrimerWorkout(run)
        let displayType: String = {
            if let drillName = run.prescribedDrillName {
                if isPrimer || drillName.localizedCaseInsensitiveCompare(run.normalizedClassification) == .orderedSame {
                    return "\(prefix)\(drillName)"
                } else {
                    return "\(prefix)\(drillName) (\(run.normalizedClassification))"
                }
            }
            return "\(prefix)\(run.normalizedClassification)"
        }()

        return RunRecordSnapshot(
            id: run.id,
            date: run.date,
            workoutType: displayType,
            durationFormatted: durStr,
            distanceFormatted: distStr,
            letterGrade: grade,
            isIndoor: run.isIndoor ?? false,
            isPrimerDrill: isPrimer,
            additionalCompletedRuns: [],
            sourceRunRecordID: run.id
        )
    }

    @MainActor
    private static func buildSnapshots(
        from run: RunRecord,
        baselineCadence: Double? = nil,
        useMetric: Bool
    ) -> [RunRecordSnapshot] {
        guard let offset = run.primerSegmentEndOffsetSeconds, offset > 0 else {
            return [buildSnapshot(from: run, useMetric: useMetric)]
        }
        let primerSnap = buildPrimerSliceSnapshot(
            from: run,
            primerEndOffset: offset,
            baselineCadence: baselineCadence,
            useMetric: useMetric
        )
        let mainDur = max(0.0, run.duration - offset)
        guard mainDur >= 300.0 else {
            return [primerSnap]
        }
        let mainSnap = buildMainRunSliceSnapshot(from: run, primerEndOffset: offset, useMetric: useMetric)
        return [primerSnap, mainSnap]
    }

    private static func derivedPrimerSnapshotID(from runID: UUID) -> UUID {
        var uuidBytes = runID.uuid
        uuidBytes.15 ^= 0x01
        return UUID(uuid: uuidBytes)
    }

    private static func slicedPrimerAndMainDistances(from run: RunRecord, primerEndOffset: Double) -> (primerMeters: Double, mainMeters: Double) {
        let totalMeters = run.totalDistanceMeters > 0 ? run.totalDistanceMeters : run.effectiveWorkingDistanceMeters
        if !run.buckets.isEmpty {
            let split = TelemetrySliceCore.splitBuckets(
                run.buckets.map { $0.toTelemetryBucket() },
                atOffsetSeconds: primerEndOffset,
                workoutStart: run.date
            )
            let pDist = split.primer.map(\.distanceMeters).reduce(0, +)
            let mDist = split.mainRun.map(\.distanceMeters).reduce(0, +)
            if pDist > 0 || mDist > 0 {
                return (pDist, mDist)
            }
        }
        guard run.duration > 0 else { return (totalMeters, 0.0) }
        let ratio = min(1.0, max(0.0, primerEndOffset / run.duration))
        let pDist = totalMeters * ratio
        return (pDist, max(0.0, totalMeters - pDist))
    }

    private static func formatSnapshotDurationAndDistance(
        durationSeconds: Double,
        distanceMeters: Double,
        useMetric: Bool
    ) -> (duration: String, distance: String) {
        let durMin = max(0, Int(durationSeconds)) / 60
        let durSec = max(0, Int(durationSeconds)) % 60
        let durStr = String(format: "%d:%02d", durMin, durSec)
        let distStr = useMetric
            ? String(format: "%.2f km", distanceMeters / 1000.0)
            : String(format: "%.2f mi", distanceMeters / 1609.344)
        return (durStr, distStr)
    }

    @MainActor
    private static func buildPrimerSliceSnapshot(
        from run: RunRecord,
        primerEndOffset: Double,
        baselineCadence: Double? = nil,
        useMetric: Bool
    ) -> RunRecordSnapshot {
        let primerDur = min(run.duration, primerEndOffset)
        let (primerMeters, _) = slicedPrimerAndMainDistances(from: run, primerEndOffset: primerEndOffset)
        let formatted = formatSnapshotDurationAndDistance(
            durationSeconds: primerDur,
            distanceMeters: primerMeters,
            useMetric: useMetric
        )
        let prefix = (run.isIndoor == true) ? "Indoor " : ""
        let drillTitle = run.prescribedDrillName ?? "Pre-Run Primer"
        let resolvedDrill = PreRunDrillId.resolve(from: drillTitle)
        let grade: String = {
            guard let drillId = resolvedDrill else { return "A" }
            let adherence = DrillExecutionScorecard.calculateAdherence(
                runRecord: run,
                drillId: drillId,
                baselineCadence: baselineCadence
            )
            switch adherence.tier {
            case .exceeded: return "A+"
            case .met: return "A"
            case .partiallyMet: return "B"
            case .notMet: return "C"
            }
        }()
        let hasMainRemainder = max(0.0, run.duration - primerEndOffset) >= 300.0
        return RunRecordSnapshot(
            id: hasMainRemainder ? derivedPrimerSnapshotID(from: run.id) : run.id,
            date: run.date,
            workoutType: "\(prefix)\(drillTitle)",
            durationFormatted: formatted.duration,
            distanceFormatted: formatted.distance,
            letterGrade: grade,
            isIndoor: run.isIndoor ?? false,
            isPrimerDrill: true,
            additionalCompletedRuns: [],
            sourceRunRecordID: run.id
        )
    }

    @MainActor
    private static func buildMainRunSliceSnapshot(
        from run: RunRecord,
        primerEndOffset: Double,
        useMetric: Bool
    ) -> RunRecordSnapshot {
        let mainDur = max(0.0, run.duration - primerEndOffset)
        let (_, mainMeters) = slicedPrimerAndMainDistances(from: run, primerEndOffset: primerEndOffset)
        let formatted = formatSnapshotDurationAndDistance(
            durationSeconds: mainDur,
            distanceMeters: mainMeters,
            useMetric: useMetric
        )
        let prefix = (run.isIndoor == true) ? "Indoor " : ""
        let (mainCadence, mainPercentZone4): (Int, Double) = {
            guard !run.buckets.isEmpty else {
                return (Int(run.workingAvgCadence.rounded()), run.percentZone4)
            }
            let split = TelemetrySliceCore.splitBuckets(
                run.buckets.map { $0.toTelemetryBucket() },
                atOffsetSeconds: primerEndOffset,
                workoutStart: run.date
            )
            let trimmed = FramboiseCore.filterRunningSamples(buckets: split.mainRun)
            let working = FramboiseCore.calculateWorkingAverages(
                trimmed: trimmed,
                rawWorkoutDuration: mainDur,
                rawWorkoutDistance: mainMeters,
                originalBucketCount: split.mainRun.count,
                rawAvgStrideLength: nil
            )
            let resolvedCadence = Int((working.workingCadence > 0 ? working.workingCadence : run.workingAvgCadence).rounded())
            let resolvedZ4: Double = {
                guard !trimmed.isEmpty, trimmed.contains(where: { $0.heartRateBPM > 0 }) else {
                    return run.percentZone4
                }
                let ceilings = calibratedCeilings(for: run)
                let maxHR = ceilings.map { Double($0.zone4TempoBPM) / 0.85 } ?? 190.0
                return FramboiseCore.calculatePercentZone4(bucketHRs: trimmed.map(\.heartRateBPM), maxHR: maxHR)
            }()
            return (resolvedCadence, resolvedZ4)
        }()
        let gradeInput = RunGradeInput(
            type: run.detectedTypeRaw,
            isHard: run.detectedTypeRaw.localizedCaseInsensitiveContains("Interval")
                || run.detectedTypeRaw.localizedCaseInsensitiveContains("Tempo"),
            percentZone4: mainPercentZone4,
            cadence: mainCadence,
            workPaces: [],
            paceDeltaVsBaseline: nil,
            hrDeltaVsBaseline: nil,
            cadenceFade: run.framboiseTags.contains(FramboiseReadinessTag.cadenceFade),
            cardiacDrift: run.framboiseTags.contains(FramboiseReadinessTag.cardiacDrift)
        )
        let grade = RunGrade.evaluate(gradeInput).grade
        return RunRecordSnapshot(
            id: run.id,
            date: run.date.addingTimeInterval(primerEndOffset),
            workoutType: "\(prefix)\(run.normalizedClassification)",
            durationFormatted: formatted.duration,
            distanceFormatted: formatted.distance,
            letterGrade: grade,
            isIndoor: run.isIndoor ?? false,
            isPrimerDrill: false,
            additionalCompletedRuns: [],
            sourceRunRecordID: run.id
        )
    }

    // MARK: - Date-Addressable Planner (Pure OOP Timeline)

    /// Deterministically computes the planned session for any target date given an active DailyTrainingState.
    @MainActor
    public static func plannedSession(
        on targetDate: Date,
        state dailyState: DailyTrainingState,
        runRecords: [RunRecord] = [],
        activeGoal: String = "Base Building",
        profile: RunnerProfile? = nil,
        useMetric: Bool = true,
        now: Date = Date(),
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) -> PlannedSession {
        let effectiveProfile = profile ?? RunnerProfile.compute(from: runRecords, trainingGoal: activeGoal, now: now)
        let ceilings = calibratedCeilings(from: runRecords, now: now)
        let targetDay = calendar.startOfDay(for: targetDate)
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today

        // 0. Target day is Today: Return today's exact synthesized prescription
        if targetDay == today {
            switch dailyState {
            case .preRun(let session):
                let mins = session.isRestDay ? 0 : (session.completedPrimerRun != nil ? session.remainingDurationMinutes : session.totalDurationMinutes)
                return PlannedSession(
                    kind: session.isRestDay ? .rest : .run,
                    intent: session.intent,
                    title: session.sessionTitle,
                    minutesLow: mins,
                    minutesHigh: mins,
                    paceBand: session.isRestDay ? nil : session.paceBand,
                    hrCap: session.hrCap,
                    cadenceFloor: session.cadenceFloor > 0 ? session.cadenceFloor : nil,
                    primerTitle: session.isRestDay ? nil : session.primerDrillTitle,
                    adjustmentTriggers: session.isTrimmed ? ["readiness_adjusted"] : [],
                    provisional: false
                )
            case .completedToday(let completedRun, _):
                let todayRuns = runRecords.filter { calendar.isDateInToday($0.date) && !$0.isDeleted }
                let durMins = max(1, Int((todayRuns.reduce(0.0) { $0 + $1.duration } / 60.0).rounded()))
                return PlannedSession(
                    kind: .run,
                    title: completedRun.workoutType,
                    minutesLow: durMins,
                    minutesHigh: durMins,
                    paceBand: nil,
                    hrCap: "< \(ceilings?.zone2BaseBPM ?? 152) BPM",
                    cadenceFloor: effectiveProfile.heightAdjustedCadenceFloor,
                    primerTitle: nil,
                    adjustmentTriggers: ["completed_today"],
                    provisional: false
                )
            }
        }

        // 1. Target day is Tomorrow: Return tomorrow's exact prescription (matching Workouts tab)
        if targetDay == tomorrow {
            let tomorrowSession: PrescribedDailySession
            switch dailyState {
            case .completedToday(_, let tomorrow):
                tomorrowSession = tomorrow
            case .preRun(let todaySession):
                let microDay = todaySession.microcycle.first(where: {
                    if let d = $0.date {
                        return calendar.isDate(d, inSameDayAs: tomorrow)
                    }
                    return $0.id == "day-1"
                })
                let isRest = microDay?.isRestDay ?? false
                let title = microDay?.sessionTitle ?? "Zone 2 Easy Aerobic Base"
                var cal = calendar
                cal.firstWeekday = 1
                let weekday = cal.component(.weekday, from: tomorrow)
                let template = templateSessionForWeekday(weekday: weekday, activeGoal: activeGoal, profile: effectiveProfile, useMetric: useMetric)
                let (minsLow, minsHigh): (Int, Int) = {
                    if isRest { return (0, 0) }
                    if title.contains("Recovery Flush") { return (35, 40) }
                    return (template.minutesLow, template.minutesHigh)
                }()
                let tomorrowIntent: DailySessionIntent = {
                    if isRest { return .fullRest }
                    if title.contains("Recovery Flush") { return .recoveryFlush }
                    return .train
                }()
                let resolvedPaceBand: String? = {
                    if isRest { return nil }
                    let weightedBase = computeWeightedBaseline(from: runRecords, priorTo: now)
                    let anchorPace = resolveFitnessAnchorPace(from: runRecords, priorTo: now, fallbackBaselinePace: weightedBase.pace)
                    let zones = TrainingZoneCore.calculateZones(anchorPaceSecPerKm: anchorPace, activeGoal: activeGoal)
                    if title.contains("Recovery Flush") {
                        return zones.zone1Recovery.formatted(useMetric: useMetric)
                    } else if title.contains("Threshold") || title.contains("Surges") || title.contains("Tempo") {
                        return zones.zone4Threshold.formatted(useMetric: useMetric)
                    } else if title.contains("Intervals") || title.contains("Rhythm") {
                        return zones.zone5Interval.formatted(useMetric: useMetric)
                    } else if title.contains("Steady") {
                        return zones.zone3Steady.formatted(useMetric: useMetric)
                    }
                    return template.paceBand ?? zones.zone2AerobicBase.formatted(useMetric: useMetric)
                }()
                return PlannedSession(
                    kind: isRest ? .rest : .run,
                    intent: tomorrowIntent,
                    title: title,
                    minutesLow: minsLow,
                    minutesHigh: minsHigh,
                    paceBand: resolvedPaceBand,
                    hrCap: isRest ? "HR: Rest / < 125 BPM" : (tomorrowIntent == .recoveryFlush ? "HR: < \(ceilings?.zone1RecoveryBPM ?? 135) BPM" : (template.hrCap ?? "HR: < \(ceilings?.zone2BaseBPM ?? 150) BPM")),
                    cadenceFloor: isRest ? nil : (template.cadenceFloor ?? effectiveProfile.heightAdjustedCadenceFloor),
                    primerTitle: isRest ? nil : template.primerTitle,
                    adjustmentTriggers: todaySession.isTrimmed ? ["recovery_window"] : [],
                    provisional: true
                )
            }

            var triggers: [String] = []
            if tomorrowSession.isRestDay {
                triggers.append("volume_compression")
            }
            if tomorrowSession.isTrimmed {
                triggers.append("recovery_window")
            }

            let mins = tomorrowSession.isRestDay ? 0 : (tomorrowSession.completedPrimerRun != nil ? tomorrowSession.remainingDurationMinutes : tomorrowSession.totalDurationMinutes)
            return PlannedSession(
                kind: tomorrowSession.isRestDay ? .rest : .run,
                intent: tomorrowSession.intent,
                title: tomorrowSession.sessionTitle,
                minutesLow: mins,
                minutesHigh: mins,
                paceBand: tomorrowSession.isRestDay ? nil : tomorrowSession.paceBand,
                hrCap: tomorrowSession.hrCap,
                cadenceFloor: tomorrowSession.cadenceFloor > 0 ? tomorrowSession.cadenceFloor : nil,
                primerTitle: tomorrowSession.isRestDay ? nil : tomorrowSession.primerDrillTitle,
                adjustmentTriggers: triggers,
                provisional: false
            )
        }

        // 2. Target day within active microcycle horizon (match by calendar date first, fallback to dayOffset)
        let microcycle = dailyState.upcomingMicrocycle
        if let matchedDay = microcycle.first(where: {
            guard let d = $0.date else { return false }
            return calendar.isDate(d, inSameDayAs: targetDay)
        }) {
            if let planned = matchedDay.plannedSession {
                return planned
            }
        }

        let dayOffset = calendar.dateComponents([.day], from: today, to: targetDay).day ?? 0
        if dayOffset >= 2 && dayOffset <= 5 {
            if let matchedDay = microcycle.first(where: { $0.id == "day-\(dayOffset)" }),
               let planned = matchedDay.plannedSession {
                return planned
            }
        }

        // 3. Past days or beyond the microcycle: pure weekly template
        var cal = calendar
        cal.firstWeekday = 1
        let weekday = cal.component(.weekday, from: targetDay)
        let template = templateSessionForWeekday(weekday: weekday, activeGoal: activeGoal, profile: effectiveProfile, useMetric: useMetric)
        if template.kind == .rest { return template }

        let weightedBase = computeWeightedBaseline(from: runRecords, priorTo: now)
        let anchorPace = resolveFitnessAnchorPace(from: runRecords, priorTo: now, fallbackBaselinePace: weightedBase.pace)
        let zones = TrainingZoneCore.calculateZones(anchorPaceSecPerKm: anchorPace, activeGoal: activeGoal)
        let spec = SessionHorizonCore.templateSpecForWeekday(
            weekday: weekday,
            activeGoal: activeGoal,
            experienceLevel: effectiveProfile.experienceLevel,
            useMetric: useMetric
        )
        let resolvedPace: String = {
            switch spec.intensityZone {
            case .rest: return ""
            case .zone1Flush: return zones.zone1Recovery.formatted(useMetric: useMetric)
            case .zone2Base: return zones.zone2AerobicBase.formatted(useMetric: useMetric)
            case .zone3Steady: return zones.zone3Steady.formatted(useMetric: useMetric)
            case .zone4Tempo: return zones.zone4Threshold.formatted(useMetric: useMetric)
            case .zone5Interval: return zones.zone5Interval.formatted(useMetric: useMetric)
            }
        }()

        return PlannedSession(
            kind: template.kind,
            intent: template.intent,
            title: template.title,
            minutesLow: template.minutesLow,
            minutesHigh: template.minutesHigh,
            paceBand: resolvedPace.isEmpty ? template.paceBand : resolvedPace,
            hrCap: template.hrCap,
            cadenceFloor: template.cadenceFloor,
            primerTitle: template.primerTitle,
            adjustmentTriggers: template.adjustmentTriggers,
            provisional: true
        )
    }

    /// Deterministically computes the planned session for any target date.
    /// Invariant: Target date session is pure and stable regardless of query window.
    @MainActor
    public static func plannedSession(
        on targetDate: Date,
        runRecords: [RunRecord],
        activeGoal: String,
        profile: RunnerProfile,
        useMetric: Bool,
        now: Date = Date(),
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) -> PlannedSession {
        let dailyState = DailyTrainingStateStore.shared.resolveState(
            runRecords: runRecords,
            activeGoal: activeGoal,
            experienceLevel: profile.experienceLevel,
            useMetric: useMetric,
            userHeightCm: profile.userHeightCm,
            now: now
        )
        return plannedSession(
            on: targetDate,
            state: dailyState,
            runRecords: runRecords,
            activeGoal: activeGoal,
            profile: profile,
            useMetric: useMetric,
            now: now,
            calendar: calendar
        )
    }

    /// Pure weekday template for goals (Sun = 1, Mon = 2, Tue = 3, Wed = 4, Thu = 5, Fri = 6, Sat = 7).
    public static func templateSessionForWeekday(
        weekday: Int,
        activeGoal: String,
        profile: RunnerProfile,
        useMetric: Bool
    ) -> PlannedSession {
        let spec = SessionHorizonCore.templateSpecForWeekday(
            weekday: weekday,
            activeGoal: activeGoal,
            experienceLevel: profile.experienceLevel,
            useMetric: useMetric
        )
        let isRest = spec.kind == "rest"
        let paceBand: String? = {
            if isRest { return nil }
            let matrix = TrainingZoneCore.calculateZones(
                anchorPaceSecPerKm: profile.baselinePace,
                activeGoal: activeGoal
            )
            return SessionSynthesisCore.resolvePaceBand(for: spec.intensityZone, matrix: matrix, useMetric: useMetric)
        }()
        return PlannedSession(
            kind: isRest ? .rest : .run,
            title: spec.title,
            minutesLow: spec.minutesLow,
            minutesHigh: spec.minutesHigh,
            paceBand: paceBand,
            primerTitle: spec.primerTitle,
            provisional: true
        )
    }

    @MainActor
    static func generateMicrocycle(
        activeGoal: String,
        now: Date,
        runRecords: [RunRecord] = [],
        profile: RunnerProfile? = nil,
        useMetric: Bool = true,
        isRecoveryWindow: Bool = false,
        startsAfterTomorrow: Bool = false,
        recoveryHoursRemaining: Double = 0.0,
        hasRecentLongRun: Bool = false,
        consecutiveRunDays: Int = 0,
        isTomorrowRest: Bool = false,
        subjectiveDistress: Bool = false
    ) -> [MicrocycleDay] {
        let effectiveProfile = profile ?? RunnerProfile.compute(from: runRecords, trainingGoal: activeGoal, now: now)
        let calendar = Calendar.current
        let startDate = startsAfterTomorrow
            ? (calendar.date(byAdding: .day, value: 2, to: now) ?? now)
            : (calendar.date(byAdding: .day, value: 1, to: now) ?? now)

        let raceTimestamp = UserDefaults.standard.double(forKey: "targetRaceDateTimestamp")
        let targetRaceDate = raceTimestamp > 0 ? Date(timeIntervalSince1970: raceTimestamp) : nil
        let finishSeconds = UserDefaults.standard.double(forKey: "targetFinishTimeSeconds")
        let targetFinishTime = finishSeconds > 0 ? finishSeconds : nil
        let daysPerWeek = UserDefaults.standard.integer(forKey: "targetDaysPerWeek")
        let targetDays = daysPerWeek > 0 ? daysPerWeek : nil
        let preferredLongDay = UserDefaults.standard.integer(forKey: "preferredLongRunWeekday")
        let preferredWeekday = preferredLongDay > 0 ? preferredLongDay : nil

        let targetDistanceKm: Double? = {
            if activeGoal.localizedCaseInsensitiveContains("5K") { return 5.0 }
            if activeGoal.localizedCaseInsensitiveContains("10K") { return 10.0 }
            if activeGoal.localizedCaseInsensitiveContains("Half") { return 21.0975 }
            if activeGoal.localizedCaseInsensitiveContains("Marathon") { return 42.195 }
            return nil
        }()
        let targetPaceSecPerKm: Double? = {
            guard let finish = targetFinishTime, let dist = targetDistanceKm, dist > 0 else { return nil }
            return finish / dist
        }()

        let context = AthleteSynthesisContext(
            activeGoal: activeGoal,
            experienceLevel: effectiveProfile.experienceLevel,
            useMetric: useMetric,
            userHeightCm: effectiveProfile.userHeightCm,
            now: now,
            calendar: calendar,
            targetDate: targetRaceDate,
            targetDistanceKm: targetDistanceKm,
            targetPaceSecPerKm: targetPaceSecPerKm,
            targetDaysPerWeek: targetDays,
            preferredLongRunWeekday: preferredWeekday,
            subjectiveDistress: subjectiveDistress
        )

        let activeRuns = runRecords.filter { !$0.isDeleted }
        let samples = activeRuns.map { $0.toSynthesisSample() }
        let ceilings = calibratedCeilings(from: runRecords, now: now)
        let readiness = ReadinessEvaluator.assess(runRecords: runRecords, now: now)
        let weeklyLoad = SessionSynthesisCore.weeklyRunCountAndMinutes(runs: samples, priorTo: now, calendar: calendar)

        let horizon = SessionHorizonCore.synthesizeHorizon(
            startDate: startDate,
            daysCount: 5,
            runs: samples,
            context: context,
            isTomorrowRecovery: !startsAfterTomorrow && isRecoveryWindow,
            isTomorrowRest: !startsAfterTomorrow && isTomorrowRest,
            hasRecentLongRun: hasRecentLongRun,
            recoveryHoursRemaining: recoveryHoursRemaining,
            isDeloadActive: readiness.state == .deload,
            trailingActiveDays: samples.isEmpty ? nil : weeklyLoad.count,
            zone1Ceiling: ceilings?.zone1RecoveryBPM ?? 135,
            zone2Ceiling: ceilings?.zone2BaseBPM ?? 148,
            zone4TempoCeiling: ceilings?.zone4TempoBPM ?? 158,
            zone5IntervalCeiling: ceilings?.zone5IntervalBPM ?? 168
        )

        return horizon.enumerated().map { index, day in
            let planned = PlannedSession(
                kind: day.spec.kind == "rest" ? .rest : .run,
                intent: day.spec.intent,
                title: day.spec.title,
                minutesLow: day.spec.minutesLow,
                minutesHigh: day.spec.minutesHigh,
                paceBand: day.spec.paceBand,
                hrCap: day.spec.hrCap,
                cadenceFloor: day.spec.cadenceFloor,
                primerTitle: day.spec.primerTitle,
                adjustmentTriggers: day.spec.adjustmentTriggers,
                provisional: day.spec.provisional
            )
            return MicrocycleDay(
                id: "day-\(index + 1)",
                dayLabel: day.dayLabel,
                sessionTitle: day.sessionTitle,
                iconName: day.iconName,
                isRestDay: day.isRestDay,
                date: day.date,
                plannedSession: planned
            )
        }
    }

    /// Generates human coaching relative references (e.g. "Thursday's Fartlek", "Yesterday's Tempo Run", "Today's Intervals", "Recent Fartlek").
    static func relativeWorkoutReference(for date: Date?, relativeTo now: Date, workoutType: String) -> String {
        guard let date else {
            return "Your recent \(workoutType)"
        }
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) {
            return "Today's \(workoutType)"
        }
        if calendar.isDateInYesterday(date) {
            return "Yesterday's \(workoutType)"
        }

        let startOfRun = calendar.startOfDay(for: date)
        let startOfNow = calendar.startOfDay(for: now)
        let daysAgo = calendar.dateComponents([.day], from: startOfRun, to: startOfNow).day ?? 0
        if daysAgo >= 2 && daysAgo <= 6 {
            let weekdayFormatter = DateFormatter()
            weekdayFormatter.locale = Locale(identifier: "en_US_POSIX")
            weekdayFormatter.dateFormat = "EEEE"
            let weekday = weekdayFormatter.string(from: date)
            return "\(weekday)'s \(workoutType)"
        }
        return "Recent \(workoutType)"
    }

    public typealias WeightedBaselineStats = RunalystCore.WeightedBaselineStats
    public typealias TrajectoryVerdict = RunalystCore.TrajectoryVerdict
    public typealias TrajectoryAssessment = RunalystCore.TrajectoryAssessment

    /// Evaluates physiological adaptation trajectory over 30 days comparing the last 15 days against the prior 15 days.
    public static func evaluate30DayTrajectory(
        from runs: [RunRecord],
        now: Date = Date()
    ) -> TrajectoryAssessment {
        let samples = runs.filter { !$0.isDeleted }.map { $0.toSynthesisSample() }
        return SessionSynthesisCore.evaluate30DayTrajectory(from: samples, now: now)
    }

    private static func mapToSynthesisSamples(from runRecords: [RunRecord]) -> [SynthesisRunSample] {
        runRecords.filter { !$0.isDeleted }.map { run -> SynthesisRunSample in
            var sample = run.toSynthesisSample()
            if let sig = run.signature {
                let scopedPhases: [PhaseSegment] = {
                    if let offset = run.primerSegmentEndOffsetSeconds,
                       offset > 0,
                       max(0.0, run.duration - offset) >= 300.0 {
                        return TelemetrySliceCore.slicePhaseSegments(
                            sig.phaseSegments.map { $0.toIntervalPhaseSegment() },
                            startSeconds: offset,
                            endSeconds: nil,
                            shiftToZero: false
                        ).map(PhaseSegment.init(from:))
                    }
                    return sig.phaseSegments
                }()
                let workSegments = scopedPhases.filter { $0.kind == "work" && $0.avgPace > 0 }
                if !workSegments.isEmpty {
                    let totalWorkSec = workSegments.reduce(0.0) { $0 + $1.durationSeconds }
                    if totalWorkSec > 0 {
                        let workPace = workSegments.reduce(0.0) { $0 + $1.avgPace * $1.durationSeconds } / totalWorkSec
                        sample = SynthesisRunSample(
                            id: sample.id,
                            date: sample.date,
                            durationSeconds: sample.durationSeconds,
                            distanceMeters: sample.distanceMeters,
                            workingAvgPaceSecPerKm: workPace,
                            workingAvgCadenceSPM: sample.workingAvgCadenceSPM,
                            workingAvgHeartRateBPM: sample.workingAvgHeartRateBPM,
                            percentZone4: sample.percentZone4,
                            detectedType: sample.detectedType,
                            isPrimer: sample.isPrimer,
                            hadCardiacDrift: sample.hadCardiacDrift,
                            driftBPM: sample.driftBPM,
                            hadCadenceFade: sample.hadCadenceFade,
                            efficiencyFactor: sample.efficiencyFactor,
                            verticalOscillationCm: sample.verticalOscillationCm,
                            strideLengthMeters: sample.strideLengthMeters,
                            verticalRatio: sample.verticalRatio
                        )
                    }
                }
            }
            return sample
        }
    }

    /// Computes duration- and classification-weighted 30-day baseline statistics matching the canonical athletic model.
    public static func computeWeightedBaselineStats(
        from runRecords: [RunRecord],
        priorTo date: Date = Date()
    ) -> WeightedBaselineStats? {
        let samples = mapToSynthesisSamples(from: runRecords)
        return SessionSynthesisCore.computeWeightedBaselineStats(from: samples, priorTo: date)
    }

    /// Computes duration- and classification-weighted 30-day baseline stats matching RunAnalyzerActor.
    /// Falls back to unweighted mean if valid runs < 3 to ensure predictable cold-start and test behavior.
    static func computeWeightedBaseline(from runRecords: [RunRecord], priorTo date: Date) -> (pace: Double, cadence: Int) {
        let samples = mapToSynthesisSamples(from: runRecords)
        return SessionSynthesisCore.computeWeightedBaseline(from: samples, priorTo: date)
    }

    /// Resolves a fitness-proximate threshold anchor pace across trailing 30-day working quality/steady runs
    /// so Zone 4/5 targets match demonstrated capacity rather than easy/recovery averages.
    static func resolveFitnessAnchorPace(
        from runRecords: [RunRecord],
        priorTo date: Date,
        fallbackBaselinePace: Double
    ) -> Double {
        let cal = Calendar(identifier: .gregorian)
        let thirtyDaysAgo = cal.date(byAdding: .day, value: -30, to: date) ?? date.addingTimeInterval(-30 * 86400)
        let anchorSamples = mapToSynthesisSamples(from: runRecords)
            .filter { $0.date >= thirtyDaysAgo && $0.date <= date }
            .map { sample in
                TrainingZoneAnchorSample(
                    workingAvgPaceSecPerKm: sample.workingAvgPaceSecPerKm,
                    workingAvgHeartRateBPM: sample.workingAvgHeartRateBPM,
                    percentZone4: sample.percentZone4,
                    detectedType: sample.detectedType,
                    durationSeconds: sample.durationSeconds,
                    isPrimer: sample.isPrimer
                )
            }
        return TrainingZoneCore.resolveFitnessAnchorPace(
            samples: anchorSamples,
            fallbackBaselinePaceSecPerKm: fallbackBaselinePace
        )
    }
}
