## Context

On `2026-11-23` (`08:06:00–08:51:06 EST`), an end-to-end indoor treadmill session (`RunRecord PK=97`, `5.75 km` / `45:06`, `2.8.0 (11)` on iPhone 15 Pro + Apple Watch Series 11) was captured alongside live WatchConnectivity payloads (`ApplicationContext` / `ReceivedApplicationContext`), SwiftData persistence (`default.store`), `UserDefaults`, and three UI screenshots (Dashboard live companion card at `33:02`, Workouts Today card, and Workouts Primer + Upcoming Schedule).

Cross-referencing runtime telemetry against `RunalystCore`, `Runalyst`, and `RunalystWatch` surfaced 13 verified defects across four coupled layers:
1. **Watch-Phone Context Hydration & Snapshot Presentation**: `WatchCalibrationBridge.lastPublishedContext` is `@ObservationIgnored` and in-memory only, so waking iPhone on `requestContextSync` sends `AthleteCalibrationCore.fallbackProfile` (`maxHR: 188.4`, `isFallback: true`), bare `.steady`, and `isTodayCompleted: false` (`08:54`, three minutes after `PK=97` synced). Simultaneously, `WatchLiveRunSnapshot` kept `"Cadence Pyramids"` as the header at `33:02`, rendered `"Too Slow"` indoors alongside `"Protecting Zone"` + `"EASE EFFORT"`, wrote `"Paused."` into the `.completed` track accessibility summary, and showed `"134 SPM"` alongside `"Held steady 153 SPM turnover"` on the debrief.
2. **Prescription & Zone Synthesis**: Dashboard flagged `"Cumulative Strain"` / `"Ease Up on Volume"` (`TrajectoryVerdict.easeUp`) and `SessionHorizonCore` downgraded Tue/Wed to Rest Days, yet `SessionSynthesisEngine` prescribed `"10K Threshold Surges"` for Today (omitting the `.easeUp` check); `TrainingZoneCore.calculateZones` received the slow-skewed 30-day average `basePace` (`~7:33/km`), setting threshold belt pace to `7:23–7:38/km` (Watch `7:40/km`) instead of demonstrated tempo capacity (`~6:15–6:30/km`); and `SessionPlanCore` hardcoded `steps: []` on `.mainRun`, omitting the promised `4m in • 4x (3m / 3m) • 7m out` steps.
3. **Ingestion, Trimming & Classification**: `FramboiseCore.filterRunningSamples` trimmed ~82 buckets (`1236.2 s`, `1.65 km`) partly because `WorkoutManager` omits `.stepCount` authorization and brief wrist-glance cadence dips (`< 125 SPM`) at running speed were hard-dropped; `IntervalSegmenterCore.segmentPhases` accumulated `elapsed += b.durationSeconds` from `0` instead of `bucket.timestamp`, pulling phase end time left from `40:34` to `34:00`; and `HealthKitManager.generateOverlappingWindows` bypassed `TreadmillKinematicsCore` wrist smoothing by recomputing pace from raw `distanceMeters`, causing `RunClassifierCore` + `ModelManager` to override CoreML `"Tempo Run"` (`0.625`) with deterministic `"Intervals"` (`1.0`).
4. **Primer Target Metadata, AI Prompts & Tile Copy**: Watch `.segment` events omitted `RunalystTargetCadence`, grading `Cadence Pyramids` against fallback `150 SPM` (`3/4`) instead of prescribed `152–158 SPM` (`2/4`); Tier 3 waveform evaluation left per-rep pace/duration `nil` (`:::`); `RunAnalyzerActor` injected `"prolonged ground contact"` and synthetic `9.5 cm` oscillation without GCT/footpod telemetry; and `DrillScheduleCore+Breakdown.shortWorkSummary` clipped `"4x 30s (+5s ra..."` in `DrillPrimerCardView`.

## Goals / Non-Goals

