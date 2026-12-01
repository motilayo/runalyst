## Why

Testing Runalyst's live Apple Watch pacing engine, Watch-Phone `WCSession` mirroring, and post-run HealthKit/AI analysis currently requires going out for 30–60 minute runs across indoor and outdoor conditions. Furthermore, our empirical paired-simulator audit (`iPhone 18 Pro Max` + `Apple Watch Series 12 (46mm)`) proved that while `WCSession` sync works reliably in Simulator, `xcrun simctl privacy grant health` fails (`Operation not permitted`), macOS TCC blocks headless GUI clicks (`AXIsProcessTrusted() == False`), and `simctl location` emits zero `CMPedometer` cadence or `HKLiveWorkoutDataSource` running metrics (`RunningSpeed`, `DistanceWalkingRunning`, `StepCount`, `RunningStrideLength`, `RunningPower`, `RunningGroundContactTime`, `RunningVerticalOscillation`).

Following the "Wind Tunnel" testing paradigm (synthesizing causal environmental physics, planted adversarial traps, and deterministic ground-truth answer keys), we need an automated, deterministic 3-layer Virtual Runner Wind Tunnel across `RunalystCore`, `#if DEBUG` Watch/iPhone drivers, and a paired-simulator CLI orchestrator before advancing implementation of `session-diagnostics-coherence-and-watch-fidelity` or future features.

## What Changes

### 1. Pure Virtual Runner Physics & Oracle Engine (`virtual-runner-physics-engine`)
- Introduce `WindTunnelCore.swift`, `WindTunnelScenariosCore.swift`, and `WindTunnelOracleCore.swift` inside `RunalystCore` (pure `Foundation`, zero Apple frameworks, zero `Date()`).
- Model deterministic, seeded (`SplitMix64`) 1 Hz `TelemetryTick` and 15-second `TelemetryBucket` streams plus `.segment` boundary metadata across all four v1 running environments:
  - **Indoor Treadmill**: moving-belt cadence lock, wrist-pace jitter, thermal HR drift, incline ramp traps (HR strain spiking while belt pace stays flat), and brief wrist-glance cadence dips.
  - **Outdoor Track (400m)**: crisp interval work/recovery splits, strides, and 400m lap cadence precision.
  - **Outdoor Road / Urban**: rolling elevation, red-light dead stops (`speed <= 0.5 m/s`, `cadence == 0`), and GPS multipath spikes.
  - **Outdoor Trail**: steep positive/negative grade profiles (`+10%` climbs / `-10%` descents), grade-adjusted pace slowdown, and cadence compression.
- Provide a curated scenario catalog (including a faithful reconstruction of the `2026-11-23 PK=97` combined `Cadence Pyramids` + `pushPerformance` treadmill session and an overreaching `ACWR > 1.30` / `.easeUp` microcycle) paired with deterministic `WindTunnelOracle` answer keys and `WindTunnelEvaluator` PASS/FAIL grading.

### 2. `#if DEBUG` Dual-Simulator Watch & iPhone Drivers (`dual-simulator-wind-tunnel-driver`)
- Add `#if DEBUG`-only `RunalystWatch/Debug/WindTunnelWatchDriver.swift` triggered via launch environment variables (`RUNALYST_WIND_TUNNEL_SCENARIO`, `RUNALYST_WIND_TUNNEL_TIME_SCALE` defaulting to `20.0` with `1.0` live-watch through `60.0` support, `RUNALYST_WIND_TUNNEL_SEED`).
- Bypass only the Simulator-broken HealthKit TCC sheet and absent `CMPedometer` hardware, injecting 1 Hz generated physics ticks into the **real** `TelemetryEngine` -> `AdaptivePacingCore` -> `PacingViewModel` -> `WatchContextStore` (`WCSession`) -> Watch UI pipeline, and transmitting a `#if DEBUG` completed workout payload (`WindTunnelCompletedWorkoutDTO`) via `WCSession.transferUserInfo` on finish.
- Add `#if DEBUG`-only `Runalyst/Debug/WindTunnelPhoneDriver.swift` that seeds the scenario's 30-day `RunRecord` history into SwiftData, triggers real `WatchCalibrationBridge` sync, mirrors live `WatchLiveRunSnapshot` updates on `WatchLiveCompanionBannerView`, routes the completed workout DTO through the **real** `HealthKitManager` ingestion math (`FramboiseEngine`, `IntervalSegmenterCore`, `RunClassifierCore`, `ModelManager`, `DrillIntervalEvaluator`), `SessionSynthesisEngine`, and `RunAnalyzerActor` deterministic directives, grades observed outputs against `WindTunnelOracleCore`, and writes `<AppContainer>/Documents/wind_tunnel_report.json`.

