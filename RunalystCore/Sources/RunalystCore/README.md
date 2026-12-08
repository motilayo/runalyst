# RunalystCore

Pure, deterministic sports-science Swift Package (`RunalystCore`) forming Layer 1 (the Reference Core) of Runalyst. It owns all biomechanical filtering, interval segmentation, run classification, workload/readiness math, training-zone and session-horizon synthesis, physiological diagnostics, real-time Watch adaptive pacing, structured AI tool contracts, and Wind Tunnel physics simulation—and explicitly does **not** own Apple HealthKit ingestion, SwiftData persistence, WatchConnectivity transport, SwiftUI rendering, or `FoundationModels` LLM execution (owned by the `Runalyst` iOS and `RunalystWatch` Foundry layers).

## Architecture & Data Flow

```text
Raw Sensors / HealthKit (Foundry)
   |
   +--> [1 Hz Live Stream] ---> PacingSignalCore (Kalman + RingBuffer)
   |                                  |
   |                                  v
   |                            AdaptivePacingCore + PacingIndicatorsCore + LiveMetronomeCore
   |                                  |
   |                                  +--> WatchCompanionStateCore / LiveTrackCore / WatchRunDebriefCore
   |
   +--> [Post-Run Buckets] ---> TheMold (TelemetryBucket)
                                      |
          +---------------------------+---------------------------+
          v                           v                           v
   TreadmillKinematicsCore     TelemetrySliceCore         FramboiseCore
   (indoor smoothing/incline)  (primer/main split)        (dead-stop scrub -> WorkingStats)
          |                           |                           |
          +---------------------------+---------------------------+
                                      |
                                      v
                        IntervalSegmenterCore -> RunClassifierCore
                                      |
          +---------------------------+---------------------------+
          v                           v                           v
   PhysiologicalDiagnosisCore  DrillPatternCore /          TemporalSnapshotCore
   + RunGradeCore              DrillEvaluationCore /       + BanisterReadinessCore
                               DrillAdherenceCore          + MacroVolumeCore
                                      |                           |
                                      +-------------+-------------+
                                                    |
                                                    v
                                       TrainingZoneCore -> SessionSynthesisCore
                                       -> SessionHorizonCore -> SessionPlanCore
                                                    |
                                                    v
                        +---------------------------+---------------------------+
                        v                           v                           v
               AthleteCalibrationCore      OrthogonalToolsCore        WindTunnelCore / Oracle
               + WatchTargetPaceOption     + HistoricalQueryCore      (deterministic QA harness)
```

Related entry points: [Root README](../../../README.md), [Assay Gate Script](../../../assay.sh), [Package Manifest](../../Package.swift).

## Module / File Map

52 Swift source files organized across 10 domain subsystems:

### 1. Shared Domain Models & Telemetry Primitives (3 files)

| File | Key Public Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `TheMold.swift` | `TelemetryBucket`, `WorkingStats`, `IntervalPhaseKind`, `IntervalPhaseSegment`, `IntervalOscillationCycle`, `IntervalSegmentationReport`, `SubjectiveDistressSignal`, `UserOverrideState`, `PacingBand`, `RunDirective`, `TelemetrySplit` | Canonical value-type domain contracts shared across ingestion, segmentation, readiness, and AI directives. |
| `TelemetrySliceCore.swift` | `TelemetrySliceCore` | Half-open/midpoint-safe offset slicing and partitioning for combined workouts (`Primer -> Main Run`). |
| `WorkoutMathCore.swift` | `WorkoutMathResultCore`, `WorkoutMathCalculatorCore` | Deterministic delta/percentage math and pace/numeric string parsing and formatting. |

### 2. Telemetry & Working Stats (2 files)

