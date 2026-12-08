# RunalystWatch/Debug

`RunalystWatch/Debug/` owns the `#if DEBUG` watchOS Wind Tunnel simulator driver that exercises the real Watch pacing, Live Activity streaming, and companion workout-transfer pipeline without physical GPS/HR/motion hardware. It explicitly does **not** own deterministic physics generation (`WindTunnelPhysicsEngine` and `WindTunnelScenarioCatalog` live in [`../../RunalystCore/README.md`](../../RunalystCore/README.md)) or iOS-side completed-workout ingestion (`WindTunnelPhoneDriver` in `Runalyst/Debug/`, bridged via [`../../Runalyst/Services/README.md`](../../Runalyst/Services/README.md)).

> Parent watchOS target: [`../README.md`](../README.md) · Watch UI views: [`../Views/README.md`](../Views/README.md) · Reference Core: [`../../RunalystCore/README.md`](../../RunalystCore/README.md) · iOS companion transport: [`../../Runalyst/Services/README.md`](../../Runalyst/Services/README.md)

## Architecture & Data Flow

```text
RunalystWatchApp .task (#if DEBUG)
        |
        v
WindTunnelWatchDriver.shared.startIfNeeded()
  |-- 1. Read env/UserDefaults (scenario, timeScale 1..60x, seed)
  |-- 2. WatchContextStore.clearCachedContextForWindTunnel()
  |-- 3. Poll awaitPhoneContext(...) up to 12.0s (or buildFallbackSessionPlan)
  |-- 4. WindTunnelPhysicsEngine.generate(scenario, startDate, seed) [RunalystCore]
  |
  v
1 Hz Replay Loop (paced by 1s / timeScale)
  |-- TelemetryEngine.ingestWindTunnelTick(...) -> AdaptivePacingCore -> PacingViewModel.shared
  |-- WatchContextStore.publishLiveSnapshot(..., forceImmediate: true) -> iPhone LiveActivityManager
  |
  v
Completion & Companion Ingestion Handoff
  |-- Finalize WatchRunDebrief, LiveTrackSnapshot, LiveTrajectorySummary
  |-- WatchContextStore.markCompletedToday(...) + completed WatchLiveRunSnapshot
  |-- WatchContextStore.transferWindTunnelCompletedWorkout(WindTunnelCompletedWorkoutDTO)
        -> WCSession (updateApplicationContext + transferUserInfo + 30x sendMessage ack loop)
        -> iPhone WatchCalibrationBridge -> WindTunnelPhoneDriver
```

## Module / File Map

| File | Key Types & Entry Points | Responsibility |
| :--- | :--- | :--- |
| [`WindTunnelWatchDriver.swift`](WindTunnelWatchDriver.swift) | `WindTunnelWatchDriver` (`shared`, `isActive`, `startIfNeeded()`) | `#if DEBUG` `@MainActor` orchestrator feeding deterministic `WindTunnelPhysicsEngine` ticks into `TelemetryEngine`, streaming `WatchLiveRunSnapshot` updates, and transferring `WindTunnelCompletedWorkoutDTO` to iPhone. |

## Key Invariants & Contracts

- **Compile-Time `#if DEBUG` Isolation**: Both `WindTunnelWatchDriver` and its `TelemetryEngine` (`ingestWindTunnelTick`, `currentAdaptiveLocation`) and `WatchContextStore` (`clearCachedContextForWindTunnel`, `transferWindTunnelCompletedWorkout`) support hooks are wrapped in `#if DEBUG`, ensuring zero test-harness code ships in Release watchOS builds.
- **Configuration Discovery & Clamping**:
  - `WindTunnelWatchDriver.configValue` checks `ProcessInfo.processInfo.environment` first, then `UserDefaults.standard` (`RUNALYST_WIND_TUNNEL_SCENARIO` / `windTunnelScenario`, `RUNALYST_WIND_TUNNEL_TIME_SCALE` / `windTunnelTimeScale` default `"20.0"`, `RUNALYST_WIND_TUNNEL_SEED` / `windTunnelSeed` default `"42"`).
  - `timeScale` is clamped to `1.0...60.0`; audio/tactile feedback is suppressed when `timeScale > 1.5` (`suppressAudioFeedback: true`).
- **Context Reset & iPhone Handshake**: Before starting a scenario, `clearCachedContextForWindTunnel()` wipes persisted Watch context, local completion markers, and `WCSession.default.applicationContext`, then polls `requestLatestContextIfNeeded()` at 250ms intervals for up to `12.0s` until iPhone provides a non-fallback profile matching `scenario.environment.isIndoor` (and containing a `.primer` segment when required by the scenario).
- **Real Core & Wire Fidelity**: Ticks traverse `TelemetryEngine.ingestWindTunnelTick` -> `TelemetryEngine.processTick` -> `AdaptivePacingCore.ingest` -> `PacingDisplayState.makeLiveSnapshot` -> `WatchContextStore.publishLiveSnapshot`. Live snapshots broadcast on state/segment changes, emitted events, `sec == 0`, every `>= 30` simulated seconds, and workout completion.
- **Reliable End-of-Run DTO Delivery**: `WindTunnelCompletedWorkoutDTO` is simultaneously staged in `applicationContext`, queued via `transferUserInfo`, and retried via `sendMessage` up to 30 times at 500ms intervals until iPhone returns `["windTunnelAck": true]`.

## Verification & Gotchas

Verify strict lint and Watch target compilation (the `Debug` harness compiles in `Debug` simulator builds and is stripped in `Release`):

```bash
swiftlint --strict RunalystWatch
WATCH_SIM=$(xcrun simctl list devices available | grep -m 1 "Apple Watch" | sed -E 's/^[[:space:]]+//; s/ \([A-F0-9-]+\).*//')
xcodebuild -project Runalyst.xcodeproj -scheme RunalystWatch -configuration Debug -destination "platform=watchOS Simulator,name=$WATCH_SIM" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build
```

Gotchas:
- **HealthKit Prompt Suppression**: When `WindTunnelWatchDriver.isActive` is `true`, [`../Views/StartRunView.swift`](../Views/StartRunView.swift) skips `requestAuthorizationIfNeeded()` so simulator runs never block on system HealthKit authorization sheets.
- **Context Race with iPhone**: If iPhone has not yet seeded the scenario context within 12.0s, `WindTunnelWatchDriver` builds a local fallback `SessionPlan` (`buildFallbackSessionPlan(from:)`) so the Watch simulation still runs deterministically, though iPhone-side `WindTunnelPhoneDriver` must still be active to ingest the final `WindTunnelCompletedWorkoutDTO`.
- **Single-Start Guard**: `hasStarted` ensures `startIfNeeded()` executes at most once per Watch app launch even if SwiftUI re-evaluates `.task`.
