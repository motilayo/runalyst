## ADDED Requirements

### Requirement: Zero-Touch Dual-Simulator Launch Driver (`#if DEBUG`)
Under `#if DEBUG` builds only, `RunalystWatch` (`WindTunnelWatchDriver`) and `Runalyst` (`WindTunnelPhoneDriver`) SHALL detect launch configuration (`RUNALYST_WIND_TUNNEL_SCENARIO`, `RUNALYST_WIND_TUNNEL_TIME_SCALE`, `RUNALYST_WIND_TUNNEL_SEED`) and bootstrap a complete end-to-end virtual workout without requiring macOS Accessibility GUI clicks or HealthKit TCC authorization sheets.

#### Scenario: Accelerated dual-simulator run completes in ~20x real time
- **GIVEN** `RUNALYST_WIND_TUNNEL_SCENARIO="treadmill_pk97"` and `RUNALYST_WIND_TUNNEL_TIME_SCALE="20.0"` are passed at launch
- **WHEN** `Runalyst` and `RunalystWatch` boot on paired iPhone and Apple Watch Simulators
- **THEN** `WindTunnelPhoneDriver` SHALL seed the scenario's 30-day `RunRecord` history into SwiftData and trigger `WatchCalibrationBridge` `WCSession` sync
- **AND** `WindTunnelWatchDriver` SHALL wait for synced `WatchPacingContext` (up to timeout), start `TelemetryEngine` with the scenario's generated `SessionPlan` / `PacingSessionIntent`, inject 1 Hz `TelemetryTick` inputs at `50 ms` per simulated second (`20x`), drive real `AdaptivePacingCore` + `PacingViewModel` + `WatchContextStore` `WCSession` snapshots, and complete a 45-minute scenario in ~2.25 minutes.

#### Scenario: Optional 1x real-time live-watch inspection mode
- **WHEN** `RUNALYST_WIND_TUNNEL_TIME_SCALE="1.0"` is provided
- **THEN** `WindTunnelWatchDriver` SHALL inject 1 Hz physics ticks at `1000 ms` intervals so a human developer can visually observe live Watch gauge, track, voice cues, and iPhone companion updates in real time.

#### Scenario: Fresh-install launch bypasses blocking HealthKit and notification sheets only in Wind Tunnel mode
- **GIVEN** a clean/freshly installed simulator container with no prior HealthKit or notification authorization
- **WHEN** `RUNALYST_WIND_TUNNEL_SCENARIO` is non-empty under `#if DEBUG`, alongside onboarding defaults (`hasCompletedOnboarding = true`, `hasCompletedOnboardingAssessment = true`)
- **THEN** Watch (`RunalystWatch/Views/StartRunView.swift`) SHALL skip `workoutManager.requestAuthorizationIfNeeded()` and iPhone (`Runalyst/Views/DashboardView.swift`, `Runalyst/Services/LiveActivityManager.swift`) SHALL skip `HealthKitManager.shared.requestAuthorizationIfNeeded()` and notification `UNUserNotificationCenter.requestAuthorization(...)` so zero blocking system permission sheets appear
- **AND** on any normal fresh install (when `RUNALYST_WIND_TUNNEL_SCENARIO` is unset or in Release builds), all production HealthKit and notification permission prompts SHALL execute untouched.

### Requirement: Real Post-Run Ingestion & Oracle Report Export (`#if DEBUG`)
Upon virtual run completion, `WindTunnelWatchDriver` SHALL transfer the generated `TelemetryBucket` sequence and `.segment` boundary metadata via real `WCSession` (`WindTunnelCompletedWorkoutDTO`) to `WindTunnelPhoneDriver`, which SHALL execute Runalyst's genuine post-run analysis pipeline and export a deterministic JSON report.

#### Scenario: Completed virtual workout traverses real Watch -> Phone ingestion pipeline
- **WHEN** `WindTunnelWatchDriver` finishes emitting all scenario ticks and emits `.completed` `WatchLiveRunSnapshot` + `WatchRunDebrief`
- **THEN** `WindTunnelWatchDriver` SHALL transmit `WindTunnelCompletedWorkoutDTO` via `WCSession.transferUserInfo`
- **AND** `WindTunnelPhoneDriver` SHALL ingest the payload through `HealthKitManager`'s bucket extraction math (`FramboiseEngine`, `IntervalSegmenterCore`, `RunClassifierCore`, `ModelManager`, `DrillIntervalEvaluator`), run `SessionSynthesisEngine` and `RunAnalyzerActor` deterministic prompt context assembly, evaluate `WindTunnelEvaluator.evaluate(observed:oracle:)`, and write the resulting `WindTunnelReport` to `<AppContainer>/Documents/wind_tunnel_report.json`.

### Requirement: Release Build Isolation and Production Non-Interference
All Wind Tunnel drivers, DTO hooks, and synthetic tick entrypoints MUST compile exclusively under `#if DEBUG` and MUST have zero runtime side effects when `RUNALYST_WIND_TUNNEL_SCENARIO` is absent.

#### Scenario: Release build excludes all Wind Tunnel driver symbols
- **WHEN** the project builds with `-configuration Release` or launches in `Debug` without `RUNALYST_WIND_TUNNEL_SCENARIO`
- **THEN** zero Wind Tunnel drivers activate, production `WorkoutManager` / `HealthKitManager` / `MotionStreamService` paths execute unmodified, and Release binaries contain no Wind Tunnel driver symbols.