| File | Key Public Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `FramboiseCore.swift` | `FramboiseCore` | Dead-stop scrubbing, brief wrist-glance cadence dip rescue, working averages, CVs/slopes/Z4%, cardiac drift, cadence fade, splits, and tags. |
| `TreadmillKinematicsCore.swift` | `TreadmillKinematicsResult`, `TreadmillKinematicsCore` | Indoor treadmill wrist-pace median filtering + 25% outlier clamping, post-workout distance calibration reconciliation, and incline review detection. |

### 3. Classification & Interval Segmentation (2 files)

| File | Key Public Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `IntervalSegmenterCore.swift` | `IntervalSegmenterCore` | Centered rolling local baseline segmentation, sub-20s phase debouncing, multi-signal cycle corroboration, and quintile progression checks. |
| `RunClassifierCore.swift` | `ClassificationConfidenceResolution`, `RunClassifierCore` | Workout taxonomy classification, confidence/aerobic-pair gating, hill repeat detection, and urban traffic entropy checks. |

### 4. Baselines, Snapshots & Macro Analytics (8 files)

| File | Key Public Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `TemporalSnapshotCore.swift` | `CalendarWeekSlice`, `RollingWindowSlice`, `TemporalSnapshotReport`, `TemporalSnapshotCore` | Half-open Monday-to-Monday calendar weeks, rolling 7d/30d windows, dimensional pace, and duration-weighted kinematics. |
| `MacroVolumeCore.swift` | `VolumeRunSample`, `DayVolumeBucket`, `WeekVolumeBucket`, `ClassificationCount`, `MacroVolumeSummary`, `DashboardTrajectorySynthesis`, `MacroVolumeCore` | Dashboard 7-day/weekly volume buckets and 30-day trajectory synthesis summaries. |
| `BanisterReadinessCore.swift` | `WorkloadSession`, `ACWRZone`, `BanisterReadinessReport`, `BanisterReadinessCore`, `StreakRunSample`, `StreakAndVolumeSummary` | Acute:Chronic Workload Ratio (ACWR) classification, safety gate directive overrides, and consecutive run streak summaries. |
| `BanisterReadinessCore+DeloadGuard.swift` | `BanisterReadinessCore` (`isTrueDeloadVolumeDrop`) | Distinguishes genuine deload volume drops (>= 25%) from 2–4 day rest gaps after healthy 10-day load. |
| `GoalBenchmarkCore.swift` | `GoalVolumeStatus`, `GoalReadinessPresentationSpec`, `GoalBenchmark`, `GoalBenchmarkCore` | Race/goal weekly and long-run distance benchmarks and dashboard readiness presentation specs. |
| `ProgressionChartCore.swift` | `ProgressionMetricCore`, `ChartTimeHorizonCore`, `ChartRunInputCore`, `ChartPointCore`, `ChartSegmentCore`, `ProgressionChartCore` | Time-horizon filtering and run-type segmented data series for progression charts. |
| `LifetimeMilestonesCore.swift` | `MilestoneRunSample`, `MilestoneBadgeIdentifier`, `MilestoneMedallionShape`, `MilestoneBadgeSpec`, `PersonalRecordsSummaryCore`, `LifetimeMilestonesCore` | Lifetime distance/pace/EF personal records and milestone badge unlock evaluation. |
| `LifetimeMilestonesCore+Formatting.swift` | `MilestoneBadgeSpec` (formatting helpers) | Metric/imperial badge subtitles, workout card metric labels, and earned narrative prose. |

### 5. Training Zones, Session Synthesis & Horizon Planning (8 files)

