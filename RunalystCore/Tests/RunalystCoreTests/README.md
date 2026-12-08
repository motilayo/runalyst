# RunalystCoreTests

`RunalystCoreTests` is the Layer 1 Crucible test suite for the pure `RunalystCore` Swift package. It owns deterministic unit, invariant, golden-fixture, adversarial-noise, and headless wind-tunnel verification of biomechanical, pacing, readiness, and coaching-projection math; it explicitly does NOT own Apple framework integration (`HealthKit`, `SwiftData`, `CoreML`, `FoundationModels`, `SwiftUI`, `WatchConnectivity`), which is tested in the app and watch targets.

## Architecture & Data Flow

```text
Golden & Synthetic Fixtures                 Deterministic Noise
  - GoldenTelemetryFixtures (ADR-0006/07)     - TelemetryNoiseInjector (LCG seed=42)
  - GoldenTemporalFixtures (DST/week math)    - PacingSessionFixtures.injectNoise
  - PacingSessionFixtures (1 Hz tick streams)
                    |                                   |
                    +-----------------+-----------------+
                                      v
                        @testable import RunalystCore
                  (Pure math, state machines, WindTunnel physics)
                                      |
                                      v
                     Swift Testing Crucible (34 @Suite / 353 @Test)
                Executed in ~0.19s via `swift test --package-path RunalystCore`
```

- Parent package overview: [`../../README.md`](../../README.md)
- Pure domain source layer under test: [`../../Sources/RunalystCore/README.md`](../../Sources/RunalystCore/README.md)

## Module / File Map

All 35 `.swift` files in `RunalystCore/Tests/RunalystCoreTests/` consist of 4 fixture/noise utilities and 31 Swift Testing (`import Testing`) suite files declaring 34 `@Suite` structs and 353 `@Test` cases (`0` `XCTestCase` classes).

### Fixtures & Noise Injection (4 files)

| File | Role / Core Modules | Framework | Key Fixtures & Capabilities |
| :--- | :--- | :--- | :--- |
| `GoldenTelemetryFixtures.swift` | Fixture -> `TheMold`, `FramboiseCore`, `IntervalSegmenterCore`, `DrillEvaluationCore` | Utility / Fixture | Curated authentic recordings (`authenticIntervals31Min`, `hillySteadyAerobicRun`, `monotonicProgressionRun`, `cityRunTrafficStops`, `treadmillPK97CombinedBuckets`) and `WorkoutTelemetryFixture` / `BucketTelemetrySample` builders. |
| `GoldenTemporalFixtures.swift` | Fixture -> `TemporalSnapshotCore`, `MacroVolumeCore` | Utility / Fixture | Authentic multi-session timeline (`makeReferenceTimeline`, `makeFast5kRaceSample`) with fixed `America/New_York` Monday-start calendar proving `9.46 km` week vs `19.5 km` rolling 7-day separation. |
| `PacingSessionFixtures.swift` | Fixture -> `AdaptivePacingCore`, `PacingSignalCore`, `PacingIndicatorsCore` | Utility / Fixture | 1 Hz `TelemetryTick` generators for 7 scenarios (steady easy, heat drift, 4% hill climb, HR ceiling spikes, form collapse, 50% sensor dropout, 7,200-tick 2h run) plus `DeterministicRNG` and `injectNoise`. |
| `TelemetryNoiseInjector.swift` | Utility -> `TelemetryBucket` pipelines | Utility / Fixture | 64-bit LCG `DeterministicRNG` injecting repeatable sensor jitter (`injectSensorJitter`: `+/- 1.5 SPM`, `+/- 1.5 BPM`, `+/- 3.0 s/km`) and adversarial stress (`injectChaos`: `+/- 2.0 BPM`, `+/- 4.0 s/km`). |

### Core Primitives, Classification & Signal Processing (8 files)

