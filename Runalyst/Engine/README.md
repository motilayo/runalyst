# Runalyst/Engine

Layer 2A Foundry orchestration and adapter engines bridging SwiftData models, HealthKit workouts/activities/events, CoreML classification, and Apple Watch `SessionPlan` publishing with Layer 1 `RunalystCore` math. It owns `FramboiseEngine`, `ModelManager`, `ReadinessModifier`, `SessionSynthesisEngine`, `DailyTrainingStateStore`, `WorkoutSnapshotEngine`, `TrainingCalendar`, `WorkoutBridge`, and drill recognition/evaluation—and explicitly does **not** own SwiftUI view rendering, `FoundationModels` LLM session execution (`../CoachingEngine/`), or pure sports-science equations ([RunalystCore](../../RunalystCore/README.md)).

## Architecture & Data Flow

```text
HealthKit (HKWorkout / Buckets / Activities / Events)
  |
  +--> FramboiseEngine (actor) ---------> RunalystCore (FramboiseCore, TreadmillKinematicsCore,
  |                                                     IntervalSegmenterCore, RunClassifierCore)
  +--> ModelManager (actor) ------------> CoreML RunalystClassifier + Topological Guardrails
  +--> DrillPatternRecognizer /         > RunalystCore (DrillPatternCore, DrillEvaluationCore,
       DrillIntervalEvaluator                           TelemetrySliceCore)
  |
  v
SwiftData RunRecord / CoachingInsight / TrainingCorrection
  |
  +--> RunAnalyzerActor (@ModelActor, ../CoachingEngine/RunAnalyzerActor.swift)
  |      reads weighted baselines via SessionSynthesisEngine -> writes Insight -> invalidates Store
  |
  +--> DailyTrainingStateStore (@MainActor) -> SessionSynthesisEngine -> RunalystCore
  |      (caches DailyTrainingState; writes AppGroup shortcut; publishes Watch SessionPlan)
  |
  +--> WorkoutSnapshotEngine (@MainActor) ---> TemporalSnapshotCore -> TemporalSnapshotReport
  +--> TrainingCalendar ---------------------> SessionSynthesisEngine.plannedSession -> [ScheduleDay]
```

- Layer 1 Reference Core: [`../../RunalystCore/README.md`](../../RunalystCore/README.md)
- Parent iOS Foundry Layer: [`../README.md`](../README.md)
- Sibling Models Layer: [`../Models/README.md`](../Models/README.md)

## Module / File Map

12 Swift files grouped across 3 subsystems:

### 1. Daily Synthesis, Caching & Temporal Snapshots

| File | Key Public / Internal Types | Responsibility |
| :--- | :--- | :--- |
| `SessionSynthesisEngine.swift` | `SessionSynthesisEngine`, `DailyTrainingState`, `PrescribedDailySession`, `RunRecordSnapshot`, `MicrocycleDay`, `PlannedSession` | `@MainActor` daily/tomorrow state machine, microcycle horizon adapter, `WatchReadinessHint` & `SessionPlan` builder, and `RunalystCore` synthesis bridge. |
| `DailyTrainingStateStore.swift` | `DailyTrainingStateStore`, `CachedPrescribedShortcut` | `@MainActor` singleton caching `DailyTrainingState` across views and persisting Spotlight/AppIntent shortcuts to `UserDefaults.standard` and `RunalystAppGroup`. |
| `WorkoutSnapshotEngine.swift` | `WorkoutSnapshotEngine` | `@MainActor` singleton bridging active `[RunRecord]` to `TemporalSnapshotCore.evaluateSnapshot` with Monday-first calendar and 35-run fingerprinting. |
| `TrainingCalendar.swift` | `TrainingCalendar`, `ScheduleEvaluationContext` | Sunday-to-Saturday Gregorian date/formatter utilities (`en_US_POSIX`) and `evaluateSchedule(from:to:context:)` producing `[ScheduleDay]` for LLM tools. |

### 2. Telemetry Analysis, CoreML Classification & Readiness

