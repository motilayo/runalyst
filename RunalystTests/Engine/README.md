# RunalystTests/Engine

`RunalystTests/Engine/` owns `XCTest` integration, differential-fuzzing, and adapter verification across Runalyst's Layer 2A/2B Foundry engines (`FramboiseEngine`, `ModelManager`, `ReadinessEvaluator`, `SessionSynthesisEngine`, `DailyTrainingStateStore`, `WorkoutSnapshotEngine`, `TrainingCalendar`, `WorkoutBridge`, `DrillIntervalEvaluator`, `LiveCoachEngine`, and `Runalyst/CoachingEngine/`). It explicitly does **not** own pure `RunalystCore` unit tests ([`../../RunalystCore/Tests/RunalystCoreTests/README.md`](../../RunalystCore/Tests/RunalystCoreTests/README.md)) or HealthKit/WatchConnectivity transport mocks ([`../Managers/README.md`](../Managers/README.md)).

## Architecture & Data Flow

```text
Golden & Adversarial Fixtures (4 Helper Files)
  - GoldenTelemetryFixtures / WorkoutTelemetryFixture (BucketData streams)
  - GoldenTemporalFixtures (America/New_York Monday-first timeline)
  - TelemetryNoiseInjector (64-bit LCG seed=42 jitter & chaos)
        |
        +---> Foundry Telemetry & Classification (FramboiseEngine, ModelManager,
        |       ContinuousMillAssayTests <-> RunalystCore parity)
        +---> Drills & Modality (WorkoutBridge, DrillIntervalEvaluator,
        |       DrillExecutionScorecard, LiveCoachEngine)
        +---> Synthesis, Calendar & Snapshots (SessionSynthesisEngine,
        |       ReadinessEvaluator, TrainingCalendar, WorkoutSnapshotEngine)
        +---> AI Context & Orthogonal Chat Tools (CoachingEngine, RunAnalyzerActor,
                WorkoutAnalysisContext, CoachingAssetLibrary, AnalystChatTools)
        v
XCTest Suite (20 XCTestCase classes / 282 test methods)
```

- Parent test suite overview: [`../README.md`](../README.md)
- Foundry targets under test: [`../../Runalyst/Engine/README.md`](../../Runalyst/Engine/README.md), [`../../Runalyst/CoachingEngine/README.md`](../../Runalyst/CoachingEngine/README.md), [`../../Runalyst/LiveCoach/README.md`](../../Runalyst/LiveCoach/README.md), [`../../Runalyst/Models/README.md`](../../Runalyst/Models/README.md), [`../../Runalyst/Views/README.md`](../../Runalyst/Views/README.md)
- App Foundry overview: [`../../Runalyst/README.md`](../../Runalyst/README.md)
- Layer 1 Core Crucible tests: [`../../RunalystCore/Tests/RunalystCoreTests/README.md`](../../RunalystCore/Tests/RunalystCoreTests/README.md)

## Module / File Map

24 `.swift` files grouped across 5 subsystems (4 fixture/noise helpers + 20 `XCTestCase` files totaling 282 tests):

### 1. Golden Fixtures & Deterministic Noise Injection (4 files)

| File | Role / Tested Modules | Framework | Key Fixtures & Capabilities |
| :--- | :--- | :--- | :--- |
| [`WorkoutTelemetryFixture.swift`](WorkoutTelemetryFixture.swift) | Fixture -> `BucketData` | Helper (`Codable`, `Sendable`) | `WorkoutTelemetryFixture` & `BucketTelemetrySample` JSON-serializable 15s/30s bucket builders (`toBucketData`, `make(...)`). |
| [`GoldenTelemetryFixtures.swift`](GoldenTelemetryFixtures.swift) | Fixture -> `FramboiseEngine`, `ContinuousMillAssayTests`, `WorkoutTelemetryVeracityTests` | Helper | Authentic telemetry recordings (`authenticIntervals31Min`, `hillySteadyAerobicRun`, `monotonicProgressionRun`, etc.) matching ADR-0006/07. |
| [`GoldenTemporalFixtures.swift`](GoldenTemporalFixtures.swift) | Fixture -> `WorkoutSnapshotEngineTests`, `GoldenTemporalHarnessIntegrationTests` | Helper (`@testable import RunalystCore`) | Fixed `America/New_York` Monday-start `makeReferenceTimeline()` proving `9.46 km` this-week vs `19.5 km` last-week/trailing-7d separation plus `makeFast5kRaceSample`. |
| [`TelemetryNoiseInjector.swift`](TelemetryNoiseInjector.swift) | Helper -> `ContinuousMillAssayTests`, `WorkoutTelemetryVeracityTests` | Helper (`Sendable`) | 64-bit LCG `DeterministicRNG` adding repeatable sensor jitter (`+/- 1.5 SPM`, `+/- 1.5 BPM`, `+/- 3.0 s/km`) and chaos (`+/- 2.0 BPM`, `+/- 4.0 s/km`). |

