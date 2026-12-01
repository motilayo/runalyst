## Context

Live paired-simulator diagnostics on `2026-11-23` (`iPhone 18 Pro Max` `5A0AE602-E346-4293-990D-636B008EAFF2` + `Apple Watch Series 12 (46mm)` `8BC3C6B9-1951-48A0-A0BD-64BAE03BF7E9`) revealed exactly what Simulator supports vs blocks:
- **Works reliably**: Paired `WCSession` context and message sync (`kNoErr`), `xcrun simctl privacy grant location/motion`, SwiftData persistence, and Watch/iPhone UI rendering.
- **Blocked by Simulator / macOS**: `xcrun simctl privacy grant health` fails (`Operation not permitted`), macOS TCC blocks headless Accessibility clicks (`AXIsProcessTrusted() == False`, Xcode 27 `DeviceHub.app`), and `simctl location` emits **zero** `CMPedometer` cadence updates and **zero** `HKLiveWorkoutDataSource` running metrics (`RunningSpeed`, `DistanceWalkingRunning`, `StepCount`, `RunningStrideLength`, `RunningPower`, `RunningGroundContactTime`, `RunningVerticalOscillation`).

Rather than relying on manual outdoor runs or fragile UI-clicking scripts, Runalyst can apply the Google Cloud "Wind Tunnel" agent testing paradigm: synthesize causal running biomechanics across all four environments with planted adversarial traps and deterministic answer keys, then drive the real Watch + iPhone pipelines (`AdaptivePacingCore`, `TelemetryEngine`, `WCSession`, `HealthKitManager` ingestion math, `SessionSynthesisEngine`, and `RunAnalyzerActor`) end-to-end.

## Goals / Non-Goals

### Goals
- Synthesize deterministic, biomechanically realistic 1 Hz `TelemetryTick` and 15-second `TelemetryBucket` streams across 4 environments (`indoorTreadmill`, `outdoorTrack`, `outdoorRoad`, `outdoorTrail`).
- Drive **real** Watch + iPhone state machines, `WCSession` transport, `WatchLiveCompanionBannerView`, `FramboiseEngine`, `RunClassifierCore`, `IntervalSegmenterCore`, `DrillIntervalEvaluator`, `SessionSynthesisEngine`, and `RunAnalyzerActor` deterministic directives without HealthKit TCC prompts or Accessibility clicks.
- Support accelerated `15x–30x` execution by default (`20x` completes a 45-minute workout in ~135 seconds) plus `1x` real-time live-watch inspection mode and `< 2s` headless `RunalystCoreTests`.
- Export a machine-gradable `wind_tunnel_report.json` with PASS/FAIL oracle checks and capture synchronized screenshots + OSLogs via `scripts/wind_tunnel.py`.

### Non-Goals
- Mocking out `WCSession` in dual-simulator mode (real `WCSession` transport between the Watch and iPhone simulator processes is explicitly tested).
- Bypassing or altering production Release code paths (all simulator drivers compile strictly under `#if DEBUG`).
- Invoking live `FoundationModels` LLM text inference inside CI assertions (the Wind Tunnel grades deterministic `RunAnalyzerActor` directive/prompt outputs directly for zero-flake assertions).

## Decisions

