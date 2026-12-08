# RunalystTests

`RunalystTests` is the Layer 3C iOS Foundry `XCTest` target (`@testable import Runalyst`) validating Apple-framework adapters, SwiftData schema persistence, HealthKit ingestion/refresh, Watch connectivity bridging, AI coaching tool schemas, and UI/readout contracts. It explicitly does **not** own pure platform-independent sports-science unit tests, which live in [`../RunalystCore/Tests/RunalystCoreTests/README.md`](../RunalystCore/Tests/RunalystCoreTests/README.md).

## Architecture & Data Flow

```text
+-----------------------------------------------------------------------+
| Layer 1: RunalystCoreTests (../RunalystCore/Tests/RunalystCoreTests/) |
|   Swift Testing (33 @Suite / 346 @Test) | macOS native | ~0.22s       |
|   `swift test --package-path RunalystCore --quiet`                    |
|   Pure math, Air-Gap physics, WindTunnel, zero Apple frameworks       |
+-----------------------------------------------------------------------+
                                   |
                      Differential Parity & Adapters
                                   v
+-----------------------------------------------------------------------+
| Layer 3C: RunalystTests (iOS Simulator XCTest Target)                 |
|   XCTest (30 XCTestCase / 366 test methods + 5 helper/mock files)     |
|   `xcodebuild ... -scheme Runalyst -destination "iOS Simulator" test` |
|                                                                       |
|   Engine/ (24)  Managers/ (4)  Mocks/ (1)  Models/ (4)  Utilities/ (1) Workouts/ (1)
+-----------------------------------------------------------------------+
                                   |
                                   v
            Runalyst iOS Foundry App (../Runalyst/README.md)
```

- App Foundry layer under test: [`../Runalyst/README.md`](../Runalyst/README.md)
- Layer 1 Pure Core Crucible tests: [`../RunalystCore/Tests/RunalystCoreTests/README.md`](../RunalystCore/Tests/RunalystCoreTests/README.md)
- Child test subdirectories: [`Engine/README.md`](Engine/README.md) · [`Managers/README.md`](Managers/README.md) · [`Mocks/README.md`](Mocks/README.md) · [`Models/README.md`](Models/README.md) · [`Utilities/README.md`](Utilities/README.md) · [`Workouts/README.md`](Workouts/README.md)

## Module / File Map

`RunalystTests/` contains **0** top-level `.swift` files and **35** `.swift` files across 6 subdirectories (30 `XCTestCase` classes with 366 test methods, plus 5 fixture/mock helper files; 0 Swift Testing `@Suite`/`@Test` usages):

| Subdirectory | Files | Tested Foundry Layer(s) | Framework | Summary & Child README |
| :--- | :--- | :--- | :--- | :--- |
| [`Engine/`](Engine/README.md) | 24 (20 suites, 4 fixtures/helpers) | `../Runalyst/Engine/`, `../Runalyst/CoachingEngine/`, `../Runalyst/LiveCoach/`, `../Runalyst/Models/`, `../Runalyst/Views/` | `XCTest` (282 tests) | Telemetry veracity, CoreML/Framboise parity (`ContinuousMillAssayTests`), drill recognition/scoring, readiness, `SessionSynthesisEngine`, `TrainingCalendar`, `WorkoutSnapshotEngine`, cross-surface idempotency, and AI tool/asset schemas. |
| [`Managers/`](Managers/README.md) | 4 | `../Runalyst/Managers/`, `../Runalyst/Services/`, `../Runalyst/Utilities/`, `../Runalyst/CoachingEngine/` | `XCTest` (46 tests) | `HealthKitManager` auth/refresh/tag preservation, `HealthKitSeeder` 38-run physics, `WatchCalibrationBridge` `SessionPlan` & zombie-debrief guards, and `CompanionVoiceRelay` audio-route/retry state. |
| [`Mocks/`](Mocks/README.md) | 1 | `../Runalyst/Managers/HealthKitManager.swift` (`HKHealthStoreProtocol`) | Test Double (Helper) | `MockHealthStore` protocol stub for authorization, background delivery, and query-call recording without live HealthKit. |
| [`Models/`](Models/README.md) | 4 | `../Runalyst/Models/`, `../Runalyst/Engine/`, `../Runalyst/LiveCoach/`, `../Runalyst/Views/` | `XCTest` (17 tests) | `RunRecord` / `CoachingInsight` / `DrillRecommendation` / `TrainingCorrection` models, `RunalystSchemaV1` SQLite reopen migration, `DrillTemplate`, and `DrillPrescriptionDTO` Codable/haptic rules. |
| [`Utilities/`](Utilities/README.md) | 1 | `../Runalyst/Utilities/PaceFormatter.swift` | `XCTest` (2 tests) | Metric (`/km`) and imperial (`/mi`, `1.609344`) pace formatting backed by `UserDefaults.standard`. |
| [`Workouts/`](Workouts/README.md) | 1 | `../Runalyst/Models/DrillReadout.swift`, `../Runalyst/Engine/PreRunDrill.swift`, `../Runalyst/Views/` | `XCTest` (19 tests) | `DrillReadout` phase timelines, readiness duration scaling (`7 min`, `12m 30s`, `11 min`), indoor 12s ramp/easy-jog switching, and `UpcomingScheduleCardView` parsing. |