### 2. Telemetry Processing, CoreML Classification & Assay Parity (5 files)

| File | Tested Foundry Module(s) | Framework | Key Test Scenarios |
| :--- | :--- | :--- | :--- |
| [`FramboiseEngineTests.swift`](FramboiseEngineTests.swift) | `Runalyst/Engine/FramboiseEngine.swift`, `ModelManager.swift`, `Runalyst/Models/RunRecord.swift` | `XCTest` (`FramboiseEngineTests`, 33 tests) | Dead-stop trimming, working averages & pure aggregate ratio pace, CV/slope math, quintile progression, hilly steady & traffic-stop guards, CoreML interval override, km splits, and Scott/Sherica treadmill consolidation. |
| [`CardiacGuardrailTests.swift`](CardiacGuardrailTests.swift) | `Runalyst/Engine/FramboiseEngine.swift` | `XCTest` (`CardiacGuardrailTests`, 1 test) | Verifies high-HR runs (`175 BPM`, `zone4 = 0.5`) are never classified as `"Easy Run"` or `"Recovery Run"`, while low-HR runs (`125 BPM`) classify as `"Easy Run"`. |
| [`WorkoutTelemetryVeracityTests.swift`](WorkoutTelemetryVeracityTests.swift) | `Runalyst/Engine/FramboiseEngine.swift` | `XCTest` (`WorkoutTelemetryVeracityTests`, 15 tests) | Validates classification & cycle detection across 8 golden fixtures, walking vs jogging recovery, jitter resilience, adversarial flattened/high-variance mutations, fatigue decay, and fixture JSON round-trips. |
| [`ContinuousMillAssayTests.swift`](ContinuousMillAssayTests.swift) | `FramboiseEngine` & SwiftData `RunRecord` vs `RunalystCore` (`FramboiseCore`, `IntervalSegmenterCore`, `RunClassifierCore`, `BanisterReadinessCore`, `TreadmillKinematicsCore`) | `XCTest` (`ContinuousMillAssayTests`, 5 tests) | Differential fuzzing proving bit-for-bit parity between in-memory `RunalystCore` and SwiftData-backed Foundry adapters under chaotic jitter, single-bucket/dead-stop edge cases, decoupling safety overrides, and treadmill outlier clamping. |
| [`IndoorIntelligenceTests.swift`](IndoorIntelligenceTests.swift) | `ModelManager`, `FramboiseEngine`, `PhysiologicalDiagnosisEngine`, `WeatherProxyEngine`, `TrainingZoneEngine`, `WorkoutAnalysisContext`, `HistoricalRunMatcher`, `WorkoutMathCalculator`, `TelemetryHighlighter`, `AnalystChatTools`, `RunDetailView`, `RunnerProfile`, `RunSignature`, `MacroProfile` | `XCTest` (`IndoorIntelligenceTests`, 37 tests) | Mixed-effort gate (<75%), indoor Bayesian conditioning, incline inference flagging, wrist pace clamping, HR CV & cadence slope, `TelemetryHighlighter` Markdown/LaTeX sanitization, thermal/elevation modifiers, orthogonal tool payloads, and Oct 20 treadmill regression. |

### 3. Drills, Scoring, Modality & Live Metronome (5 files)