### Goals
- Ensure `WatchCalibrationBridge` survives background iOS wakes without sending `isFallback: true` or `isTodayCompleted: false` when persisted calibration and today's completed runs exist.
- Enforce physiological safety parity across Dashboard, Today's Session, and Upcoming Horizon whenever `TrajectoryVerdict == .easeUp`.
- Anchor `TrainingZoneCore` zones to demonstrated working quality/threshold fitness rather than walk/recovery-diluted 30-day averages, and emit structured Watch `PrescribedStep` arrays for structured Main Runs (`10K Threshold Surges`, `5K Rhythm Intervals`, `Tempo Surges`).
- Preserve real workout-relative timestamps across trimmed gaps in `IntervalSegmenterCore`, honor indoor wrist pace smoothing during classification, prevent steady tempo main runs from promoting to deterministic `Intervals (1.0)`, and collect `.stepCount` on Watch.
- Preserve `RunalystTargetCadence` end-to-end from Watch `.segment` events into `drillTarget:` tags, populate Tier 3 per-rep pace/duration telemetry, eliminate unmeasured GCT/oscillation claims in AI prompts, and prevent `MiniStatTile` text truncation.

### Non-Goals
- **No Launch-Time Historical SwiftData Repair Loops**: In compliance with the Zero Redundant Compute & Repairs rule (`AGENTS.md`), this design will not scan or rewrite all historical `RunRecord` rows at app launch; fixes apply to new HealthKit ingestions and user-triggered pull-to-refresh (`HealthKitManager.refreshWorkoutMetrics`).
- **No Schema Version Bump**: No new persistent SwiftData `@Model` stored properties are required; all persistence fixes use existing `RunRecord` columns, `framboiseTags`, and `UserDefaults` / App Group storage.

## Decisions

### Decision 1: Persist `WatchPacingContext` & Hydrate From Persisted Store on `requestContextSync`
- **Choice**: Persist the latest `WatchPacingContext` JSON (`"runalyst_persisted_watch_pacing_context"`) in `UserDefaults.standard` inside `WatchCalibrationBridge.publish(context:)` and restore it during `WatchCalibrationBridge.init()` (and inside `sendPacingContext()` when `lastPublishedContext == nil`). If no persisted context exists yet, hydrate `AthleteCalibrationCore.Profile` from persisted `MacroProfile` (`Runalyst_persisted_macro_profile` / `AthleteCalibrationCore.hydrateFromMacroProfile`) plus today's `DailyTrainingStateStore` completion status before falling back to `fallbackProfile(age:)`.
- **Rationale**: `WCSessionDelegate` frequently wakes the iOS app in the background (`requestContextSync`) before `ContentView.syncData()` finishes SwiftData queries. Persisting the encoded `WatchPacingContext` guarantees instant, accurate context replies (`isFallback: false`, active `sessionPlan`, `isTodayCompleted`) in O(1) without blocking WCSession callbacks on async HealthKit fetches.
- **Alternative Considered**: Querying SwiftData `ModelContainer` directly inside `WCSessionDelegate` (`WatchCalibrationBridge`). Rejected because `ModelContext` is not `Sendable`, WCSession callbacks require rapid synchronous/main-actor responses, and `WatchCalibrationBridge` intentionally stays decoupled from SwiftData persistence.

### Decision 2: Active-Segment Header Priority, Contradiction-Free Deviation, & Completed Track State (`RunalystCore`)
- **Choice**:
  1. **`WatchCompanionStateCore.swift`**: Update `WatchLiveRunSnapshot.headerTitle` resolution order for active states (`phase != .completed && phase != .paused`):
     `segmentTitle` (trimmed non-empty) -> `prescribedDrillTitle` (trimmed non-empty) -> `runIntent.title`.
     In `WatchLiveRunSnapshot.from(...)`, when `isCompleted == true`: set `deviationTitle: ""` and `biometricStatusLabel: "Session Complete"` (with `biometricStatusToken: .cadenceGreen` or `.neutral` rather than forwarding cooldown `.recover` / `"Locked In"` / `"Too Slow"`).
  2. **`AdaptivePacingCore+Presentation.swift`**: Replace `deviationTitle(for:)` with `resolveDeviationTitle(for deviation: PaceDeviation, location: PacingLocation, state: PacingState, activeBlock: AdaptiveBlockState) -> String`: return `""` when `location == .indoor || state == .recover || activeBlock.kind == .effortEase || activeBlock.kind == .cooldownFloor`.
  3. **`LiveTrackCore.swift` & `TelemetryEngine.swift`**: Add `isCompleted: Bool = false` parameter to `LiveTrackCalculator.calculateSnapshot(...)` and `LiveTrackCalculator.buildAccessibilitySummary(...)` (default `false` for backward source compatibility). Keep `strideFrequencyHz` at `0` when `isPaused || isCompleted`, while `buildAccessibilitySummary` emits `"Completed. \(lapHeaderLabel), \(totalDistanceFormatted) total."` when `isCompleted == true` and `"Paused. ..."` only when `isPaused && !isCompleted`. `TelemetryEngine.finalizeTrackSnapshot()` passes `isPaused: false, isCompleted: true`.
  4. **`WatchRunDebriefCore.swift`**: Extract a single `resolvedWorkingCadenceSPM: Int?` helper prioritizing `mainRunCadenceSum` (`>= 30` samples), then `runningCadenceSum` (`>= 30` samples), then `totalCadenceSum` (`cadenceSampleCount > 0`), and use that same value for `averageCadenceFormatted` so the debrief stat cell (`153 SPM`) and `formInsightBullet` (`"Held steady 153 SPM turnover..."`) never contradict each other.
