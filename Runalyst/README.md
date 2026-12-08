# Runalyst

`Runalyst/` is Layer 2 ("The Foundry")—the iOS/iPadOS application target owning SwiftData persistence, HealthKit ingestion, WatchConnectivity transport, Live Activities, AppIntents, `FoundationModels` AI routing, and "Sweaty Hands" SwiftUI presentation. It explicitly does **not** own pure sports-science equations, biomechanical thresholds, interval segmentation algorithms, or deterministic readiness/zone formulas (all delegated to Layer 1 [`../RunalystCore/README.md`](../RunalystCore/README.md)), nor does it own watchOS workout runtime execution (`RunalystWatch/`) or WidgetKit Live Activity rendering (`RunalystWidgets/`).

## Architecture & Data Flow

```text
HealthKit / WatchConnectivity (RunalystWatch)
  |  (HKWorkout, 15s buckets, VO2 Max, live snapshots, voice cues)
  v
Managers & Services
  |-- HealthKitManager (authorization, HKObserverQuery, bucket extraction)
  |-- WatchCalibrationBridge + LiveActivityManager + CompanionVoiceRelay
  v
SwiftData Models & Engine (ContentView.syncData() -> batch commit / 25 runs)
  |-- RunRecord, CoachingInsight, DrillRecommendation, TrainingCorrection
  |-- FramboiseEngine, ModelManager, SessionSynthesisEngine, DailyTrainingStateStore
  |
  +---------------------> RunalystCore (Layer 1 Pure Math) <--------------------+
  |                       [../RunalystCore/README.md]                           |
  |                       (Sendable structs, zero I/O, zero Date())             |
  v                                                                             |
CoachingEngine & Hollow Views                                                   |
  |-- RunAnalyzerActor (@ModelActor) -> CoachingEngine (iOS 26 FoundationModels)|
  |-- AnalystChatTools (5 orthogonal Tool endpoints)                            |
  |-- ContentView TabView (Dashboard | Workouts | Analysis | Settings) ---------+
```

- Layer 1 Reference Core: [`../RunalystCore/README.md`](../RunalystCore/README.md)
- Repository Assay Gate: [`../assay.sh`](../assay.sh)

## Module / File Map

### Top-Level Entry Points & Target Resources (`Runalyst/`)

| File / Resource | Key Types / Purpose | Responsibility |
| :--- | :--- | :--- |
| [`RunalystApp.swift`](RunalystApp.swift) | `RunalystApp` (`@main`) | Initializes `WatchCalibrationBridge.shared` and `LiveActivityManager.shared`, configures SwiftData `ModelContainer` with `RunalystSchemaV1` and `RunalystMigrationPlan` (with store recovery fallback), and executes one-time legacy `WorkoutScheduler` cleanup. |
| [`ContentView.swift`](ContentView.swift) | `ContentView` | Root view hosting `OnboardingView` or the 4-tab `TabView` (`DashboardView`, `WorkoutsView`, `AnalysisDashboardView`, `SettingsView`), `PreviewRouterView` / `WindTunnelPhoneDriver` routing, and the centralized `syncData(force:)` ingestion pipeline. |
| [`PersonalizedRunClassifier.mlmodel`](PersonalizedRunClassifier.mlmodel) | CoreML model | On-device updatable run classification model loaded by `Engine/ModelManager.swift`. |
| [`Info.plist`](Info.plist) | App bundle metadata | Declares HealthKit usage descriptions, `audio` background mode (for `LiveCoach`/`CompanionVoiceRelay`), `NSSupportsLiveActivities`, and supported orientations. |
| [`Runalyst.entitlements`](Runalyst.entitlements) | Target entitlements | Enables `com.apple.developer.healthkit` and `com.apple.developer.healthkit.background-delivery`. |
| [`PrivacyInfo.xcprivacy`](PrivacyInfo.xcprivacy) | Privacy manifest | Apple privacy nutrition/required-reason API manifest for the iOS target. |
| `Assets.xcassets/` | Asset catalog | App icons, accent colors, and visual assets for the iOS/iPadOS target. |

### Subsystem Directory Map (11 Child Modules)