| File | Tested Foundry Module(s) | Framework | Key Test Scenarios |
| :--- | :--- | :--- | :--- |
| [`DrillPatternRecognitionTests.swift`](DrillPatternRecognitionTests.swift) | `Runalyst/Engine/WorkoutBridge.swift` (`WorkoutBridge`) | `XCTest` (`DrillPatternRecognitionTests`, 16 tests) | Autonomous detection of `Rhythm Intervals`, `Cadence Pyramids`, `Strides`, and `Tempo Surges`; rejects steady/Zone 2/recovery/traffic runs and exempts Apple Fitness+ & third-party sessions. |
| [`PrescribedDrillRecognitionTests.swift`](PrescribedDrillRecognitionTests.swift) | `WorkoutBridge`, `DrillIntervalEvaluator`, `FramboiseEngine`, `ModelManager`, `HealthKitManager`, `DrillExecutionScorecard`, `RunRecord` | `XCTest` (`PrescribedDrillRecognitionTests`, 33 tests) | Tests metadata/window matching, non-collision of distinct drill titles, per-rep scoring (`HKWorkoutActivity` & `HKWorkoutEvent`), asymmetric tolerances, `userLinkedDrill` priority, 9-rep preservation, indoor strides 12s ramp lead-in skip, and combined-workout primer slicing. |
| [`Zone2AdherenceScorecardTests.swift`](Zone2AdherenceScorecardTests.swift) | `Runalyst/Views/DrillExecutionScorecard.swift` (`DrillExecutionScorecard`), `RunRecord` | `XCTest` (`Zone2AdherenceScorecardTests`, 5 tests) | Verifies `.exceeded` (`Optimal`), `.met` (`Target Met`), `.partiallyMet`, and `.notMet` adherence tiers for Zone 2 (`zone2Run`) and Zone 1 (`aerobicFlush`) workouts. |
| [`WorkoutTelemetryModalityTests.swift`](WorkoutTelemetryModalityTests.swift) | `Runalyst/Models/WorkoutTelemetryModality.swift` (`WorkoutTelemetryModalityResolver`), `Runalyst/Views/HeartRateTrajectoryMapView.swift` | `XCTest` (`WorkoutTelemetryModalityTests`, 8 tests) | Routes aerobic runs & continuous drills to `.heartRate`, technique/interval runs or missing/low-confidence HR sensors to `.cadence`, and checks `HeartRateTrajectoryMapView` badges & splits. |
| [`LiveCoachEngineTests.swift`](LiveCoachEngineTests.swift) | `Runalyst/LiveCoach/LiveCoachEngine.swift` (`LiveCoachEngine`) | `XCTest` (`LiveCoachEngineTests`, 3 tests) | Tests `WorkoutKit` interval prescription translation (`4x400m intervals`), non-interval nil return, and `silentModeEnabled` metronome state transitions. |

### 4. Readiness, Session Synthesis, Calendar & Temporal Snapshots (6 files)