| File | Tested Core Module(s) | Framework | Key Test Scenarios & Invariants |
| :--- | :--- | :--- | :--- |
| `RunalystCoreTests.swift` | `TheMold`, `TrainingZoneCore`, `GoalBenchmarkCore`, `RunClassifierCore` | Swift Testing (4 `@Suite`, 12 `@Test`) | `TelemetryBucket` speed & `Codable` bit-parity, `WorkingStats` economy ratios, `SubjectiveDistressSignal` safety overrides, `RunDirective` precedence, zone matrices, benchmark volume status, and confidence gates. |
| `FramboiseCoreTests.swift` | `FramboiseCore`, `RunClassifierCore`, `IntervalSegmenterCore`, `DrillPatternCore`, `TreadmillKinematicsCore` | Swift Testing (1 `@Suite`, 12 `@Test`) | Dead-stop & 125 SPM floor filtering, zero-bucket exclusion, `workingDuration <= rawDuration` cap, CV/slope/Zone 4 math, jitter invariance, PK97 wrist-glance rescue, zero-HR rejection, and drift recalibration. |
| `IntervalSegmenterCoreTests.swift` | `IntervalSegmenterCore`, `FramboiseCore`, `RunClassifierCore` | Swift Testing (1 `@Suite`, 8 `@Test`) | Corroborated cycle segmentation on 31-min intervals, adversarial jitter tolerance, hilly steady rejection, monotonic quintile progression (including trailing cooldown bucket), sub-20s debouncing, dominant pace surge, and PK97 timestamp preservation. |
| `TreadmillKinematicsCoreTests.swift` | `TreadmillKinematicsCore` | Swift Testing (1 `@Suite`, 4 `@Test`) | Median pace filtering clamping extreme 25% outliers, Watch calibration mutation detection (`> 5 m`) and bucket distance reconciliation, indoor-only incline review decoupling flags, and full indoor processing. |
| `WorkoutMathCoreTests.swift` | `WorkoutMathCore` (`WorkoutMathCalculatorCore`) | Swift Testing (1 `@Suite`, 3 `@Test`) | Deterministic pace, distance, and heart rate delta calculations between current and baseline metrics. |
| `PacingSignalCoreTests.swift` | `PacingSignalCore` | Swift Testing (1 `@Suite`, 10 `@Test`) | Kalman seeding without warmup ramp, artifact rejection, dropout handling, speed Kalman bounds, window coverage gate, constant memory across 7,200 ticks, effective cadence preference, staleness policies, and grade fraction math. |
| `PacingIndicatorsCoreTests.swift` | `PacingIndicatorsCore` | Swift Testing (1 `@Suite`, 7 `@Test`) | Cardiac drift detection, suspending delta-EF on hill climbs without power, source mismatch and indoor no-power nil guards, form breakdown evaluation, relative vs absolute baselines, and ring-buffer baseline locking. |
| `PhysiologicalDiagnosisCoreTests.swift` | `PhysiologicalDiagnosisCore`, `RunGradeCore`, `WeatherProxyCore` | Swift Testing (1 `@Suite`, 5 `@Test`) | High-heat weather proxy modifiers, causal cadence verdicts, `RunGradeCore` scoring, and cadence prompt summaries when Ground Contact Time sensor is absent. |

### Adaptive Pacing, Metronome & Live Track (7 files)