- **Rationale**: Keeps all presentation rules inside `RunalystCore` (Hollow Views `WatchLiveCompanionBannerView` and `LiveActivityTrackViews` require zero conditional math).
- **Alternative Considered**: Filtering `"Too Slow"` in `WatchLiveCompanionBannerView.swift`. Rejected because putting presentation gating logic in SwiftUI Views violates the Hollow View Doctrine (`GEMINI.md` Section 3).

### Decision 3: Unified `.easeUp` Safety Gate, Fitness-Anchored Zones & Structured Main Run Steps
- **Choice**:
  1. **Unified `.easeUp` Gate (`SessionSynthesisCore.swift` + `SessionSynthesisEngine.swift`)**: Add a pure helper `SessionSynthesisCore.shouldDowngradeForStrain(readinessState: String, trajectoryVerdict: TrajectoryVerdict, hadCardiacDrift: Bool, subjectiveDistress: Bool) -> Bool` (returning `true` when `trajectoryVerdict == .easeUp`). Inside `SessionSynthesisEngine.synthesizePreRunPrescription(...)`, evaluate `SessionSynthesisCore.evaluate30DayTrajectory` on `synthesisSamples` before quality selection and pass `.easeUp` into the downgrade branch (downgrading quality work to Zone 2 Easy Aerobic or Zone 1 Active Recovery with trimmed duration and `"Cumulative Strain"` trigger lead, matching Dashboard and `SessionHorizonCore`).
  2. **Fitness-Anchored Zone Calculation (`TrainingZoneCore.swift`)**: Add `TrainingZoneCore.resolveFitnessAnchorPace(samples: [TrainingZoneAnchorSample], fallbackBaselinePaceSecPerKm: Double) -> Double` (where `TrainingZoneAnchorSample` is a lightweight `Sendable` struct carrying `workingAvgPaceSecPerKm`, `workingAvgHeartRateBPM`, `percentZone4`, `detectedType`, `durationSeconds`, `isPrimer`).
     - Select non-primer working runs (`durationSeconds >= 900`, `workingAvgPaceSecPerKm > 0`) categorized as quality/steady (`Tempo Run`, `Progression Run`, `Fartlek`, `Intervals`, `Steady Effort`, or `percentZone4 >= 0.25`).
     - Compute duration-weighted median/mean pace of those efforts as the threshold-proximate fitness anchor, bounded safely within `[fallbackBaselinePaceSecPerKm * 0.72, fallbackBaselinePaceSecPerKm * 0.98]` so an isolated sprint spike never creates an unsafe target.
     - If no quality/steady samples exist (easy-only runner), resolve conservatively as `fallbackBaselinePaceSecPerKm * 0.90` (10% faster than easy average) instead of feeding easy pace directly into Z4 (`anchor - 10s .. + 5s`).
     - Both `SessionSynthesisEngine` and `SessionHorizonCore` call `resolveFitnessAnchorPace` before calling `TrainingZoneCore.calculateZones(...)`.
  3. **Structured Main Run Steps (`SessionPlanCore+MainRunSteps.swift`)**: Add companion extension `SessionPlanCore.buildMainRunSteps(for mainRun: MainRunPlanInput) -> [PrescribedStep]`.
     - Map `"10K Threshold Surges"` / `"tempo_surges"` (`35 min`): `[Warm-up (240s, easy), 4 x (Threshold Surge 180s @ targetCadenceSPM, Recovery Jog 180s), Cool-down (420s, easy)]` (scaled proportionally for non-35m durations matching `DrillScheduleCore` / `WorkoutsView` phase bar).
     - Map `"5K Rhythm Intervals"` / `"rhythm_intervals"` (`30 min`) and `"Lactate Threshold Tempo Surges"` similarly to `PrescribedStep` sequences; continuous aerobic/recovery runs remain `[]` or single continuous segment steps.
     - Update `SessionPlanCore.buildMainRunSegment(...)` to attach `buildMainRunSteps(for: mainRun)` instead of `steps: []`, and ensure `AdaptivePacingCore+PrescribedSegments.swift` preserves segment-level `targetPaceSecondsPerKm` on work steps while relaxing pace deviance cues during `"Warm-up"` / `"Recovery"` / `"Cool-down"` steps.