| File | Key Public / Internal Types | Responsibility |
| :--- | :--- | :--- |
| `FramboiseEngine.swift` | `FramboiseEngine` (`actor`) + bridging extensions | Stateless hollow adapter mapping `BucketData`, `PhaseSegment`, `SurgeRecoveryCycle`, and `RunSplit` to/from `RunalystCore` (`FramboiseCore`, `IntervalSegmenterCore`, `RunClassifierCore`, `TreadmillKinematicsCore`). |
| `ModelManager.swift` | `ModelManager` (`actor`), `ClassificationProvenance`, `ClassificationResult` | Runs CoreML `RunalystClassifier`, normalizes 150-tree votes, applies indoor Bayesian conditioning and `FramboiseEngine` structural subsumption, and flags indoor incline review. |
| `ReadinessModifier.swift` | `ReadinessState`, `ReadinessTrigger`, `ReadinessRunSnapshot`, `ReadinessAssessment`, `ReadinessEvaluator`, `AdaptiveDrillTarget`, `ReadinessModifier`, `FramboiseReadinessTag` | Evaluates 7d/28d ACWR (`BanisterReadinessCore`), bounded 48h split drift (`SessionHorizonCore`), consecutive hard days, deloads, cadence target relaxation, and streak/volume summaries. |

### 3. Drills, Interval Evaluation & Intent Bridging

| File | Key Public / Internal Types | Responsibility |
| :--- | :--- | :--- |
| `PreRunDrill.swift` | `PreRunDrill` | Instantiates a drill with `normalizeCadenceTargetString`, clamped `effectiveTargetCadence` (`140–185` SPM), and phase/interval adapters over `DrillScheduleCore`. |
| `PreRunDrill+Formatting.swift` | `PreRunDrill` ext | Resolves SF Symbols/colors and formats work, recovery, effort, and summary strings from `DrillScheduleCore`. |
| `DrillPatternRecognizer.swift` | `DrillPatternMatch`, `DrillPatternRecognizer` | Bridges `BucketData`, `HKWorkoutActivity`, and `HKWorkoutEvent` segments to `DrillPatternCore`, and extracts HealthKit HR zone thresholds. |
| `DrillIntervalEvaluator.swift` | `DrillIntervalRep`, `DrillIntervalSummary`, `DrillIntervalEvaluator` | 4-tier rep evaluator (`HKWorkoutActivity` -> `HKWorkoutEvent` -> `DrillEvaluationCore.evaluateFromWaveform` -> `DrillScheduleCore`) with `TelemetrySliceCore` primer slicing. |
| `WorkoutBridge.swift` | `WorkoutBridge` | Persists 30-day `ScheduledDrillIntent`s (`"recentDrillIntents"`), excludes third-party/Fitness+ sessions, extracts `RunalystSegmentRole` primer/main segments, matches drills, and handles `@MainActor` `linkDrill`/`unlinkDrill`. |

## Key Invariants & Contracts

- **Concurrency & `@ModelActor` Thread Safety (`RunAnalyzerActor` Bridge)**:
  - SwiftData `@Model` instances and `ModelContext` are not `Sendable`. Background ingestion and AI coaching run inside `@ModelActor actor RunAnalyzerActor` (`../CoachingEngine/RunAnalyzerActor.swift`), which fetches time-locked 30-day prior runs in its own `ModelContext`, calls `SessionSynthesisEngine.computeWeightedBaselineStats(from:priorTo:)` and `RunnerProfile.compute(from:now:)`, awaits `CoachingEngine`, persists `CoachingInsight`, and calls `await MainActor.run { DailyTrainingStateStore.shared.invalidate() }`.
  - `DailyTrainingStateStore`, `WorkoutSnapshotEngine`, `WorkoutBridge`, and `SessionSynthesisEngine`'s `RunRecord`-accepting methods are `@MainActor`-isolated. `FramboiseEngine` and `ModelManager` are Swift `actor`s operating exclusively on `Sendable` value types.
- **`DailyTrainingStateStore` Caching & `computeFingerprint` Contract**:
  - `CacheKey` keys on: `dayStart` (`Calendar.current.startOfDay(for: now)`), `runsFingerprint`, `activeGoal`, `experienceLevel`, `useMetric`, `userHeightCm`, `targetRaceDateTimestamp`, `targetFinishTimeSeconds`, `targetDaysPerWeek`, `preferredLongRunWeekday`, and `subjectiveDistress`.
  - `computeFingerprint(runs:)` filters `!$0.isDeleted`, returns `"empty"` if none, and hashes `active.count`, `first.id.uuidString` (in the returned string), and for every active run with `r.date >= thirtyDaysAgo`: `id`, `date.timeIntervalSince1970`, `Int(duration)`, `isIndoor ?? false`, `detectedTypeRaw`, `classificationProvenanceRaw ?? ""`, `prescribedDrillName ?? ""`, `primerSegmentEndOffsetSeconds ?? -1`, and `framboiseTags.joined(separator: ",")`.
  - `forceWatchPublish: true` bypasses the cache hit check and forces `WatchCalibrationBridge.shared.publishContext(...)`.