| File | Key Public Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `TrainingZoneCore.swift` | `DailySessionIntent`, `PaceRange`, `TrainingZoneMatrix`, `TrainingZoneAnchorSample`, `TrainingZoneCore` | Fitness-proximate anchor pace resolution and deterministic 5-zone pacing matrix generation. |
| `SessionSynthesisCore.swift` | `SynthesisRunSample`, `AthleteSynthesisContext`, `TrainingPhase`, `SessionIntensityZone`, `PrimerDrillKey`, `PlannedSessionSpec`, `SynthesizedHorizonDay`, `WeightedBaselineStats`, `TrajectoryVerdict`, `TrajectoryAssessment`, `WeekdayTemplateSpec`, `SessionSynthesisCore`, `RecentLimiterAssessment` | Daily pre-run/completed-today coaching state, 30-day weighted baselines, trajectory verdicts, and biomechanical limiter assessment. |
| `SessionSynthesisCore+Load.swift` | `CumulativeDailyLoad`, `SessionSynthesisCore` (load helpers) | 48-hour quality stimulus check, weekly run count/minutes, daily cumulative load, and bounded drift lookup. |
| `SessionSynthesisCore+DirectivePresentation.swift` | `SessionDirectivePresentation`, `SessionSynthesisCore.DirectivePresentation` | Pure presentation contract (`canonicalHeadline`, `fallbackBody`, `directiveCacheToken`) and contradiction reconciliation for Today's Directive cards. |
| `SessionHorizonCore.swift` | `SessionHorizonCore` | Progressive long-run km scaling, steady-state split drift, dynamic max HR resolution, and continuous multi-day horizon synthesis. |
| `SessionHorizonCore+Templates.swift` | `SessionHorizonCore` (`templateSpecForWeekday`) | Weekday training schedule templates and duration scaling rules. |
| `SessionPlanCore.swift` | `SegmentRole`, `PrescribedStep`, `PrescribedSegment`, `SessionPlan`, `PrimerPlanInput`, `MainRunPlanInput`, `SessionPlanCore` | Unified multi-segment Watch session plan builder combining optional Primer and Main Run segments. |
| `SessionPlanCore+MainRunSteps.swift` | `SessionPlanCore` (`buildMainRunSteps`) | Expands `MainRunPlanInput` into ordered warm-up, main-effort, and cool-down `PrescribedStep` arrays. |

### 6. Drills, Schedules & Execution Evaluation (7 files)

| File | Key Public Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `DrillScheduleCore.swift` | `DrillPhaseKindCore`, `DrillPhaseSpec`, `DrillScheduleCore` | Canonical drill archetypes (`Cadence Pyramids`, `Rhythm Intervals`, `Tempo Surges`, `Strides`), duration templates, and indoor/walk-recovery defaults. |
| `DrillScheduleCore+Breakdown.swift` | `DrillScheduleCore` (phase & prose helpers) | Builds `DrillPhaseSpec` sequences, concise interval summaries, display names, and target cadence ranges. |
| `DrillPatternCore.swift` | `DrillPatternMatchCore`, `DrillPatternCore`, `SegmentStatsCore` | Autonomous drill recognition from raw telemetry buckets or workout segment statistics. |
| `DrillPatternCore+Extended.swift` | `DrillPatternCore` (`detectThresholdSurgesWithWalkRecovery`) | Detects threshold surge workouts paired with continuous active walk/jog recoveries. |
| `DrillEvaluationTypesCore.swift` | `DrillAdherenceTierCore`, `DrillIntervalRepCore`, `DrillIntervalSummaryCore`, `DrillEvaluationSegmentCore`, `DrillEvaluationContextCore` | Shared drill evaluation inputs, per-rep adherence structs, and `framboiseTags` serialization/parsing. |
| `DrillEvaluationCore.swift` | `DrillEvaluationCore` | Continuous, segment-based, waveform-based, and schedule-based rep-by-rep drill adherence evaluation. |
| `DrillAdherenceCore.swift` | `DrillAdherenceInputCore`, `DrillAdherenceResultCore`, `DrillAdherenceCore` | Reconciles rep counts, cadence target bands, HR zone compliance, and vertical oscillation into scorecard results. |

### 7. Physiological Diagnostics & Run Grading (3 files)