- **Rationale**: Aligns the three UX surfaces (Dashboard, Workouts, Watch) around one deterministic source of truth in `RunalystCore`.
- **Alternative Considered**: Passing `zones.zone4Threshold` minus an ad-hoc constant in `SessionSynthesisEngine`. Rejected because `TrainingZoneCore.calculateZones` already defines Z1/Z2/Z3/Z4/Z5 relative to a threshold fitness anchor; fixing the input anchor solves all 5 zones consistently across Today and the 5-day Horizon.

### Decision 4: Real-Timestamp Phase Segmentation, Wrist Smoothing Propagation & Classifier Safety
- **Choice**:
  1. **True-Timestamp Phase Segmentation (`IntervalSegmenterCore.swift` + `HealthKitManager.swift`)**: Add `workoutStartDate: Date? = nil` parameter to `IntervalSegmenterCore.segmentPhases(buckets:cadenceFloor:workoutStartDate:)` (zero `Date()` calls — strictly relative subtraction `b.timestamp.timeIntervalSince(startRef)`). Compute `segStart` and `segEnd` directly from `b.timestamp.timeIntervalSince(startRef)` and `(b.timestamp.timeIntervalSince(startRef) + b.durationSeconds)` instead of `elapsed += b.durationSeconds`. When `HealthKitManager` slices `primer` and `mainRun` buckets and passes `workoutStartDate: workout.startDate`, every `IntervalPhaseSegment` already holds exact workout-relative `startSeconds`/`endSeconds` without artificial `primerStartOffset` / `mainOffset` shifts. Keep a clean fallback when `workoutStartDate == nil` (for unit tests using synthetic zero-offset buckets, defaulting `startRef` to `buckets[0].timestamp`).
  2. **Wrist Smoothing & Overlapping Window Alignment (`TreadmillKinematicsCore.swift` + `HealthKitManager.swift`)**:
     - Inside `TreadmillKinematicsCore.applyWristPaceSmoothing`, when a bucket's `paceSecondsPerKm` is clamped/smoothed and `paceSecondsPerKm > 0`, recalculate `distanceMeters = (durationSeconds * 1000.0) / smoothedPace` so `distanceMeters` and `paceSecondsPerKm` remain mathematically consistent.
     - Additionally in `HealthKitManager.generateOverlappingWindows(from:)`, compute window pace from duration-weighted smoothed `chunk.meanPaceSecPerKm` when chunks carry valid smoothed pace (falling back to `totalDuration / (totalDistance / 1000.0)` if `meanPaceSecPerKm <= 0`).
  3. **Steady Tempo vs Deterministic Intervals Gate (`RunClassifierCore.swift` + `ModelManager.swift`)**:
     - In `RunClassifierCore.classifyRun`, gate `validatedCycles.count >= 3` on `!isUniformSteady || avgCycleContrast >= 45.0` (so uniform steady/tempo runs with `paceCV < 0.10` and minor pace ripples or isolated ease breaks are not forced into `"Intervals"`).
     - In `ModelManager.swift`, do not allow `weightedClass == "Intervals"` to override CoreML with `.deterministic (1.0)` when `isIndoor == true && classCV < 0.11 && avgCycleContrast < 45.0` (letting CoreML `"Tempo Run"` win at its genuine probability unless structured interval cycles are corroborated).
  4. **Running-Speed Cadence Rescue & Watch `.stepCount` (`FramboiseCore.swift` + `RunalystWatch/WorkoutManager.swift`)**:
     - In `WorkoutManager.swift`, add `HKQuantityType(.stepCount)` to `typesToShare` and `typesToRead`.
     - In `FramboiseCore.filterRunningSamples`, preserve buckets with `speedMetersPerSecond >= 2.2` (clear running pace `< 7:35/km`) even if `cadenceSPM` temporarily reads `< 125` (wrist glance / treadmill console check), while still dropping true walking/stationary stops (`speed < 1.8` and `cadence < 125`).