### Decision 1: Three-Layer Modular Core (`WindTunnelCore`, `WindTunnelScenariosCore`, `WindTunnelOracleCore`)
- **Choice**: Place pure physics, catalog scenarios, and oracle evaluation in `RunalystCore` across three focused files (`< 450 LOC` each):
  1. **`WindTunnelCore.swift`**:
     - `public enum WindTunnelEnvironment: String, Codable, Sendable, CaseIterable { case indoorTreadmill, outdoorTrack, outdoorRoad, outdoorTrail }`
     - `public struct VirtualRunnerProfile: Codable, Sendable, Equatable` (`age`, `heightCm`, `restingHR`, `maxHR`, `thresholdPaceSecPerKm`, `easyPaceSecPerKm`, `baseCadenceSPM`, `trainingGoal`, `hasFootpod`)
     - `public struct WindTunnelSegmentSpec: Codable, Sendable, Equatable` (`role: SegmentRole`, `title: String`, `drillId: String?`, `targetCadence: String?`, `durationSeconds: TimeInterval`, `targetPaceSecPerKm: Double`, `targetCadenceSPM: Double`, `hrFractionOfReserve: Double`, `isWalkRecovery: Bool`, `gradeFraction: Double`)
     - `public enum WindTunnelAdversarialEvent: Codable, Sendable, Equatable` (`.wristGlanceCadenceDip(startOffset:duration:)`, `.inclineRamp(startOffset:duration:gradeFraction:)`, `.redLightDeadStop(startOffset:duration:)`, `.gpsMultipathSpike(atOffset:spikeSpeedMPS:)`, `.lateCadenceFade(startOffset:dropSPM:)`, `.cardiacDriftSurge(startOffset:hrRiseBPM:)`)
     - `public struct WindTunnelScenario: Codable, Sendable, Equatable` (`id`, `name`, `environment`, `runnerProfile`, `seedHistorySpecs`, `plannedSessionTitle`, `segments`, `events`, `oracle`)
     - `public struct WindTunnelGeneratedRun: Codable, Sendable, Equatable` (`scenarioId`, `seed`, `isIndoor`, `totalDurationSeconds`, `totalDistanceMeters`, `ticks: [TelemetryTick]`, `buckets: [TelemetryBucket]`, `primerSegmentEndOffsetSeconds: TimeInterval?`, `primerDrillId: String?`, `primerTargetCadence: String?`, `seedHistory: [SynthesisRunSample]`)
     - `public enum WindTunnelPhysicsEngine`: `public static func generate(scenario: WindTunnelScenario, startDate: Date, seed: UInt64 = 42) -> WindTunnelGeneratedRun` using a self-contained `SplitMix64` PRNG for deterministic Gaussian sensor noise, cardiac lag (first-order exponential HR response `tau = 35s`), gradient metabolic cost (`+1%` grade adds proportional HR cost / slows pace outdoors while leaving indoor treadmill belt speed flat), and 15-second bucket aggregation matching `HealthKitManager`.
  2. **`WindTunnelScenariosCore.swift`**:
     - `public enum WindTunnelScenarioCatalog` providing `public static let allScenarios: [WindTunnelScenario]` and `public static func scenario(id: String) -> WindTunnelScenario?`:
       - `treadmill_pk97`: Exact reconstruction of the `2026-11-23` `45:06` / `5.75 km` indoor combined `Cadence Pyramids` (`10m`) + steady `5:53–5:58/km` Main Run (`35m`) with `7:30/km` easy-skewed history, `.wristGlanceCadenceDip`, and `ACWR = 1.32` / `.easeUp`.
       - `treadmill_incline_trap`: Indoor steady run with `.inclineRamp(+0.06)` where belt pace stays flat (`6:30/km`), HR drifts `+18 BPM`, and cadence compresses -> tests `needsInclineReview == true`.
       - `track_400m_intervals`: Outdoor 400m track `5K Rhythm Intervals` (`6 x 400m` fast + `200m` jog recovery), crisp 400m laps, `hasFootpod: true` with realistic oscillation/GCT.
       - `road_urban_stops`: Outdoor road steady run with two 30s `.redLightDeadStop` intervals and a `.gpsMultipathSpike` (`8.2 m/s` for 2s).
       - `trail_rolling_climbs`: Outdoor trail 40-minute run with `+10%` climbs and `-8%` descents testing elevation gain, cadence compression, and grade-adjusted effort.
       - `overreaching_strain_gate`: High-volume 30-day history triggering `TrajectoryVerdict.easeUp` (`ACWR 1.32`) verifying Today's Session and Horizon both downgrade quality work.
  3. **`WindTunnelOracleCore.swift`**:
     - `public struct WindTunnelOracle: Codable, Sendable, Equatable` (optional target assertions: `expectedClassification`, `expectedProvenance`, `expectedWorkingDurationRangeSeconds`, `expectedMinPhaseEndOffsetSeconds`, `expectedInclineReviewFlag`, `expectedTargetCadenceTag`, `expectedMinPrimerRepCount`, `expectedHeaderTitleDuringMain`, `expectedForbiddenDeviationStrings`, `expectedTodayDowngraded`, `expectedProhibitedPromptTokens`, `expectedLiveSnapshotCountMin`)
     - `public struct WindTunnelObservedRun: Codable, Sendable, Equatable`
     - `public struct WindTunnelAssertionResult: Codable, Sendable, Equatable` (`name`, `passed`, `expected`, `actual`)
     - `public struct WindTunnelReport: Codable, Sendable, Equatable` (`scenarioId`, `seed`, `timeScale`, `passed`, `durationWallClockSeconds`, `assertions`, `observed`, `generatedAtISO8601`)
     - `public enum WindTunnelEvaluator`: `public static func evaluate(observed: WindTunnelObservedRun, oracle: WindTunnelOracle, scenarioId: String, seed: UInt64, timeScale: Double, wallClockSeconds: Double, generatedAtISO8601: String) -> WindTunnelReport`.