| File | Key Public Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `PhysiologicalDiagnosisCore.swift` | `EnvironmentalModifier`, `WeatherProxyCore`, `DeviationSeverity`, `CadenceCausalVerdict`, `CardiacCausalVerdict`, `VerticalEconomyVerdict`, `PacingExecutionVerdict`, `PhysiologicalFinding`, `PhysiologicalVerdicts`, `PhysiologicalSplitSample`, `PhysiologicalDiagnosisInput`, `PhysiologicalDiagnosisInputCore`, `PhysiologicalDiagnosisCore` | Deterministic root-cause verdicts for cadence, cardiac decoupling, vertical economy, and pacing execution. |
| `PhysiologicalDiagnosisCore+Takeaways.swift` | `AerobicStrainEvaluation`, `RunTakeawayItemCore`, `RunTakeawaySummary`, `DrillAdherenceContext`, `IntervalSummaryContext`, `PhysiologicalDiagnosisCore` (takeaway helpers) | Aerobic strain evaluation, threshold goal tiering, and structured post-run takeaway generation. |
| `RunGradeCore.swift` | `RunGradeInput`, `RunGradeReport`, `RunGradeCore` | Deterministic A–F workout grading with strengths and primary focus takeaway. |

### 8. Adaptive Pacing, Calibration & Watch Sync (14 files)

| File | Key Public Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `PacingSignalCore.swift` | `TelemetryTick`, `KalmanFilter1D`, `ConditionedTelemetryTick`, `PacingMetric`, `RollingWindowStats`, `TelemetryRingBuffer`, `TelemetryStalenessPolicy` | 1 Hz sensor conditioning via scalar Kalman filters, non-allocating ring buffer stats, and staleness policy. |
| `PacingIndicatorsCore.swift` | `EFSource`, `EfficiencyDriftTracker`, `BiomechanicalAssessment`, `BiomechanicalDegradationIndex` | Real-time Efficiency Factor drift and GCT + cadence drop biomechanical degradation tracking. |
| `LiveMetronomeCore.swift` | `TactileCueMode`, `ActiveTactileCue`, `SteppedMetronomeRamp`, `ParsedIntervalPrescription`, `LiveMetronomeCore` | Stepped cadence entrainment, effort-down/effort-up tactile cues, and duty-cycled haptic pulse timing. |
| `AdaptivePacingCore.swift` | `PacingLocation`, `AdaptivePacingConfiguration`, `PacingState`, `PacingReason`, `PacingEvent`, `PaceDeviation`, `AdaptivePacingCore` | Real-time closed-loop watchOS pacing state machine (calibration, tracking, surge, recover, drift detection). |
| `AdaptivePacingCore+Triggers.swift` | `AdaptivePacingCore` (trigger & damping helpers) | Protection-first `recover` and Progression `surge` trigger evaluation, back-on-target checks, and entrainer damping. |
| `AdaptivePacingCore+PrescribedSegments.swift` | `SessionPlanCursor`, `AdaptivePacingCore` (plan execution helpers) | Pause-aware cursor tracking through unified Primer and Main Run `SessionPlan` segments and steps. |
| `AdaptivePacingCore+SessionBlocks.swift` | `AdaptiveBlockKind`, `AdaptiveBlockState`, `AdaptiveBlockBackoffTracker`, `AdaptivePacingCore` (micro-block helpers) | Timed Watch adaptive micro-blocks (e.g., cadence resets, threshold blocks) and per-run backoff caps. |
| `AdaptivePacingCore+Presentation.swift` | `PacingAccentToken`, `PacingHapticSemantic`, `PacingFeedbackSpec`, `PacingEventFeedbackSpec`, `AdaptivePacingDisplayState`, `PacingDisplayState`, `PacingEvent` / `PacingDisplayState` / `AdaptivePacingCore` extensions | Pre-rendered hollow UI display snapshots and multimodal haptic/voice/accent specs for Watch & iOS. |
| `AthleteCalibrationCore.swift` | `AthleteCalibrationProfile`, `PacingIntentKind`, `WatchReadinessHint`, `PacingSessionIntent`, `AthleteCalibrationCore` | iPhone-derived athlete cardiovascular profile, readiness hints, and Watch day-string/intent calibration. |
| `AthleteCalibrationCore+CompanionPresentation.swift` | `WatchCompanionPresentation`, `CalibratedZoneCeilings`, `WatchResolvedSessionConfig` / `AthleteCalibrationProfile` extensions | Pre-rendered Watch companion card presentation and calibrated 5-zone HR ceilings. |
| `WatchTargetPaceOption.swift` | `WatchPacingContext`, `WatchTargetPaceOption`, `WatchResolvedSessionConfig`, `WatchRunIntent`, `WatchVoiceDeliveryTarget` | Versioned `WCSession` iPhone-to-Watch context payload, pace picker options, and Watch session config resolution. |
| `WatchCompanionStateCore.swift` | `WatchCompanionPhase`, `WatchRemoteCommand`, `WatchLiveRunSnapshot` | Versioned Watch-to-iPhone live run snapshot and bidirectional remote workout commands. |
| `WatchRunDebriefCore.swift` | `WatchRunDebrief`, `AdaptivePacingCore` (`buildRunDebrief`) | Deterministic post-run debrief bullets and formatted summary metrics for on-wrist review. |
| `LiveTrackCore.swift` | `LiveActivityDisplayMode`, `BiometricPaletteRGB`, `LiveTrackSnapshot`, `LiveTrajectoryPoint`, `TrackLapSplit`, `LiveTrajectorySummary`, `LiveTrackCore`, `LiveTrackCalculator`, `LiveTrackAccumulator`, `RawSample` | 400m stadium track kinematics, ghost pacer deltas, rolling 8-minute trajectory, and Live Activity snapshots. |