- **Rationale**: Fixing `segmentPhases` with `workoutStartDate` eliminates gap-compression drift permanently across all single and combined sessions while remaining 100% deterministic in `RunalystCore`.

### Decision 5: Primer Metadata, Tier 3 Rep Metrics, Telemetry-Grounded AI Prompts & Compact Tile Copy
- **Choice**:
  1. **Watch Primer Target Metadata (`RunalystWatch/WorkoutManager.swift` + `WorkoutBridge.swift` + `HealthKitManager.swift`)**:
     - Carry `targetCadenceBand: String?` (normalized `"152-158"`) into `CompletedSegmentInfo` / `WorkoutManager.recordCompletedSegment` and write `"RunalystTargetCadence"` into the `.segment` `HKWorkoutEvent` metadata when non-empty.
     - Update `WorkoutBridge.extractPrimerSegmentMetadata` (`WorkoutBridge.swift`) to read `"RunalystTargetCadence"` and use it as `targetCadence` on `ScheduledDrillIntent` when `recentIntents` has no match, ensuring `HealthKitManager` emits `"drillTarget:152-158"` and `DrillIntervalEvaluator` evaluates reps against `152–158 SPM`.
  2. **Tier 3 Waveform Per-Rep Pace & Duration (`DrillEvaluationCore.swift`)**:
     - When `evaluateFromWaveform` matches a work segment (`seg`) and optional recovery segment (`recSeg`), compute `durationSeconds = seg.duration`, `workPaceSecondsPerKm` (duration-weighted pace over `seg` buckets), and `recoveryPaceSecondsPerKm` (over `recSeg` buckets) so `DrillIntervalRepCore` populates `drillRepDetails` completely instead of emitting `:::`.
  3. **Sensor-Grounded GCT & Oscillation Directives (`PhysiologicalDiagnosisCore.swift` + `RunAnalyzerActor.swift`)**:
     - Add `PhysiologicalDiagnosisCore.cadencePromptSummary(workingCadence:baselineCadence:cadenceFloor:isRecoveryRun:hasGroundContactSensor:)` in `RunalystCore`: when `hasGroundContactSensor == false`, prohibit phrases like `"prolonged ground contact"` or `"longer ground contact"` and describe sub-floor or improved turnover strictly in terms of step rate / leg turnover (and when `cadenceDelta > 0`, acknowledge the baseline improvement even if still below floor).
     - In `RunAnalyzerActor.swift`, remove the `?? 9.5` fallback for `currentOsc` / `baseOsc` (only emit `VERTICAL_FORM` when both `run.workingAvgVerticalOscillation ?? run.rawAvgVerticalOscillation` and `baseline?.avgOscillation` are non-nil).
  4. **Compact Primer Tile Formatting (`DrillScheduleCore+Breakdown.swift`)**:
     - Keep `DrillScheduleCore.shortWorkSummary` strictly concise (`"\(iterations)x \(Self.formatWorkRecoveryInterval(Int(workSeconds)))"`, e.g., `"4x 30s"`), leaving the `(+5s ramp)` suffix exclusively on `preciseStructureSummary` and the timeline footer where full horizontal width exists.

## Modularity & Companion Extension Plan

- Keep `SessionPlanCore.swift` (692 LOC) untouched in size by adding **`RunalystCore/Sources/RunalystCore/SessionPlanCore+MainRunSteps.swift`** (~120–160 LOC) for structured Main Run `PrescribedStep` builders.
- `TrainingZoneCore.swift` is currently 179 LOC; adding `TrainingZoneAnchorSample` and `resolveFitnessAnchorPace` keeps it ~260 LOC (well below ~500 LOC).
- Keep all edits in larger files (`AdaptivePacingCore+Presentation.swift`, `WatchCompanionStateCore.swift`, `LiveTrackCore.swift`, `IntervalSegmenterCore.swift`, `HealthKitManager.swift`, `SessionSynthesisEngine.swift`) localized, pure, and without compressing or deleting existing edge-case guards.

## Tier Delegation Split