### Decision 2: Accelerated Replay (`15x–30x`) & Live (`1x`) Injection Into `TelemetryEngine` (`#if DEBUG`)
- **Choice**: Add a `#if DEBUG` method `TelemetryEngine.ingestWindTunnelTick(_ tick: TelemetryTick, totalDistanceMeters: Double, suppressAudioFeedback: Bool)` in `RunalystWatch/TelemetryEngine.swift` that injects the tick directly into `self.core.ingest(tick, totalDistanceMeters: totalDistanceMeters)`, updates `latestDisplayState`, `latestTrackSnapshot`, `latestTrajectorySummary`, and pushes updates to `PacingViewModel` and `WatchContextStore`.
- **Rate Limiting `WCSession` at High Speeds**: At `timeScale = 20.0` (`50 ms` per simulated second), sending a `WCSession` message every `50 ms` would saturate WatchConnectivity. Therefore `WindTunnelWatchDriver` publishes live snapshots via `WatchContextStore.publishLiveSnapshot(..., forceImmediate: true)` on:
  - workout start (`.calibrating`),
  - every segment/step/block/state transition (`PacingEvent`),
  - periodic simulated cadence checkpoints (every `30` simulated seconds, i.e. `1.5s` wall-clock at `20x`),
  - and completion (`.completed` + `WatchRunDebrief`).
- **Time-Scale Support**: `RUNALYST_WIND_TUNNEL_TIME_SCALE` accepts any value in `[1.0, 60.0]`, defaulting to `20.0`. At `1.0`, ticks execute every `1000 ms` for real-time visual debugging on the Watch Simulator.
- **Alternative Considered**: Calling `WorkoutManager.startWorkout` + HealthKit authorization on Simulator and mutating `HKLiveWorkoutBuilder` externally. Rejected because `simctl privacy grant health` fails with `Operation not permitted` on Simulator, blocking headless runs unless a human taps the modal.