| Directory | Subsystem Layer | Scope & Key Components | README |
| :--- | :--- | :--- | :--- |
| `Models/` | Layer 2A Persistence & Adapters | SwiftData `@Model` entities (`RunRecord`, `CoachingInsight`, `DrillRecommendation`, `TrainingCorrection`), `RunalystSchemaV1` / `RunalystMigrationPlan`, `Sendable` DTOs, and hollow schedule/readout/profile adapters. | [`Models/README.md`](Models/README.md) |
| `Engine/` | Layer 2A Orchestration | `FramboiseEngine`, `ModelManager`, `SessionSynthesisEngine`, `DailyTrainingStateStore`, `WorkoutSnapshotEngine`, `TrainingCalendar`, `ReadinessModifier`, `WorkoutBridge`, and drill pattern/evaluation bridges. | [`Engine/README.md`](Engine/README.md) |
| `Managers/` | Layer 2A HealthKit Ingestion | `HealthKitManager` (`@MainActor`), `HKHealthStoreProtocol`, `HKObserverQuery` background delivery, 15s bucket queries, VO2 Max/height/walking-load reads, and `RunRecordDTO` extraction/refresh. | [`Managers/README.md`](Managers/README.md) |
| `Services/` | Layer 2A Device & ActivityKit | `WatchCalibrationBridge` (`WCSessionDelegate` + `HKHealthStore.startWatchApp`), `LiveActivityManager` (ActivityKit 2s throttle + 46s staleness watchdog), and `CompanionVoiceRelay` (headphone-gated `AVSpeechSynthesizer`). | [`Services/README.md`](Services/README.md) |
| `Shared/` | Cross-Target Contract | `RunalystTrackActivityAttributes`, `RunalystAppGroup` (`"group.com.runalyzer.Runalyzer"`), `RunalystLiveActivityBridge`, and interactive Live Activity intents (`CycleLiveActivityViewIntent`, `ToggleWatchWorkoutPauseIntent`) shared with `RunalystWidgets`. | [`Shared/README.md`](Shared/README.md) |
| `CoachingEngine/` | Layer 2B AI & Diagnosis | `RunAnalyzerActor` (`@ModelActor`), `CoachingEngine` (`@available(iOS 26.0, *)`), `ModelInferenceSerializer`, `AnalystChatTools` (5 orthogonal `Tool`s), `PhysiologicalDiagnosisEngine`, `TrainingZoneEngine`, `RunGrade`, and `HistoricalRunMatcher`. | [`CoachingEngine/README.md`](CoachingEngine/README.md) |
| `LiveCoach/` | Layer 2B Audio/Haptic Bridge | `LiveCoachEngine` (`@MainActor`) bridging `RunalystCore.LiveMetronomeCore` cadence timing and duty-cycled cues to `AVAudioEngine` (1050 Hz click), platform haptics, and `WorkoutKit.CustomWorkout` translation. | [`LiveCoach/README.md`](LiveCoach/README.md) |
| `Intents/` | Layer 2B Siri & Spotlight | `RunalystShortcuts.swift`: `RunalystAppShortcuts`, `CheckReadinessIntent`, `GetPrescribedWorkoutIntent`, `ReportSubjectiveDistressIntent`, and `RunRecordAppEntity` CoreSpotlight indexing. | [`Intents/README.md`](Intents/README.md) |
| `Utilities/` | Layer 2C Helpers & Seeding | `PaceFormatter`, `RunSplit.synthesize(from:)` (`RunSplitSynthesis`), `TelemetryHighlighter` (Subconscious Data Binding + LaTeX sanitization), and `HealthKitSeeder` (38-run progression generator). | [`Utilities/README.md`](Utilities/README.md) |
| `Debug/` | `#if DEBUG` Wind Tunnel | `WindTunnelPhoneDriver` (`@MainActor`) closed-loop simulator driver seeding scenario history, driving `RunalystWatch` via `WCSession`, ingesting virtual workouts, and writing `Documents/wind_tunnel_report.json`. | [`Debug/README.md`](Debug/README.md) |
| `Views/` | Layer 2D SwiftUI Presentation | 47 top-level SwiftUI screens + `Components/` (3 files) and `DesignSystem/` (5 files) implementing the 4-tab shell, telemetry charts, Glass-Box explainers, and Watch companion/launch views. | [`Views/README.md`](Views/README.md) |

## Key Invariants & Contracts

