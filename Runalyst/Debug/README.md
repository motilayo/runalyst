# Runalyst/Debug

`Runalyst/Debug/` owns the `#if DEBUG` iPhone-side Wind Tunnel harness (`WindTunnelPhoneDriver`) for deterministic, end-to-end Watch-to-iPhone closed-loop simulation and grading. It explicitly does **not** compile into Release builds, does **not** own the Wind Tunnel scenario catalog or grading oracle (owned by `WindTunnelScenarioCatalog` and `WindTunnelEvaluator` in [`../../RunalystCore/README.md`](../../RunalystCore/README.md)), and does **not** own UI preview routing (owned by `ContentView.swift` and `Views/PreviewRouterView.swift`).

> Parent layer overview: [`../README.md`](../README.md) · Reference Core (Oracle & Catalog): [`../../RunalystCore/README.md`](../../RunalystCore/README.md) · WatchConnectivity bridge: [`../Services/README.md`](../Services/README.md) · HealthKit extraction: [`../Managers/README.md`](../Managers/README.md)

## Architecture & Data Flow

```text
Launch Env / UserDefaults ("RUNALYST_WIND_TUNNEL_SCENARIO")
        |
        v  (ContentView .task when WindTunnelPhoneDriver.isActive)
WindTunnelPhoneDriver.bootstrapIfNeeded(modelContext:)
  |-- Seeds WindTunnelScenario.historySeedSpecs into SwiftData
  |-- Evaluates SessionSynthesisEngine.evaluateDailyState
  |-- Publishes WatchPacingContext (forceTransfer: true) ---> WatchCalibrationBridge ---> RunalystWatch
        ^                                                                                      |
        |  WCSession: watchLiveSnapshot + windTunnelCompletedWorkout (WindTunnelCompletedWorkoutDTO)
        +--------------------------------------------------------------------------------------+
        |
        v
handleCompletedWorkoutData(_:)
  |-- HealthKitManager.shared.extractRunRecord(fromPrebuiltBuckets:...) + FramboiseEngine
  |-- RunAnalyzerActor.deterministicPromptContexts (iOS 26+)
  |-- WindTunnelEvaluator.evaluate(...) ---> Documents/wind_tunnel_report.json
```

## Module / File Map

| File | Key Types & Entry Points | Responsibility |
| :--- | :--- | :--- |
| [`WindTunnelPhoneDriver.swift`](WindTunnelPhoneDriver.swift) | `WindTunnelPhoneDriver` (`shared`, `isActive`, `bootstrapIfNeeded(modelContext:)`, `recordLiveSnapshot(_:)`, `handleCompletedWorkoutData(_:)`) | `#if DEBUG` `@MainActor` closed-loop test driver that seeds scenario history, captures live `WCSession` snapshots, ingests virtual workouts via `HealthKitManager`/`RunAnalyzerActor`, and writes `Documents/wind_tunnel_report.json`. |

## Key Invariants & Contracts

- **Strict `#if DEBUG` Isolation**: The entire file is compiled only under `#if DEBUG`. All hooks in [`../ContentView.swift`](../ContentView.swift), [`../Services/WatchCalibrationBridge.swift`](../Services/WatchCalibrationBridge.swift), and [`../Services/LiveActivityManager.swift`](../Services/LiveActivityManager.swift) are similarly guarded with `#if DEBUG`.
- **Wind Tunnel Launch Configuration**: `WindTunnelPhoneDriver` resolves keys from `ProcessInfo.processInfo.environment` first, then `UserDefaults.standard`:
  - `RUNALYST_WIND_TUNNEL_SCENARIO` / `windTunnelScenario`: Activates the driver (`isActive == true`) and selects the `WindTunnelScenarioCatalog` scenario ID. When active, `ContentView` skips real HealthKit sync/observer startup and `LiveActivityManager` suppresses one-tap start notifications.
  - `RUNALYST_WIND_TUNNEL_TIME_SCALE` / `windTunnelTimeScale`: Simulation speed multiplier clamped to `1.0...60.0` (default `20.0`).
  - `RUNALYST_WIND_TUNNEL_SEED` / `windTunnelSeed`: Deterministic RNG seed (default `42`).
- **Companion UI Preview & Seeding Launch Arguments (Outside `Runalyst/Debug/`)**: Other launch variables observed in the app target include `RUNALYST_PREVIEW_SCREEN` and `RUNALYST_FORCE_SEED` (checked in `ContentView.swift`, routed by `Views/PreviewRouterView.swift`; `"AUTO_TOUR"` also handled in `DashboardView.swift` / `RunDetailView.swift`), `RUNALYST_PREVIEW_SCROLL` (`Views/RunDetailView.swift`), and `RUNALYST_EXPAND_FIRST_REP` (`Views/DrillExecutionScorecard.swift`).
- **Stale-Snapshot & Duplicate-Run Guards**:
  - `bootstrapIfNeeded` deletes prior `Documents/wind_tunnel_report.json`, clears `WatchCalibrationBridge` persisted context, deletes existing `RunRecord` rows before seeding `historySeedSpecs`, and records `bootstrapWallStart`.
  - `recordLiveSnapshot` ignores snapshots with `updatedAtEpochSeconds < bootstrapWallStart`; `handleCompletedWorkoutData` ignores mismatched `scenarioId`, pre-bootstrap `startDateEpoch`, and duplicate `"\(scenarioId)_\(seed)"` completions.
- **Production Ingestion Parity**: Completed virtual workouts (`WindTunnelCompletedWorkoutDTO`) run through the real `HealthKitManager.shared.extractRunRecord(fromPrebuiltBuckets:...)` pipeline with `FramboiseEngine` and `RunAnalyzerActor` (under `if #available(iOS 26.0, *)`) before `WindTunnelEvaluator.evaluate` writes `Documents/wind_tunnel_report.json`.

## Verification & Gotchas

Verify Debug build compilation and run `RunalystCore` Wind Tunnel oracle tests:

```bash
swift test --package-path RunalystCore --quiet
DEVICE_NAME=$(xcrun simctl list devices available | grep -m 1 "iPhone" | sed -E 's/^[[:space:]]+//; s/ \([A-F0-9-]+\).*//')
xcodebuild -project Runalyst.xcodeproj -scheme Runalyst -destination "platform=iOS Simulator,name=$DEVICE_NAME" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build
```

Gotchas:
- **Destructive History Purge on Bootstrap**: Launching with `RUNALYST_WIND_TUNNEL_SCENARIO` (or `windTunnelScenario` in `UserDefaults`) deletes all existing `RunRecord` entries in the active `ModelContext` and overwrites `UserDefaults.standard` profile keys (`hasCompletedOnboarding`, `useMetricSystem`, `runnerAge`, `userHeightCm`, `trainingGoal`, `preferredWorkoutIsIndoor`). Never leave these keys set in interactive Simulator testing unless running Wind Tunnel scenarios.
- **No Release Leakage**: Never reference `WindTunnelPhoneDriver` outside `#if DEBUG` blocks, or Release archive builds will fail to compile.