- **`WorkoutSnapshotEngine` Caching & Fingerprinting**:
  - `CacheKey` tracks `(dayStart, runsFingerprint, firstWeekday)` using `defaultCalendar` (`firstWeekday = 2` Monday start, `en_US_POSIX`, `America/New_York`).
  - `computeFingerprint(runs:)` hashes `active.count`, `first.id`, and the first 35 active runs' `id`, `date`, `totalDistanceMeters`, `duration`, `workingAvgCadence`, `isIndoor`, and `detectedTypeRaw` (expects newest-first ordering).
- **`SessionSynthesisEngine` Bridging & Multi-Session Daily State**:
  - Projects `RunRecord` -> `SynthesisRunSample` (`toSynthesisSample()` / `toPartitionedSynthesisSamples()` / `mapToSynthesisSamples()`, which weights `work`-phase pace from `RunSignature.phaseSegments` after `primerSegmentEndOffsetSeconds`), `AthleteSynthesisContext`, and `TrainingZoneAnchorSample`, delegating math to `SessionSynthesisCore`, `SessionHorizonCore`, `TrainingZoneCore`, `AthleteCalibrationCore`, and `SessionPlanCore`.
  - Keeps `DailyTrainingState` in `.preRun` with `completedPrimerRun` attached when only a short primer or incomplete volume is logged (`SessionSynthesisCore.isWorkoutDayComplete`), transitioning to `.completedToday` with `allCompletedRunsToday` once satisfied.
- **`FramboiseEngine` Hollow Adapter & Raw Metric Preservation**:
  - Stateless `actor` delegating all filtering, regression slopes, CVs, splits, and classification to `RunalystCore`; when `trimmed.count == originalBucketCount`, `FramboiseCore.calculateWorkingAverages` bypasses bucket summation and preserves authentic HealthKit duration/distance/pace.
- **Deterministic Readiness & Classification Guardrails**:
  - `ReadinessEvaluator.assess` enforces strict priority `acuteFatigue > deload > productive`, isolating `.cardiacDrift` within 48h as advisory on `.productive` without promoting isolated drift to `.acuteFatigue`.
  - `ModelManager` clamps indoor impossible classes (`"Urban Traffic"`, `"Hill Repeats"`), overrides CoreML when `FramboiseEngine` topological grammar proves continuous vs intermittent structure, and flags `needsInclineReview` only when `isIndoor && !isGymKit && hrCV > 0.075 && cv < 0.045 && (cadenceSlope < -0.005 || cadenceDelta < -2.0)`.

## Verification & Gotchas

Run the Reference Core Assay and strict lint checks:

```bash
./assay.sh
```

Run the Engine iOS unit/integration tests (`RunalystTests/Engine/`):

```bash
xcodebuild \
  -project Runalyst.xcodeproj \
  -scheme Runalyst \
  -destination "platform=iOS Simulator,name=iPhone 16 Pro" \
  CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO \
  test
```

Gotchas:
- **`DailyTrainingStateStore` cache-key omission (`isIndoorPreferred`)**: `isIndoorPreferred` is passed into `SessionSynthesisEngine.evaluateDailyState(...)` and Watch publishing, **but is NOT included in `DailyTrainingStateStore.CacheKey`**. Callers toggling indoor preference must pass `forceWatchPublish: true` or call `DailyTrainingStateStore.shared.invalidate()` (or `SessionSynthesisEngine.republishTodaySessionPlan(...)`).
- **`DailyTrainingStateStore.computeFingerprint` date boundary**: `thirtyDaysAgo` inside `computeFingerprint(runs:)` uses wall-clock `Date()` rather than `resolveState`'s `now` argument, and does not hash `totalDistanceMeters` or `workingAvgPace` directly; call `invalidate()` after in-place distance calibration (`refreshWorkoutMetrics`) or tag mutations.
- **Calendar week-start divergence**: `TrainingCalendar` forces Sunday-first weeks (`firstWeekday = 1`) for AI schedule tools, while `WorkoutSnapshotEngine.defaultCalendar` uses Monday-first weeks (`firstWeekday = 2`, `America/New_York`) for temporal volume snapshots.
- **CoreML vote normalization**: `RunalystClassifier` (150-tree RandomForest) emits vote sums (~150.0) in `classProbability`; `ModelManager` normalizes by `totalVotes` whenever `totalVotes > 1.01`.
- **Primer `RunalystSegmentRole` metadata collision**: `WorkoutBridge.extractAllStrings` explicitly skips the `"RunalystSegmentRole"` key so `"primer"` does not falsely match `"Form Primer"`.