| File | Tested Core Module(s) | Framework | Key Test Scenarios & Invariants |
| :--- | :--- | :--- | :--- |
| `AdaptivePacingCoreTests.swift` | `AdaptivePacingCore` | Swift Testing (1 `@Suite`, 15 `@Test`) | Bit-identical replay determinism, normal calibration vs persistent sensor failure, indoor speed-dropout fallback, refractory cooldowns, cumulative caps, back-on-target recovery, 7,200-tick crucible speed, pace drift debounce/reset, and non-contradictory deviation titles. |
| `AdaptivePacingCore+CadenceTests.swift` | `AdaptivePacingCore`, `SessionPlanCore` | Swift Testing (1 `@Suite`, 9 `@Test`) | Cadence baseline locking from calibration vs explicit intent, floor enforcement, drift debounce/cooldown and recovery reset, absolute floor triggers, feedback specs, display exposure, and nil-gap smoothing preserving metronome triggers. |
| `AdaptivePacingCore+ScenariosTests.swift` | `AdaptivePacingCore` | Swift Testing (1 `@Suite`, 7 `@Test`) | Sustained vs brief HR ceiling recovery, form breakdown recovery, efficiency drift recovery, compound trigger escalation, surge lockouts, and valid tempo surges. |
| `AdaptivePacingCore+PrescribedSegmentsTests.swift` | `AdaptivePacingCore`, `SessionPlanCore` | Swift Testing (1 `@Suite`, 13 `@Test`) | Paired plan step lifecycle, pause freezing countdowns, skip-to-next segment, plan attachment preservation, precedence blocking upward cues, lag-aware cadence settle & HR grace, indoor HR/cadence cues, ramp-up HUD properties, and recovery-flush pace suppression. |
| `AdaptivePacingCore+WatchCompanionTests.swift` | `AdaptivePacingCore`, `SessionPlanCore`, `WatchRunDebriefCore` | Swift Testing (1 `@Suite`, 28 `@Test`) | Run intent profiles (recovery/steady/push), calibration cues, surge/form-check/drift choreography, voice delivery truth table, indoor outlier clamping & cadence reset floor, block abort caps, and unified `WatchRunDebrief` formatting/cadence grammar. |
| `LiveMetronomeCoreTests.swift` | `LiveMetronomeCore` | Swift Testing (1 `@Suite`, 20 `@Test`) | Prescription string parsing (ranges, case, low-SPM clamping, invalid inputs), midpoint extraction, beat interval math, duty-cycled haptics (disabled, initial vs post lock-in), gradual stepped ramp, early lock-in silence, timeout backoff, and effort-down invariants. |
| `LiveTrackCoreTests.swift` | `LiveTrackCore` | Swift Testing (1 `@Suite`, 16 `@Test`) | Lap rollover & boundary guards, ghost pacer kinematics & suppression, metric/imperial formatting parity, stride frequency clamping/pausing, oval geometry symmetry, RGB distinctness, accumulator pruning, Codable round-trips, display-mode cycling, and segment-scoped ghost pacer. |

### Drills, Session Planning & Watch Companion State (6 files)

| File | Tested Core Module(s) | Framework | Key Test Scenarios & Invariants |
| :--- | :--- | :--- | :--- |
| `DrillScheduleCoreTests.swift` | `DrillScheduleCore`, `DrillScheduleCore+Breakdown` | Swift Testing (1 `@Suite`, 13 `@Test`) | Canonical template minutes, walk recovery defaults, acute fatigue 10m cadence pyramids, 10m/35m tempo surges, universal warmup/cooldown structure, readiness modulation on strides, aerobic strain evaluation, and indoor/outdoor takeaway prose & ramp-ups. |
| `DrillPatternCoreTests.swift` | `DrillPatternCore`, `DrillPatternCore+Extended` | Swift Testing (1 `@Suite`, 2 `@Test`) | Autonomous strides pattern detection and schedule-matching heuristics. |
| `DrillEvaluationCoreTests.swift` | `DrillEvaluationCore`, `DrillEvaluationTypesCore`, `DrillScheduleCore` | Swift Testing (1 `@Suite`, 5 `@Test`) | Continuous drill adherence scoring, framboise tag serialization round-trips, ramp lead-in skipping, PK97 Tier-3 per-rep waveform grading, and 7-minute primer schedule evaluation. |
| `SessionPlanAndSliceCoreTests.swift` | `SessionPlanCore`, `SessionPlanCore+MainRunSteps`, `TelemetrySliceCore`, `AdaptivePacingCore`, `AthleteCalibrationCore`, `DrillScheduleCore` | Swift Testing (1 `@Suite`, 10 `@Test`) | Paired primer + Zone 1 recovery plan generation, primer/main-run completion filtering, `SessionPlan` Codable compatibility, metric/imperial pace-band parsing, `TelemetrySliceCore` 420s splitting & phase clamping, indoor ramp-up steps, and main-run pace-drift relaxation. |
| `AthleteCalibrationCoreTests.swift` | `AthleteCalibrationCore`, `AthleteCalibrationCore+CompanionPresentation`, `WatchTargetPaceOption`, `DrillAdherenceCore`, `PhysiologicalDiagnosisCore` | Swift Testing (1 `@Suite`, 39 `@Test`) | Observed max HR vs Tanaka fallback, resting HR median, power-to-HR top quartile, prescription & intent mapping, `WatchPacingContext` Codable & schema versioning, stale-context resolution, readiness hints, companion pills/CTAs, bezel math, and calibrated zone ceilings. |
| `WatchCompanionStateTests.swift` | `WatchCompanionStateCore`, `WatchRunDebriefCore` | Swift Testing (1 `@Suite`, 24 `@Test`) | Legacy vs modern payload `Codable` compatibility (unit/voice/segment fields), phase mapping, prescribed drill vs run-intent header precedence past primer window, live snapshot forwarding, staleness checks, idle defaults, and `WatchRemoteCommand` serialization. |

