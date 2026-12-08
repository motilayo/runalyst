# Runalyst/Models

Layer 2A Foundry domain models, SwiftData `@Model` persistence entities, schema migrations, and hollow presentation/schedule adapters for the iOS app. It owns local persistence (`RunRecord`, `CoachingInsight`, `DrillRecommendation`, `TrainingCorrection`), `Sendable` telemetry/profile transfer structs, and `RunalystCore` projection methods—and explicitly does **not** own HealthKit querying, CoreML inference, daily session synthesis orchestration, `FoundationModels` execution, or pure sports-science math (delegated to [Engine](../Engine/README.md) and [RunalystCore](../../RunalystCore/README.md)).

## Architecture & Data Flow

```text
HealthKit / Engine Ingestion
  |
  +--> RunRecordDTO / BucketData / RunSignature
  |
  v
SwiftData Persistence (RunalystSchemaV1 / RunalystMigrationPlan)
  |-- RunRecord (1:1 cascade) --> CoachingInsight (1:N) --> DrillRecommendation
  |-- TrainingCorrection (user classification / effort overrides)
  |
  +--> Projection Adapters (toSynthesisSample, toPartitionedSynthesisSamples,
  |    toVolumeRunSample, toMilestoneRunSample, subRunCalibrationBuckets)
  |
  v
RunalystCore (Layer 1 Pure Math) <--> Hollow Model Adapters
  |  (DrillSchedule, DrillReadout, RunnerProfile, DrillDuration, WorkoutPhase)
  v
Runalyst/Views & Engine (see ../README.md)
```

- Layer 1 Reference Core: [`../../RunalystCore/README.md`](../../RunalystCore/README.md)
- Parent iOS Foundry Layer: [`../README.md`](../README.md)
- Sibling Engine Layer: [`../Engine/README.md`](../Engine/README.md)

## Module / File Map

18 Swift files grouped across 4 subsystems:

### 1. SwiftData Persistence & Schema Migrations

| File | Key Public / Internal Types | Responsibility |
| :--- | :--- | :--- |
| `RunalystMigrationPlan.swift` | `RunalystSchemaV1`, `RunalystMigrationPlan` | Declares SwiftData `VersionedSchema` v1.0.0 (`RunRecord`, `CoachingInsight`, `DrillRecommendation`, `TrainingCorrection`) and `SchemaMigrationPlan`. |
| `RunRecord.swift` | `RunRecord` (`@Model`) | Persists HealthKit workout metrics, Framboise working stats, `primerSegmentEndOffsetSeconds`, provenance, `RunSignature` JSON, and `RunalystCore` sample adapters. |
| `CoachingInsight.swift` | `CoachingInsight` (`@Model`) | Persists AI headline, longitudinal observation, legacy `drillRecommendation`, and `[DrillRecommendation]?` linked 1:1 to `RunRecord`. |
| `DrillRecommendation.swift` | `DrillRecommendation` (`@Model`) | Persists sequential drill prescription fields (`drillPurpose`, `drillWork`, `drillCues`, `drillEffort`, `drillRecovery`), target cadence, and `isCompleted`. |
| `TrainingCorrection.swift` | `TrainingCorrection` (`@Model`) | Persists user classification overrides (`originalLabel`, `correctedLabel`, `featureVector`, `isProcessed`) for CoreML updates and distress checks. |

### 2. Sendable Telemetry & Transfer Types