### 9. Orthogonal AI Tools & Historical Query (2 files)

| File | Key Public Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `OrthogonalToolsCore.swift` | `WorkoutInspectionTelemetry`, `ScheduledDayProjection`, `ReadinessWorkloadProjection`, `WorkoutHistoryComparison`, `CoachActionOutcome`, `OrthogonalToolsCore` | Structured, prose-free domain projections and workout comparisons backing on-device FoundationModels tools. |
| `HistoricalQueryCore.swift` | `HistoricalSortMetricCore`, `HistoricalSortDirectionCore`, `HistoricalEnvironmentFilterCore`, `HistoricalQueryCriteriaCore`, `HistoricalCandidateSampleCore`, `HistoricalQueryCore` | Deterministic query parsing (metric, direction, indoor/outdoor, date filters) and candidate workout ranking. |

### 10. Wind Tunnel Physics Simulation & Oracle (3 files)

| File | Key Public Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `WindTunnelCore.swift` | `WindTunnelEnvironment`, `VirtualRunnerProfile`, `WindTunnelSegmentSpec`, `WindTunnelAdversarialEvent`, `WindTunnelHistorySeedSpec`, `WindTunnelScenario`, `WindTunnelGeneratedRun`, `SplitMix64`, `WindTunnelPhysicsEngine` | Reproducible `SplitMix64` 1 Hz and 15s-bucket virtual runner generator with adversarial sensor/fatigue events. |
| `WindTunnelScenariosCore.swift` | `WindTunnelScenarioCatalog` | Curated Wind Tunnel scenarios spanning outdoor, indoor, track, and adversarial edge cases. |
| `WindTunnelOracleCore.swift` | `WindTunnelOracle`, `WindTunnelObservedRun`, `WindTunnelAssertionResult`, `WindTunnelReport`, `WindTunnelCompletedWorkoutDTO`, `WindTunnelEvaluator` | Deterministic oracle grading engine and `#if DEBUG` Watch-to-iPhone simulation completion DTO. |

## Key Invariants & Contracts