| File | Tested Foundry Module(s) | Framework | Key Test Scenarios |
| :--- | :--- | :--- | :--- |
| [`ReadinessModifierTests.swift`](ReadinessModifierTests.swift) | `Runalyst/Engine/ReadinessModifier.swift` (`ReadinessEvaluator`), `FramboiseEngine`, `RunRecord` | `XCTest` (`ReadinessModifierTests`, 15 tests) | Evaluates productive vs acute fatigue (ACWR spike, consecutive hard days, cadence fade, cardiac drift), deload vs rest-gap suppression, continuous-drill exemptions, adaptive drill readouts, and primer exclusion from rest-day streaks. |
| [`SessionSynthesisEngineTests.swift`](SessionSynthesisEngineTests.swift) | `SessionSynthesisEngine`, `DailyTrainingStateStore`, `TrainingZoneEngine`, `WatchCalibrationBridge`, `RunnerProfile`, `RunVarianceMapView` + `RunalystCore` (`SessionPlanCore`, `SessionHorizonCore`, `AthleteCalibrationCore`) | `XCTest` (`SessionSynthesisEngineTests`, 54 tests) | Tests `.preRun` / `.completedToday` transitions, primer-only completion keeping main run available, combined-workout offset slicing, 3-day horizon & polarized 80/20 shifts, height-calibrated cadence floor, Watch `SessionPlan` & `WatchReadinessHint` bridging, and store invalidation. |
| [`CrossSurfaceIdempotencyTests.swift`](CrossSurfaceIdempotencyTests.swift) | `SessionSynthesisEngine`, `DailyTrainingStateStore`, `TrainingCalendar`, `TrainingZoneEngine`, `WorkoutSnapshotEngine` + `RunalystCore` (`MacroVolumeCore`) | `XCTest` (`CrossSurfaceIdempotencyTests`, 7 tests) | Guarantees Dashboard, Workouts, and Analyst Chat surfaces produce identical pace bands, durations, rest days, microcycle schedules, weighted baselines, and volume-status labels under fatigue and streak compression. |
| [`TrainingCalendarTests.swift`](TrainingCalendarTests.swift) | `Runalyst/Engine/TrainingCalendar.swift`, `SessionSynthesisEngine` | `XCTest` (`TrainingCalendarTests`, 8 tests) | Verifies Sunday-to-Saturday Gregorian week anchoring across US/GB/CA locales, `en_US_POSIX` anchor formatting, week-boundary remaining days, pending vs completed today states, and `ExecuteCoachAction` goal updates. |
| [`WorkoutSnapshotEngineTests.swift`](WorkoutSnapshotEngineTests.swift) | `Runalyst/Engine/WorkoutSnapshotEngine.swift` + `RunalystCore` (`TemporalSnapshotCore`) | `XCTest` (`WorkoutSnapshotEngineTests`, 2 tests) | Proves `9.46 km` / `19.5 km` / `18.2 km` golden timeline parity and immediate snapshot update (`9.46 -> 9.80 km`) after simulated treadmill distance calibration. |
| [`GoldenTemporalHarnessIntegrationTests.swift`](GoldenTemporalHarnessIntegrationTests.swift) | `Runalyst/Models/RunRecord.swift` + `GoldenTemporalFixtures` | `XCTest` (`GoldenTemporalHarnessIntegrationTests`, 2 tests) | End-to-end SwiftData `RunRecord` verification of calendar-week distance conservation (`9.46 km` != `19.5 km`) and dimensional (`467.86 s/km`) vs unweighted (`447.25 s/km`) pace math. |

### 5. AI Context, Asset Grounding, Chat Tools & Progression (4 files)

| File | Tested Foundry Module(s) | Framework | Key Test Scenarios |
| :--- | :--- | :--- | :--- |
| [`CoachingEngineDataTests.swift`](CoachingEngineDataTests.swift) | `Runalyst/CoachingEngine/CoachingEngine.swift` (`RunDataForAI`, `AggregateRunDataForAI`, `BaselineStats`), `WorkoutAnalysisContext`, `HistoricalRunMatcher`, `RunAnalyzerActor` | `XCTest` (`CoachingEngineDataTests`, 9 tests) | Tests AI payload structs, sparse-HR biometric guardrails, modality mapping, interval rep & recovery HR-drop grading, aerobic split rubrics, unprescribed 10-set no-truncation grading, and `HistoricalRunMatcher` comparisons. |
| [`DynamicAssetGroundingTests.swift`](DynamicAssetGroundingTests.swift) | `Runalyst/CoachingEngine/CoachingAssetLibrary.swift`, `AnalystChatTools.swift`, `Runalyst/Models/MetricDetailExplainer.swift` | `XCTest` (`DynamicAssetGroundingTests`, 9 tests) | Tests canonical key & alias resolution, `<= 250`-char `compactSummary` token budgets (TN3193), `MetricDetailExplainer` delegation, dynamic workout/primer explainer selection, and `UnifiedWorkoutToolResponse` / `ReadinessFacts` JSON round-trips. |
| [`ToolPayloadSchemaTests.swift`](ToolPayloadSchemaTests.swift) | `Runalyst/CoachingEngine/AnalystChatTools.swift` (`GetTrainingScheduleTool`, `GetReadinessAndWorkloadTool`, `QueryWorkoutHistoryTool`, `InspectWorkoutTool`, `ExecuteCoachActionTool`), `TrainingCalendar`, `HistoricalRunMatcher` | `XCTest` (`ToolPayloadSchemaTests`, 6 tests) | Verifies JSON schema contracts, comparison deltas, `UnifiedWorkoutToolResponse` fields, coach action JSON contracts, and calendar anchor formatting across the 5 orthogonal chat tools. |
| [`ProgressionAndTemporalScopingTests.swift`](ProgressionAndTemporalScopingTests.swift) | `RunRecord`, `CoachingEngine`, `Runalyst/Views/Components/RunListRowView.swift`, progression/milestone/chart helpers | `XCTest` (`ProgressionAndTemporalScopingTests`, 14 tests) | Tests `efficiencyFactor` math & nil guards, all-time coaching bypasses, chart horizons & gap splitting, lifetime milestones, tactical fatigue tiers, distance filter formatting, trend colors, and `RunListRowView` labels. |

