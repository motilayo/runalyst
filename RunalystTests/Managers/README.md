# RunalystTests/Managers

`RunalystTests/Managers/` owns `XCTest` integration tests for iOS infrastructure managers and companion services: `HealthKitManager`, `HealthKitSeeder`, `WatchCalibrationBridge`, and `CompanionVoiceRelay`. It explicitly does **not** own pure `RunalystCore` calibration/state math ([`../../RunalystCore/Tests/RunalystCoreTests/README.md`](../../RunalystCore/Tests/RunalystCoreTests/README.md)) or `RunalystWatch` runtime telemetry loops.

## Architecture & Data Flow

```text
MockHealthStore / HKWorkout Stubs        MockAudioSession / MockSpeechSynthesizer
        |                                                |
        v                                                v
HealthKitManager (@MainActor)            CompanionVoiceRelay (@MainActor)
  |-- Auth & background delivery           |-- Headphone route check -> duck -> speak -> unduck
  |-- Extract/refresh -> SwiftData         |-- 3x 150ms retry backoff on .isBusy
  |-- HealthKitSeeder -> 38-run store
        |
        +--> WatchCalibrationBridge (@MainActor, WCSession + startWatchAppHandler)
               |-- SessionPlan + WatchPacingContext + stale/zombie snapshot guards
```

- Parent test suite overview: [`../README.md`](../README.md)
- Test doubles: [`../Mocks/README.md`](../Mocks/README.md)
- Foundry targets under test: [`../../Runalyst/Managers/README.md`](../../Runalyst/Managers/README.md), [`../../Runalyst/Services/README.md`](../../Runalyst/Services/README.md), [`../../Runalyst/Utilities/README.md`](../../Runalyst/Utilities/README.md), [`../../Runalyst/CoachingEngine/README.md`](../../Runalyst/CoachingEngine/README.md)
- App Foundry overview: [`../../Runalyst/README.md`](../../Runalyst/README.md)
- Layer 1 Core Crucible tests: [`../../RunalystCore/Tests/RunalystCoreTests/README.md`](../../RunalystCore/Tests/RunalystCoreTests/README.md)

## Module / File Map

4 `XCTestCase` files totaling 46 tests:

| File | Tested Foundry Module(s) | Framework | Key Test Scenarios |
| :--- | :--- | :--- | :--- |
| [`CompanionVoiceRelayTests.swift`](CompanionVoiceRelayTests.swift) | `Runalyst/Services/CompanionVoiceRelay.swift` (`CompanionVoiceRelay`, `AudioSessionControlling`, `SpeechSynthesizing`, `AudioRoutePortInfo`) | `XCTest` (`CompanionVoiceRelayTests`, 8 tests) | Verifies headphone-only audio session activation, route-before-category order, unducking despite transient `isSpeaking`, overlapping-utterance refcounting, 3x 150ms `.isBusy` deactivation retry backoff, and retry cancellation on new cues. |
| [`HealthKitManagerSeedingTests.swift`](HealthKitManagerSeedingTests.swift) | `Runalyst/Utilities/HealthKitSeeder.swift` (`HealthKitSeeder`, `MockRunProfile`) | `XCTest` (`HealthKitManagerSeedingTests`, 5 tests) | Verifies 38-run in-memory SwiftData seeding across >= 80 days, upward cadence / downward vertical-oscillation progression, all 6 V2 drill archetypes, 15s chunk biomechanics bounds, interval work/rest/pause physics, and progression acceleration. |
| [`HealthKitManagerTests.swift`](HealthKitManagerTests.swift) | `Runalyst/Managers/HealthKitManager.swift`, `Runalyst/CoachingEngine/RunAnalyzerActor.swift` | `XCTest` (`HealthKitManagerTests`, 15 tests) | Tests authorization/background delivery via `MockHealthStore`, `refreshWorkoutMetrics` preserving `TrainingCorrection`, `userLinkedDrill`, and `primerSegmentEndOffsetSeconds`, 48h walking distance queries, PK97 `.segment` `HKWorkoutEvent` ingestion (`drillTarget:152-158`), and sensorless indoor GCT/oscillation omission in `RunAnalyzerActor` (`iOS 26.0+`). |
| [`WatchCalibrationBridgeTests.swift`](WatchCalibrationBridgeTests.swift) | `Runalyst/Services/WatchCalibrationBridge.swift`, `Runalyst/Engine/DailyTrainingStateStore.swift` | `XCTest` (`WatchCalibrationBridgeTests`, 18 tests) | Tests `publishDrillIntent` -> `launchWatchWorkout` context preservation, legacy WorkoutKit once-only purge, `WCSession` `requestContextSync` replies, stale snapshot rejection, completed-debrief zombie suppression, unified `SessionPlan` publishing, `MacroProfile` cold-wake hydration, and subjective fatigue propagation. |

## Key Invariants & Contracts

- **Refresh Override Preservation**: `HealthKitManager.refreshWorkoutMetrics(for:in:)` must update scalar metrics and `RunRecord.workingAvg*` while strictly preserving manual `TrainingCorrection` labels, `"userLinkedDrill"` tags, and ingestion-time `primerSegmentEndOffsetSeconds`.
- **Single-Run Audio Route & Retry Discipline**: `CompanionVoiceRelay` checks connected headphone `outputPorts` *before* calling `setCategory`/`setActive(true)`, keeps audio ducked across overlapping cues, and caps `.isBusy` deactivation retries at 3 sleeps (`150ms` each).
- **Zombie Debrief & Stale Snapshot Rejection**: `WatchCalibrationBridge` persists `"lastDismissedWatchSnapshotEpoch"` in `UserDefaults.standard` so redelivered completed snapshots cannot resurrect dismissed debriefs, while newer epochs supersede it.
- **Closure & Suite Isolation**: `WatchCalibrationBridgeTests` uses isolated `UserDefaults(suiteName:)` suites for cold-wake/purge tests and restores `startWatchAppHandler` + `DailyTrainingStateStore.shared.invalidate()` in `defer` blocks because `WatchCalibrationBridge.shared` is a `@MainActor` singleton.

## Verification & Gotchas

```bash
DEVICE_NAME=$(xcrun simctl list devices available | grep -m 1 "iPhone" | sed -E 's/^[[:space:]]+//; s/ \([A-F0-9-]+\).*//')
xcodebuild -project Runalyst.xcodeproj -scheme Runalyst -destination "platform=iOS Simulator,name=$DEVICE_NAME" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO \
  -only-testing:RunalystTests/CompanionVoiceRelayTests \
  -only-testing:RunalystTests/HealthKitManagerSeedingTests \
  -only-testing:RunalystTests/HealthKitManagerTests \
  -only-testing:RunalystTests/WatchCalibrationBridgeTests test
swiftlint --strict RunalystTests/Managers
```

- **Gotcha — Cross-Directory Placement**: `WatchCalibrationBridge` and `CompanionVoiceRelay` live in `Runalyst/Services/`, and `HealthKitSeeder` lives in `Runalyst/Utilities/`, even though their tests are grouped here under `RunalystTests/Managers/`.
- **Gotcha — `iOS 26.0` Availability Guard**: `testRunAnalyzerActor_SensorlessIndoorRunOmitsGCTAndSyntheticOscillation` in `HealthKitManagerTests.swift` is gated with `if #available(iOS 26.0, *)` and silently no-ops on older simulators.