- **Strict Directory Air-Gap**: Only `import Foundation` is permitted across all 52 files. Importing `HealthKit`, `SwiftData`, `CoreML`, `SwiftUI`, `OSLog`, or `FoundationModels` is forbidden and enforced by `./assay.sh` Gate 1.
- **Deterministic Time & Calendars**: Wall-clock `Date()` and `Calendar.current` are strictly forbidden (enforced by `./assay.sh` Gate 1b). Time-dependent APIs accept explicit `now: Date`, `DateInterval`, and `calendar: Calendar` parameters (defaulting to `Calendar(identifier: .gregorian)` where defaulted). `TemporalSnapshotCore` uses half-open intervals `[start, end)` so calendar weeks are disjoint and conservation of distance holds.
- **Swift 6 Concurrency Posture**: Built with `swift-tools-version: 6.0` (`.iOS(.v17)`, `.macOS(.v14)`, `.watchOS(.v10)`) and `.enableUpcomingFeature("ApproachableConcurrency")` on both `RunalystCore` and `RunalystCoreTests`. Core exposes pure value types (`struct` / stateless `enum` namespaces) conforming to `Sendable` (zero `actor` or `@MainActor` declarations in `Sources/RunalystCore/`).
- **Framboise & Treadmill Provenance**: When `FramboiseCore.calculateWorkingAverages` trims zero dead stops (`trimmed.count == originalBucketCount`), it preserves raw HealthKit totals/averages rather than re-summing buckets. Indoor runs pass through `TreadmillKinematicsCore` (median filtering + 25% clamping, > 5m calibration mutation reconciliation, incline decoupling flagging).
- **Combined-Session Slicing**: Combined `Primer -> Main Run` workouts are partitioned cleanly by elapsed offset via `TelemetrySliceCore` (midpoint-tested `[0, splitOffset)` vs `[splitOffset, +inf)`), isolating primer drill evaluation from main-run metrics.
- **Protection-First Adaptive Pacing**: `AdaptivePacingCore` always evaluates `recover` triggers before `surge` triggers, suppresses pace-only drift cues when `location == .indoor` (keeping cadence and HR cues active), and silences adjustments during primer segments or active refractory windows.
- **Versioned Watch Wire Contracts**: `WatchPacingContext` (`currentSchemaVersion = 2`) and `WatchLiveRunSnapshot` (`currentSchemaVersion = 1`) enforce `isSupportedSchema` checks (`schemaVersion <= currentSchemaVersion`) across iPhone <-> Watch `WCSession` transfers.
- **Zero Scripted AI Prose & Grounded Voice**: `OrthogonalToolsCore` emits raw numbers, enums, and diffs only—never conversational sentences. Banned cliché phrases are audited across Core and Foundry by `./assay.sh` Gate 4.
- **~500 LOC Soft Modularity Guideline**: Prefer splitting distinct concerns into `<Module>+Extension.swift` files around ~500 LOC, but correctness and guard preservation always override file length (`assay.sh` Gate 3 reports `>500 (OK)` as advisory only).

## Verification & Gotchas

Run the full Core purity, lint, mass, voice, and test assay from the repository root:

```bash
./assay.sh
```

Targeted Core checks:

```bash
swift test --package-path RunalystCore
swiftlint --strict RunalystCore/Sources
```

Gotchas observed in this package:
- **Advisory >500 LOC files**: 15 files currently exceed 500 LOC (up to 970 LOC in `AdaptivePacingCore+Presentation.swift`). Do not compress or split artificially just to satisfy a numeric threshold—`assay.sh` Gate 3 will not fail on `>500`.
- **Wall-clock regex in `assay.sh`**: Gate 1b greps literally for `Date()` and `Calendar.current`; even comments mentioning those exact tokens inside `RunalystCore/Sources/` will trip Gate 1b.
- **Namespace typealias quirk**: `SessionSynthesisCore+Load.swift` defines top-level `public struct CumulativeDailyLoad` plus `extension SessionSynthesisCore { public typealias CumulativeDailyLoad = RunalystCore.CumulativeDailyLoad }` for backwards-compatible call sites.
- **Test baseline**: `RunalystCoreTests` currently contains 353 test cases executed under Swift 6 (`ApproachableConcurrency`).