## Key Invariants & Contracts

- **Differential Fuzzing & Bit-Parity (`ContinuousMillAssayTests`)**: Proves SwiftData `RunRecord` + `FramboiseEngine` outputs match pure `RunalystCore` (`FramboiseCore`, `IntervalSegmenterCore`, `RunClassifierCore`, `BanisterReadinessCore`, `TreadmillKinematicsCore`) bit-for-bit across golden fixtures, noisy chaos streams, and single-bucket/dead-stop boundary mutations.
- **Cross-Surface Idempotency (`CrossSurfaceIdempotencyTests`)**: Dashboard cards, `WorkoutsView` prescriptions, `WatchCalibrationBridge` `SessionPlan`s, and `AnalystChatTools` must consume the same `SessionSynthesisEngine` / `TrainingCalendar` / `WorkoutSnapshotEngine` outputs so numbers and rest-day calls never disagree across tabs.
- **Singleton & UserDefaults Hygiene**: Tests exercising `DailyTrainingStateStore.shared`, `WorkoutSnapshotEngine.shared`, or `UserDefaults.standard` keys (`"useMetricSystem"`, `"trainingGoal"`, `"preferredWorkoutIsIndoor"`, `"subjectiveFatigueOverrideToday"`) must call `.invalidate()` and restore keys in `defer`/`tearDown()`.
- **Token Budget & Non-Truncation (`DynamicAssetGroundingTests`, `CoachingEngineDataTests`)**: Every `CoachingAssetLibrary` `compactSummary` stays `<= 250` characters for the 4,096-token `FoundationModels` budget, while unprescribed interval rep grading preserves all detected sets without truncation.

## Verification & Gotchas

```bash
DEVICE_NAME=$(xcrun simctl list devices available | grep -m 1 "iPhone" | sed -E 's/^[[:space:]]+//; s/ \([A-F0-9-]+\).*//')
xcodebuild -project Runalyst.xcodeproj -scheme Runalyst -destination "platform=iOS Simulator,name=$DEVICE_NAME" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO test
swiftlint --strict RunalystTests/Engine
```

- **Gotcha — Duplicate Fixture Names vs `RunalystCoreTests`**: `GoldenTelemetryFixtures.swift`, `GoldenTemporalFixtures.swift`, `TelemetryNoiseInjector.swift`, and `WorkoutTelemetryFixture.swift` mirror the similarly named files in `../../RunalystCore/Tests/RunalystCoreTests/`; the copies here adapt `Runalyst.BucketData` (except `GoldenTemporalFixtures.swift`, which imports `RunalystCore` directly). Keep both in sync if golden recordings change.
- **Gotcha — Conditional `FoundationModels` Imports**: `CoachingEngineDataTests.swift` and `DynamicAssetGroundingTests.swift` import `FoundationModels` (wrapped with `#if canImport(FoundationModels)` in `DynamicAssetGroundingTests`), so they require an iOS 26 SDK toolchain (`macos-26` in CI).
- **Gotcha — Mixed Foundry Target Coverage**: Despite living under `RunalystTests/Engine/`, tests here also cover `Runalyst/CoachingEngine/`, `Runalyst/LiveCoach/`, `Runalyst/Models/`, and `Runalyst/Views/` components (`DrillExecutionScorecard`, `HeartRateTrajectoryMapView`, `RunDetailView`, `RunVarianceMapView`, `RunListRowView`).