### 3. CLI Simulator Orchestrator & Headless Assay Suite (`wind-tunnel-cli-orchestrator`)
- Add `scripts/wind_tunnel.py` supporting `--scenario <id>`, `--suite all`, `--speed <factor>` (default `20`, optional `--speed 1` live-watch mode), `--seed <int>`, `--skip-build`, and `--output-dir`.
- Automate paired simulator discovery/boot, Debug builds/installs, privacy grants (`location`, `motion`), `UserDefaults` configuration, optional `simctl location` outdoor movement, keyframe screenshot + OSLog capture, oracle report retrieval, clean teardown, and `0`/`1` exit codes.
- Add headless `RunalystCore/Tests/RunalystCoreTests/WindTunnelTests.swift` executing all environment scenarios and oracle evaluations in `< 2s` inside `./assay.sh`.

## Capabilities

### New Capabilities
- `virtual-runner-physics-engine`: Deterministic Sans-I/O 4-environment virtual runner physics generator, adversarial trap catalog, and ground-truth oracle evaluator in `RunalystCore`.
- `dual-simulator-wind-tunnel-driver`: `#if DEBUG` Watch and iPhone launch drivers bridging generated telemetry through real `TelemetryEngine`, `WCSession`, `HealthKitManager` ingestion math, `SessionSynthesisEngine`, and `RunAnalyzerActor` without HealthKit TCC blockers.
- `wind-tunnel-cli-orchestrator`: Paired-simulator Python CLI harness (`scripts/wind_tunnel.py`) and fast headless `WindTunnelTests` suite producing keyframe screenshots, OSLogs, and PASS/FAIL oracle reports.

### Modified Capabilities
- None.

## Impact & Air-Gap Assessment

- **RunalystCore (Sans-I/O Core)**: Adds `WindTunnelCore.swift`, `WindTunnelScenariosCore.swift`, and `WindTunnelOracleCore.swift` (each targeted `< 450 LOC`), plus `WindTunnelTests.swift`. Strictly `Foundation`-only: zero `HealthKit`, `SwiftData`, `CoreML`, `SwiftUI`, `OSLog`, `Date()`, or `Calendar.current` calls.
- **RunalystWatch & Runalyst Foundry (`#if DEBUG` Only)**:
  - Adds `RunalystWatch/Debug/WindTunnelWatchDriver.swift` and `Runalyst/Debug/WindTunnelPhoneDriver.swift` (`< 450 LOC` each), registered in `Runalyst.xcodeproj`.
  - Minimal `#if DEBUG` hook points in `RunalystWatchApp.swift`, `TelemetryEngine.swift` (exposing `#if DEBUG` accelerated tick replay helper), `WatchContextStore.swift`, `RunalystApp.swift` / `ContentView.swift`, `WatchCalibrationBridge.swift` (handling `#if DEBUG` `windTunnelCompletedWorkout` `WCSession` transfers), and `HealthKitManager.swift` (factoring bucket-based `extractRunRecord` logic cleanly without changing production behavior).
  - Zero `#if DEBUG` Wind Tunnel code ships in Release binaries (`xcodebuild -configuration Release` verified).
- **Hollow Views**: `WatchLiveCompanionBannerView`, `DashboardView`, `WorkoutsView`, `WatchTrackView`, and `PacingGaugeView` remain strictly read-only Hollow Views with zero simulator hooks or inline domain math.
- **Tooling**: Adds `scripts/wind_tunnel.py`. Verified by `./assay.sh`, `swiftlint --strict`, `swift test`, and paired-simulator smoke runs.