### Readiness, Synthesis, Milestones, Temporal Truth & AI Tools (10 files)

| File | Tested Core Module(s) | Framework | Key Test Scenarios & Invariants |
| :--- | :--- | :--- | :--- |
| `BanisterReadinessCoreTests.swift` | `BanisterReadinessCore`, `BanisterReadinessCore+DeloadGuard` | Swift Testing (1 `@Suite`, 13 `@Test`) | ACWR zones, safety gate triggers (ACWR threshold, subjective distress, cardiac decoupling, consecutive hard days), true deload vs rest-gap suppression, thermal decoupling tolerance, short-history vs post-layoff ACWR, and excluding primers from 48h streak compression. |
| `SessionSynthesisCoreTests.swift` | `SessionSynthesisCore`, `SessionSynthesisCore+Load`, `SessionHorizonCore`, `SessionHorizonCore+Templates`, `MacroVolumeCore`, `TemporalSnapshotCore`, `TrainingZoneCore`, `GoalBenchmarkCore`, `AthleteCalibrationCore` | Swift Testing (1 `@Suite`, 35 `@Test`) | Height-adjusted cadence floor, weighted baselines, day-completion rules, horizon long-run coupling, quality pace bands, exact volume partitioning, steady-state split drift exclusions, dynamic HR ceilings, training phase/layoff resolution, deload downgrades, 10K progression upgrades, and weekday templates. |
| `SessionDirectivePresentationTests.swift` | `SessionSynthesisCore+DirectivePresentation` | Swift Testing (1 `@Suite`, 7 `@Test`) | Canonical headlines and fallback bodies by `DailySessionIntent`, `directiveCacheToken` invalidation across all 5 dimensions, screenshot contradiction regression, and adversarial copy matrices for `.train`, `.fullRest`, and `.recoveryFlush`. |
| `LifetimeMilestonesCoreTests.swift` | `LifetimeMilestonesCore`, `LifetimeMilestonesCore+Formatting` | Swift Testing (1 `@Suite`, 10 `@Test`) | Fastest tier run selection for 5K, century volume progress, medallion shapes, badge repeat counts, earned subtitles & narrative prose, clinching run selection, multi-earned cumulative badges, and empty-collection safety. |
| `CoreSSOTTests.swift` | `LifetimeMilestonesCore`, `ProgressionChartCore`, `DrillAdherenceCore`, `BanisterReadinessCore` | Swift Testing (1 `@Suite`, 4 `@Test`) | Single-Source-of-Truth parity across milestone PRs/badges, daily duration-weighted progression chart aggregation & Y-domain bounds, deterministic Zone 2 drill adherence tiers, and ACWR status labels/color tokens. |
| `TemporalSnapshotHarnessTests.swift` | `TemporalSnapshotCore` (via `GoldenTemporalFixtures`) | Swift Testing (1 `@Suite`, 6 `@Test`) | Brick 1 temporal invariants: conservation of weekly distance (`9.46 km` vs `19.5 km`), strict calendar week disjointness, rolling 7-day separation, dimensional pace (`duration / distance`), duration-weighted cadence (`155.57 SPM`), and 167-hour spring DST week safety. |
| `TemporalSnapshotCoreTests.swift` | `TemporalSnapshotCore` | Swift Testing (1 `@Suite`, 3 `@Test`) | Brick 2 evaluation of `GoldenTemporalFixtures.makeReferenceTimeline()`, anthropometric cadence floor math, and empty-run snapshot safety. |
| `HistoricalQueryCoreTests.swift` | `HistoricalQueryCore` | Swift Testing (1 `@Suite`, 3 `@Test`) | Natural-language criteria parsing (`fastest outdoor 2026`), environment filtering & sorting, and comparison target extraction (`outdoor` vs `indoor`). |
| `OrthogonalToolsCoreTests.swift` | `OrthogonalToolsCore` | Swift Testing (1 `@Suite`, 6 `@Test`) | Pure `WorkingStats` workout inspection projection, continuous-timeline readiness/workload projection, acute-distress safety directive overrides, polymorphic comparison math, schedule timeline boundaries, and coach action safety enforcement. |
| `WindTunnelTests.swift` | `WindTunnelCore`, `WindTunnelScenariosCore`, `WindTunnelOracleCore`, `AdaptivePacingCore` | Swift Testing (1 `@Suite`, 4 `@Test`) | Bit-for-bit scenario generation determinism, physics invariants across 4 environments (treadmill incline trap, PK97 wrist-glance, track 400m intervals, urban road stops & GPS spike, trail rolling climbs), pass/fail oracle grading, and full-catalog headless `AdaptivePacingCore` simulation. |