| File | Key Public / Internal Types | Responsibility |
| :--- | :--- | :--- |
| `BucketData.swift` | `BucketData`, `SurgeRecoveryCycle`, `TopologicalSignature` | Value-type time-slice bucket, work/recovery oscillation pair, and intermittent topology summary (`isIntermittent` when `validCycleCount >= 3`). |
| `RunRecordDTO.swift` | `RunRecordDTO`, `RunBaselineData` | `Sendable` ingestion payload carrying raw/working metrics, provenance, `primerSegmentEndOffsetSeconds`, and baseline window samples. |
| `RunSignature.swift` | `PhaseSegment`, `RunSplit`, `RunSignature` | Codable/Sendable run fingerprint persisted as `Data` on `RunRecord` (phase segments, km splits, `cadenceFloor`, `peakHeartRateBPM`, `compactRAGSummary`). |
| `MacroProfile.swift` | `MacroProfile` | Codable/Sendable ACWR, 7d/28d load, and 30-day baseline snapshot persisted in `UserDefaults.standard` (`"runalyst_persisted_macro_profile"`) with `compactRAGSummary`. |

### 3. Athlete Profile & Drill Specifications

| File | Key Public / Internal Types | Responsibility |
| :--- | :--- | :--- |
| `RunnerProfile.swift` | `RunnerProfile` | Computes 30-day volume, experience tier, height-calibrated cadence/oscillation bounds, and `GoalBenchmark` via `MacroVolumeCore`, `GoalBenchmarkCore`, and `SessionSynthesisCore`. |
| `PreRunDrillId.swift` | `DrillDuration`, `HapticFeedbackMode`, `DrillPrescriptionDTO`, `ScheduledDrillIntent`, `PreRunDrillId` | Defines the 10 drill archetypes, canonical durations (`DrillScheduleCore`), natural-language/title resolution, classification mapping, and icon/color tokens. |
| `DrillSchedule.swift` | `DrillSchedule` | Hollow adapter wrapping `RunalystCore.DrillScheduleCore` for `PreRunDrillId` and `DrillDuration` schedule generation and structural matching. |
| `DrillTemplate.swift` | `DrillTemplate` | Provides baseline-relative target cadence closures (`140–190` SPM clamped), default copy, and instructional cues per `PreRunDrillId`. |
| `WorkoutPhase.swift` | `WorkoutPhase`, `WorkoutPhase.Kind`, `IntervalSpec` | Timeline phase model mapping `DrillPhaseKindCore` to UI `Color` tokens, plus repeating interval geometry (`iterations`, `workSeconds`, `recoverySeconds`). |
| `WorkoutTelemetryModality.swift` | `WorkoutTelemetryModality`, `WorkoutTelemetryModalityResolver` | Deterministically selects `.heartRate` vs `.cadence` hero chart from HR sensor confidence, `prescribedDrillName`, and workout type. |

### 4. Hollow Display Modals & Readouts

| File | Key Public / Internal Types | Responsibility |
| :--- | :--- | :--- |
| `DrillReadout.swift` | `DrillReadout`, `ActiveDrillReadoutItem` | Structured pre-run presentation readout (Overview, `DrillScheduleCore` Breakdown, Coaching Tip, `[WorkoutPhase]` timeline). |
| `DrillReadout+Adaptive.swift` | `ActiveDrillReadoutItem` ext, `DrillReadout` ext | Applies `ReadinessModifier` adaptations, preserves `SessionSynthesisEngine` prescriptions (`fromPrescription`), and recomputes indoor/outdoor timelines (`updatingLocation`). |
| `MetricDetailExplainer.swift` | `MetricDetailExplainer`, `MetricExplainerInfo` | Bottom-sheet explainer presentation models delegating content lookup to `CoachingAssetLibrary.explainer(for:isWorkoutStats:)`. |

## Key Invariants & Contracts