### Decision 3: Real Ingestion Pipeline Handoff (`WindTunnelCompletedWorkoutDTO`)
- **Choice**: Refactor `HealthKitManager.extractRunRecord(from workout: ...)` into a clean shared ingestion pipeline method `extractRunRecord(fromPrebuiltBuckets:..., workoutMetadata:..., workoutStartDate:..., workoutEndDate:..., totalDistanceMeters:..., isIndoor:..., hkWorkoutID:..., dataSource:..., engine:..., priorRuns:...)` that executes the exact production `FramboiseEngine`, `TreadmillKinematicsCore`, `IntervalSegmenterCore`, `RunClassifierCore`, `ModelManager`, `DrillIntervalEvaluator`, and `AthleteCalibrationCore` code.
- When `WindTunnelWatchDriver` finishes emitting ticks, it constructs a `#if DEBUG` `WindTunnelCompletedWorkoutDTO` (containing `scenarioId`, `seed`, `startDateEpoch`, `endDateEpoch`, `totalDistanceMeters`, `isIndoor`, `hasFootpod`, `buckets`, and `primerSegment` metadata mirroring `.segment` `HKWorkoutEvent` metadata) and sends it to iPhone via `WCSession.transferUserInfo(["windTunnelCompletedWorkout": encodedData])`.
- `WatchCalibrationBridge` (`#if DEBUG` handler in `didReceiveUserInfo`) forwards the DTO to `WindTunnelPhoneDriver`, which:
  1. Records all observed live `WatchLiveRunSnapshot` titles, deviation strings, and debrief metrics received from Watch;
  2. Runs `HealthKitManager.shared.extractRunRecord(fromPrebuiltBuckets:...)` and persists the resulting `RunRecord` to SwiftData;
  3. Runs `SessionSynthesisEngine` (recording Today's Session & Horizon downgrade state + belt pace) and `RunAnalyzerActor` deterministic directive context assembly (recording `cadenceContext` / `directiveContext` without triggering live `FoundationModels` network/device unavailability flakes);
  4. Calls `WindTunnelEvaluator.evaluate(...)` and writes JSON to `Documents/wind_tunnel_report.json`.

### Decision 4: Single-Command CLI Orchestrator (`scripts/wind_tunnel.py`)
- **Choice**: Implement `scripts/wind_tunnel.py` using Python 3 standard library (`subprocess`, `json`, `argparse`, `time`, `pathlib`) with:
  - `--scenario <id>` or `--suite all`
  - `--speed <float>` (default `20.0`, e.g., `--speed 1` for live watch)
  - `--seed <int>` (default `42`)
  - `--skip-build`
  - `--output-dir <path>` (defaults to `/tmp/runalyst_wind_tunnel/<timestamp>`)
  - Automatic `xcrun simctl list pairs -j` parsing to locate/boot an active Watch + iPhone pair, `xcodebuild build` for `Runalyst` + `RunalystWatch`, `xcrun simctl install`, `simctl privacy grant location/motion`, Watch/iPhone launch with `SIMCTL_CHILD_RUNALYST_WIND_TUNNEL_*` env vars, optional `simctl location start` for outdoor scenarios, keyframe `simctl io screenshot` captures (`iphone_live.png`, `watch_primer.png`, `watch_main.png`, `watch_debrief.png`, `iphone_post_run.png`), OSLog capture, polling for `Documents/wind_tunnel_report.json`, scorecard formatting, and `try/finally` cleanup of log processes + `simctl location clear`.

## Modularity & Companion Extension Plan

- `WindTunnelCore.swift` (`~350 LOC`), `WindTunnelScenariosCore.swift` (`~320 LOC`), `WindTunnelOracleCore.swift` (`~250 LOC`) keep every `RunalystCore` file comfortably `< 450 LOC`.
- `#if DEBUG` drivers live in dedicated subdirectories (`RunalystWatch/Debug/WindTunnelWatchDriver.swift`, `Runalyst/Debug/WindTunnelPhoneDriver.swift`) and are explicitly registered in `Runalyst.xcodeproj/project.pbxproj`.
- Refactoring `HealthKitManager.extractRunRecord` separates HealthKit sample fetching from pure bucket ingestion without duplicating math.

## Engineering Org Tier Delegation Split

- **Tier 2 (`senior-engineer`, `Model: "pro"`)**: `WindTunnelCore.swift`, `WindTunnelOracleCore.swift`, `TelemetryEngine.swift` `#if DEBUG` tick hook, `HealthKitManager.swift` bucket-ingestion helper extraction, and `WindTunnelPhoneDriver.swift` (SwiftData + `RunAnalyzerActor` + `SessionSynthesisEngine` wiring).
- **Tier 3 (`mid-jnr-engineer`, `Model: "flash"`)**: `WindTunnelScenariosCore.swift` catalog, `WindTunnelWatchDriver.swift`, `WatchContextStore.swift` / `WatchCalibrationBridge.swift` `#if DEBUG` `WCSession` transport wiring, `Runalyst.xcodeproj` file registration, `scripts/wind_tunnel.py`, and `WindTunnelTests.swift`.
- **Tier 4 (`research`, `Model: "flash_lite"`)**: Assay verification, Release build symbol check, and simulator smoke-test verification.

## Risks / Trade-offs

- **`WCSession` delivery latency or dropped snapshots at 30x+ speeds** -> **Mitigation**: Default to `20x`, force-publish only on transitions and 30s simulated intervals, and use `transferUserInfo` (guaranteed delivery queue) for the completed workout DTO.
- **Fresh-install HealthKit, Notification, and Onboarding modals popping up on Simulator during `WindTunnelPhoneDriver` / `WindTunnelWatchDriver` runs** -> **Mitigation**: Gate all four first-launch prompt touchpoints strictly under `#if DEBUG` when `RUNALYST_WIND_TUNNEL_SCENARIO` is set: (1) `RunalystWatch/Views/StartRunView.swift:98` (`workoutManager.requestAuthorizationIfNeeded()`), (2) `Runalyst/Views/DashboardView.swift:895` (`HealthKitManager.shared.requestAuthorizationIfNeeded()`), (3) `Runalyst/Services/LiveActivityManager.swift:381` (`center.requestAuthorization(options: [.alert, .sound])`), and (4) `OnboardingView` (via `scripts/wind_tunnel.py` writing `hasCompletedOnboarding = true` and `hasCompletedOnboardingAssessment = true` before launch). When `RUNALYST_WIND_TUNNEL_SCENARIO` is unset (and in all Release builds), normal fresh-install HealthKit, notification, and onboarding prompts remain 100% active.
- **Xcode `project.pbxproj` missing new files on Watch target** -> **Mitigation**: Include explicit `xcodebuild build` verification for both `Runalyst` and `RunalystWatch` schemes (Debug + Release) and `scripts/wind_tunnel.py` smoke run.

## Migration Plan

1. Implement Phase 1 (`RunalystCore` Wind Tunnel engine, scenarios, oracle, and headless `WindTunnelTests`), verifying `./assay.sh` and `< 2s` test execution.
2. Implement Phase 2 (`#if DEBUG` Watch & iPhone drivers + `WCSession` DTO + Xcode project wiring) and verify Debug + Release builds.
3. Implement Phase 3 (`scripts/wind_tunnel.py`) and run `--suite all` on paired Simulators to record baseline metrics before applying `session-diagnostics-coherence-and-watch-fidelity`.

## Open Questions

- None; user confirmed full 3-layer Wind Tunnel scope, `15x–30x` accelerated default with optional `1x` live-watch flag, and all 4 v1 environments (`indoorTreadmill`, `outdoorTrack`, `outdoorRoad`, `outdoorTrail`).