## Key Invariants & Contracts

- **100% `XCTest` vs. Core 100% Swift Testing**: All 30 suites in `RunalystTests` use `import XCTest` (`XCTestCase`, `XCTAssert*`, `async throws`, `@MainActor`), whereas `RunalystCoreTests` uses 100% `import Testing` (`@Suite`, `@Test`, `#expect`). Keep pure biomechanical math tests in `RunalystCoreTests` (~0.22s headless) and reserve `RunalystTests` for SwiftData, HealthKit, `WatchConnectivity`, `AVFoundation`, `FoundationModels`, `WorkoutKit`, and cross-layer parity.
- **In-Memory SwiftData & Singleton Hygiene**: Persistence tests construct isolated `ModelConfiguration(isStoredInMemoryOnly: true)` containers (except `RunRecordModelAndSchemaTests.testPersistentStoreReopenWithMigrationPlan`, which uses a cleaned temp SQLite URL). Tests touching singletons (`DailyTrainingStateStore.shared`, `WorkoutSnapshotEngine.shared`, `WatchCalibrationBridge.shared`) or `UserDefaults.standard` must invalidate/restore state in `defer` or `tearDown()`.
- **Air-Gap Differential Proof**: `Engine/ContinuousMillAssayTests.swift` is the formal cross-boundary contract verifying that Foundry `FramboiseEngine` + SwiftData `RunRecord` matches `RunalystCore` bit-for-bit under chaotic noise and edge-case mutations.
- **No-Hardware Simulator Isolation**: HealthKit, `AVAudioSession`/`AVSpeechSynthesizer`, and `HKHealthStore.startWatchApp` are injected via protocols or closure hooks (`MockHealthStore`, private `MockAudioSession`/`MockSpeechSynthesizer`, `WatchCalibrationBridge.startWatchAppHandler`, `HealthKitManager.workoutFetcher`), while `LiveCoachEngine` skips `AVAudioEngine` initialization when `XCTestCase` is present.

## Verification & Gotchas

Run the full iOS Foundry test suite (matching `.github/workflows/ci.yml`):

```bash
DEVICE_NAME=$(xcrun simctl list devices available | grep -m 1 "iPhone" | sed -E 's/^[[:space:]]+//; s/ \([A-F0-9-]+\).*//')
xcodebuild \
  -project Runalyst.xcodeproj \
  -scheme Runalyst \
  -destination "platform=iOS Simulator,name=$DEVICE_NAME" \
  -enableCodeCoverage YES \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  build test
```

Run strict SwiftLint (CI includes `RunalystTests` via `.swiftlint.yml`, whereas `./assay.sh` only lints `RunalystCore/Sources` and `RunalystWatch`):

```bash
swiftlint --strict RunalystTests
```

- **Gotcha — Requires iOS 26 SDK & Simulator Boot**: Unlike `swift test --package-path RunalystCore --quiet` (~0.22s), `RunalystTests` requires booting an iOS Simulator and compiling against iOS 26 (`FoundationModels` imports in `CoachingEngineDataTests.swift` and `DynamicAssetGroundingTests.swift`).
- **Gotcha — Placement Mismatches**: Several tests are grouped by domain rather than exact source folder (`Managers/` tests `Services/WatchCalibrationBridge.swift`, `Services/CompanionVoiceRelay.swift`, and `Utilities/HealthKitSeeder.swift`; `Engine/` tests `CoachingEngine/`, `LiveCoach/`, `Models/`, and `Views/` helpers; `Models/` tests `OnboardingView` and `AboutRunalystView`).
- **Gotcha — Shared `UserDefaults.standard` Mutation**: Running tests in parallel or interrupting a test that mutates `"useMetricSystem"`, `"trainingGoal"`, `"preferredWorkoutIsIndoor"`, or `"lastDismissedWatchSnapshotEpoch"` can affect subsequent tests if `defer`/`tearDown()` cleanup is bypassed.