- **SwiftData Schema Evolution & User Action State Preservation**: `RunalystSchemaV1` (`Schema.Version(1, 0, 0)`) and `RunalystMigrationPlan` govern persistence across `RunRecord`, `CoachingInsight`, `DrillRecommendation`, and `TrainingCorrection`. Additive fields stay Optional (`?`) or add a new `VersionedSchema` + `MigrationStage`; user state (`DrillRecommendation.isCompleted`, `TrainingCorrection`, `primerSegmentEndOffsetSeconds`, and `"userLinkedDrill"` / `"userUnlinkedDrill"` / `"userSetIndoor"` / `"userSetOutdoor"` / `"drillTarget:..."` tags) must never be dropped during migrations or HealthKit refreshes.
- **Hollow Display Modal & Reverse Air-Gap Doctrine**: Enforced by `./assay.sh` Gate 1c (`Runalyst/Models` must contain zero leaked physiological thresholds or duration-template branching). `DrillSchedule`, `DrillDuration`, `DrillReadout`, `RunnerProfile`, and `WorkoutPhase` delegate calculations and phase prose to `RunalystCore`.
- **Primer-Segment Scoping & Unlinked Long-Run Guard**: `RunRecord.primerSegmentEndOffsetSeconds` marks the boundary (`[0, offset]`) of an embedded Pre-Run Primer inside a unified Watch workout. `RunRecord.prescribedDrillName` slices `buckets` and `phaseSegments` via `TelemetrySliceCore`, suppresses continuous aerobic drills (`isAerobicContinuous`), respects `"userUnlinkedDrill"`, and prevents unlinked runs (`> 1500s` and `> 4000m`, except `<= 2400s` Tempo Surges) from being mislabeled as drills. `toPartitionedSynthesisSamples()` emits separate primer and main `SynthesisRunSample` records when `primerSegmentEndOffsetSeconds > 0`.
- **Walk-Recovery Working Metric Guard**: When `hasPrescribedWalkRecoveryDrill` is true and `workingDistanceMeters < totalDistanceMeters * 0.85` (or `workingDurationSeconds < duration * 0.85`), `RunRecord.effectiveWorkingDistanceMeters`, `effectiveWorkingDurationSeconds`, and `effectiveWorkingAvgPace` fall back to total workout metrics so walk recoveries do not distort volume or pace.
- **Classification Provenance Automata**: `RunRecord.needsClassificationReview` treats `.userConfirmed` and `.deterministic` as absorbing states (`false`), `.needsReview` as `true`, and `.inferred` as needing review only for `"Mixed Effort (Review)"` or confidence `< RunClassifierCore.confidenceReviewThreshold`.
- **Sendable Actor Boundary**: `@Model` classes (`RunRecord`, `CoachingInsight`, `DrillRecommendation`, `TrainingCorrection`) are non-`Sendable`; cross-actor pipelines project into `RunRecordDTO`, `BucketData`, `RunSignature`, `RunnerProfile`, or `RunalystCore` sample structs.

## Verification & Gotchas

Run the Reverse Air-Gap and Core checks from the repo root:

```bash
./assay.sh
```

Run the iOS unit test suite (including `RunalystTests/Models/`):

```bash
xcodebuild \
  -project Runalyst.xcodeproj \
  -scheme Runalyst \
  -destination "platform=iOS Simulator,name=iPhone 16 Pro" \
  CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO \
  test
```

Gotchas:
- **`@MainActor` isolation on `RunRecord.effectivePrescribedTargetCadence`**: Marked `@MainActor` because it queries `WorkoutBridge.recentIntents()` and `modelContext` (`ReadinessEvaluator.assess`) — do not call from background actors.
- **Zero-argument `computeHistoricalBaselineCadence()`**: Queries `self.modelContext` using `Calendar.current`; when prior runs are already fetched, prefer `computeHistoricalBaselineCadence(in: priorRuns)` to avoid redundant SQLite fetches.
- **UI framework import scope**: `WorkoutPhase.swift` and `PreRunDrillId.swift` import `SwiftUI` solely for `Color` tokens; keep all math in `RunalystCore`.
- **Legacy `CoachingInsight.drillRecommendation`**: Retained on `CoachingInsight` for schema compatibility alongside `drillRecommendations: [DrillRecommendation]?`; `WorkoutBridge.linkDrill` / `unlinkDrill` still updates both if present.