- **Tier 1 (Staff / Principal Architect)**: Review OpenSpec conformance, final `./assay.sh` & `git diff` audit, and PR gating.
- **Tier 2 (`senior-engineer`, `Model: "pro"`)**: All `RunalystCore` biomechanical/concurrency modules (`TrainingZoneCore`, `SessionSynthesisCore`, `SessionHorizonCore`, `SessionPlanCore+MainRunSteps`, `IntervalSegmenterCore`, `TreadmillKinematicsCore`, `RunClassifierCore`, `FramboiseCore`, `AdaptivePacingCore+Presentation`, `WatchCompanionStateCore`, `LiveTrackCore`, `WatchRunDebriefCore`, `DrillEvaluationCore`, `PhysiologicalDiagnosisCore`), plus `WatchCalibrationBridge` persistence/hydration, `SessionSynthesisEngine`, `HealthKitManager`, and `ModelManager`.
- **Tier 3 (`mid-jnr-engineer`, `Model: "flash"`)**: `DrillScheduleCore+Breakdown` (`shortWorkSummary`), `RunalystWatch/WorkoutManager` (`.stepCount` & `RunalystTargetCadence` metadata), `TelemetryEngine.finalizeTrackSnapshot` wiring, `WorkoutBridge` / `RunAnalyzerActor` / `DrillPrimerCardView` / `WatchLiveCompanionBannerView` bindings, unit tests, and the `2026-11-23 PK=97` golden telemetry regression fixture.
- **Tier 4 (`research`, `Model: "flash_lite"`)**: Verification audits and `swiftlint --strict` / `./assay.sh` confirmation.

## Risks / Trade-offs

- **Risk: Over-permissive speed rescue in `FramboiseCore.filterRunningSamples` retaining actual slow walks** -> **Mitigation**: Restrict cadence-dip rescue strictly to `speedMetersPerSecond >= 2.2` (`<= 7:35/km`) so true walking recoveries (`1.0–1.7 m/s`) and dead stops (`<= 0.5 m/s`) still follow structured-interval vs dead-stop rules.
- **Risk: `TrainingZoneCore.resolveFitnessAnchorPace` producing overly aggressive targets after a single outlier sprint or GPS glitch** -> **Mitigation**: Require `durationSeconds >= 900` (`>= 15 min`), use duration-weighted averaging/median across recent quality runs, and clamp anchor pace within `[fallbackBaseline * 0.72, fallbackBaseline * 0.98]`.
- **Risk: Changing `IntervalSegmenterCore.segmentPhases` timestamp math breaks legacy tests that construct synthetic buckets with identical timestamps** -> **Mitigation**: When all buckets share identical `timestamp` (or `durationSeconds` sum exceeds timestamp span due to synthetic fixtures), detect non-monotonic/constant timestamps and fall back gracefully to cumulative `durationSeconds`.
- **Risk: Watch `isCompleted` freeze hides live post-cooldown metrics** -> **Mitigation**: Preserve `elapsedTimeFormatted`, `filteredPaceFormatted`, `filteredHeartRateFormatted`, and `completedDebrief` on `.completed`; only suppress/normalize live pace-deviation cues (`deviationTitle = ""`) and VoiceOver `"Paused."` prefix.

## Migration Plan

1. Implement all `RunalystCore` changes and new `PK=97` unit/golden tests first; run `swift test` and `./assay.sh`.
2. Wire Foundry (`WatchCalibrationBridge`, `SessionSynthesisEngine`, `HealthKitManager`, `ModelManager`, `WorkoutBridge`, `RunAnalyzerActor`) and Watch (`WorkoutManager`, `TelemetryEngine`) adapters.
3. Verify Hollow Views (`WatchLiveCompanionBannerView`, `DrillPrimerCardView`) contain zero inline math.
4. Run full `./assay.sh`, `swiftlint --strict`, and `xcodebuild test` across iOS + watchOS targets before opening PR.
5. On device after install, user pull-to-refresh on `PK=97` (`RunDetailView`) recalculates phase timestamps, classification, and `drillTarget:` via `refreshWorkoutMetrics()` without touching historical runs via background launch repair loops.

## Open Questions

- None blocking; for `WatchRunDebriefCore`, unifying the primary `averageCadenceFormatted` metric and `formInsightBullet` onto working/running cadence (`153 SPM` for `PK=97`, falling back to session cadence only when `< 30` running samples exist) avoids conflicting bare numbers on the debrief card without adding clutter.