- **Reverse Air-Gap & Hollow Views (`./assay.sh` Gate 1c)**: `Runalyst/Views/` and `Runalyst/Models/` must contain zero leaked physiological thresholds, zone math, or duration template mapping (`percentZone4 > ...`, `workingAvgHeartRate > ...`, `raw >= 7 && raw <= 8`, etc.). All domain calculations live in `RunalystCore`, and `Runalyst/` acts strictly as a hollow renderer and platform adapter.
- **Centralized Ingestion & Chronological Sync (`ContentView.syncData()`)**:
  - `ContentView.syncData(force:)` is the single ingestion orchestrator (`guard !isSyncing`), deduplicating HealthKit workouts in `O(1)` via `Set(currentExistingRuns.map(\.hkWorkoutID))`, processing new workouts oldest-to-newest (`$0.startDate < $1.startDate`) so rolling 30-day baselines build forward, and batching `modelContext.save()` every 25 runs.
  - Preloads `RunAnalyzerActor` AI insights sequentially (with 3s throttling) only for the newest 5 runs / last 7 days that possess cadence or HR sensor data, then updates `MacroProfile` and `DailyTrainingStateStore.shared`.
- **SwiftData Concurrency (`@ModelActor` vs. `@MainActor`)**: SwiftData `PersistentModel` and `ModelContext` are non-`Sendable` and never cross `await` boundaries. UI queries, HealthKit sync orchestration, and `DailyTrainingStateStore` run on `@MainActor`; background 30-day baseline assembly, AI inference, and `CoachingInsight` writes execute inside `RunAnalyzerActor` (`@ModelActor`) keyed by `PersistentIdentifier`.
- **`RunalystWatch` Sole Launch Path**: `RunalystWatch` is launched exclusively via `HKHealthStore().startWatchApp(with:)` paired with `WCSession` (`WatchPacingContext` / `SessionPlan`). WorkoutKit scheduling into Apple's native Workout app is removed, with only a one-time `WatchCalibrationBridge.purgeLegacyWorkoutKitPlansIfNeeded()` cleanup in `RunalystApp`.
- **Dual-Scope Refresh Lifecycle**:
  - *Macro Scope (`DashboardView`)*: Pull-to-refresh coordinates `onSync(false)` inside an unstructured `Task`, refreshes global VO2 Max, invalidates `@AppStorage` dashboard headline caches and `DailyTrainingStateStore.shared`, and regenerates macro coaching.
  - *Micro Scope (`RunDetailView`)*: Pull-to-refresh calls `HealthKitManager.shared.refreshWorkoutMetrics(for:in:)` in-place—preserving `TrainingCorrection` overrides and `"userLinkedDrill"` / `"userUnlinkedDrill"` / `"userSetIndoor"` / `"userSetOutdoor"` / `"drillTarget:..."` tags—followed by `CoachingEngine.shared.requestAnalysis(for:force: true)`.

## Verification & Gotchas

Run the repository Assay (purity, Reverse Air-Gap Gate 1c, Grounded Voice Gate 4, SwiftLint, and `RunalystCore` tests) plus the iOS app test suite and strict lint:

```bash
./assay.sh
swiftlint --strict Runalyst
DEVICE_NAME=$(xcrun simctl list devices available | grep -m 1 "iPhone" | sed -E 's/^[[:space:]]+//; s/ \([A-F0-9-]+\).*//')
xcodebuild -project Runalyst.xcodeproj -scheme Runalyst -destination "platform=iOS Simulator,name=$DEVICE_NAME" CODE_SIGN_IDENTITY="" CODE_SIGN_REQUIRED=NO CODE_SIGN_ALLOWED=NO test
```

Gotchas:
- **Zero-Sensor Guardrail & On-Demand `.task` Gating**: Runs without Apple Watch cadence or heart rate data (`workingAvgCadence == 0 && workingAvgHeartRate == 0`) intentionally skip `CoachingEngine` insight generation to prevent hallucinated form coaching; views gating `.task` generation must check `!isSyncing`.
- **Debug / Preview Launch Flags**: `ContentView.swift` inspects `RUNALYST_PREVIEW_SCREEN`, `RUNALYST_FORCE_SEED` (purges SwiftData and seeds 38 mock runs via `HealthKitSeeder`), and `#if DEBUG` `WindTunnelPhoneDriver.isActive` (bypasses real HealthKit sync/observers).
- **DateFormatting & App Group**: Cross-layer day keys (`"yyyy-MM-dd"`) must use `Calendar(identifier: .gregorian)` with `Locale(identifier: "en_US_POSIX")`, and cross-process Live Activity/Intent state relies on `RunalystAppGroup` (`"group.com.runalyzer.Runalyzer"`).