## Key Invariants & Contracts

- **100% Swift Testing Doctrine**: Every test suite uses `import Testing` (`@Suite`, `@Test`, `#expect`, `#require`); `XCTest` executes `0` tests.
- **Deterministic Time & RNG**: Tests inject fixed epoch dates (`Date(timeIntervalSince1970:)`), explicit `Calendar(identifier: .gregorian)` + `TimeZone` anchors (`GoldenTemporalFixtures`, `WindTunnelTests`), and 64-bit LCG `DeterministicRNG` seeds (`TelemetryNoiseInjector`, `PacingSessionFixtures`) so suites remain invariant across timezones and replays.
- **Golden Fixture & Adversarial Noise Gates**: Real physiological signatures (`GoldenTelemetryFixtures`) are tested both clean and perturbed via `TelemetryNoiseInjector` (`+/- 1.5 SPM`, `+/- 1.5 BPM`, `+/- 3.0 s/km`) alongside synthetic 7,200-tick endurance streams and environmental traps (`WindTunnelTests`) to guard against cadence-floor regressions, cardiac-lag misclassifications, and O(N) memory growth.
- **Sub-Second Crucible Execution**: All 353 tests across 34 suites run natively on macOS (`arm64e-apple-macos14.0`) in ~0.19 seconds without simulator boot or persistence I/O.
- **Strict Concurrency Parity**: `RunalystCore/Package.swift` compiles both `RunalystCore` and `RunalystCoreTests` under `swift-tools-version: 6.0` with `.enableUpcomingFeature("ApproachableConcurrency")`.

## Verification & Gotchas

- **Run Core Crucible Tests**:
  ```bash
  swift test --package-path RunalystCore --quiet
  ```
- **Run Full Assay (Air-Gap, SwiftLint, LOC Advisory, Voice Lexicon, Crucible)**:
  ```bash
  ./assay.sh
  ```
- **Gotcha — `assay.sh` SwiftLint Scope**: `./assay.sh` runs `swiftlint --strict` on `RunalystCore/Sources` and `RunalystWatch`, not on `RunalystCore/Tests`. Run `swiftlint --strict RunalystCore/Tests` explicitly when auditing test files.
- **Gotcha — Mixed `XCTest` + `Testing` Output**: `swift test` prints `Test Suite 'All tests' passed ... Executed 0 tests` for the empty `XCTest` runner immediately before running the 353 Swift Testing tests (`✔ Test run with 353 tests in 34 suites passed`).
- **Gotcha — Minor `Date()` Usage in Two Test Files**: `DrillEvaluationCoreTests.swift` (line 10) and `HistoricalQueryCoreTests.swift` (line 19) still use `let now = Date()` for relative sample timestamps (while `SessionSynthesisCoreTests.swift` and `TemporalSnapshotHarnessTests.swift` only use `Date()` inside `cal.date(from:) ?? Date()` nil-coalescing fallbacks). Any test exercising calendar boundaries or time-of-day logic must use fixed `Date(timeIntervalSince1970:)` anchors instead.
