# Runalyst/Managers

`Runalyst/Managers/` owns Apple HealthKit authorization, background workout observation, time-bucketed sample queries, and metric extraction/re-extraction into `RunRecordDTO` and `RunRecord`. It explicitly does **not** own the SwiftData sync loop or batch commits (owned by [`../ContentView.swift`](../ContentView.swift)), Apple Watch `WCSession` transport or `startWatchApp` launching (owned by [`../Services/README.md`](../Services/README.md)), or pure biomechanical math and classification rules (owned by [`../../RunalystCore/README.md`](../../RunalystCore/README.md)).

> Parent layer overview: [`../README.md`](../README.md) · Reference Core: [`../../RunalystCore/README.md`](../../RunalystCore/README.md) · Companion Watch/Live Activity services: [`../Services/README.md`](../Services/README.md)

## Architecture & Data Flow

```text
ContentView.syncData() / RunDetailView pull-to-refresh
        |
        v
HealthKitManager (@MainActor, HKHealthStoreProtocol)
  |-- Authorization & HKObserverQuery (.workoutType(), .immediate delivery)
  |-- Running queries (minimumRunDistance + useMetricSystem filter)
  |-- Global VO2 Max / Height / 48h walking load (read-only)
  |-- 15s HKStatisticsCollectionQuery buckets + 30s overlapping windows
        |
        +--> FramboiseEngine (indoor smoothing, dead-stop trim, working stats, tags)
        +--> TelemetrySliceCore.splitBuckets (primer vs. main-run segmentation)
        +--> WorkoutBridge.matchDrill + DrillIntervalEvaluator + ModelManager
        |
        v
RunRecordDTO / in-place RunRecord update -> SwiftData + Store Invalidation
```

## Module / File Map

| File | Key Types & Entry Points | Responsibility |
| :--- | :--- | :--- |
| [`HealthKitManager.swift`](HealthKitManager.swift) | `HKHealthStoreProtocol`, `DateFilter`, `HealthKitManager` (`shared`, `requestAuthorization()`, `requestAuthorizationIfNeeded()`, `startObservingWorkouts()`, `fetchRunningWorkouts(filter:)`, `fetchRecentWalkingDistanceMeters(windowHours:)`, `fetchRecentGlobalVO2Maxes(limit:)`, `fetchUserHeight()`, `fetchVO2MaxClosestTo(date:)`, `fetchBucketedSamples(for:)`, `generateOverlappingWindows(from:)`, `extractRunRecord(...)`, `refreshWorkoutMetrics(for:in:)`) | `@MainActor` `ObservableObject` wrapping `HKHealthStore` for authorization, `HKObserverQuery` background delivery, 15s bucket extraction, drill/segment assembly into `RunRecordDTO`, and user-override-safe `RunRecord` refresh. |

## Key Invariants & Contracts

- **Sync Deduplication & Batching (Caller Contract with `ContentView`)**: `HealthKitManager` extracts one `RunRecordDTO` at a time. `ContentView.syncData()` performs O(1) deduplication via `Set(currentExistingRuns.map(\.hkWorkoutID))`, iterates unsynced workouts chronologically (`$0.startDate < $1.startDate`) so rolling 30-day baselines build forward, and batches `modelContext.save()` commits every 25 runs.
- **Rolling 30-Day Baseline Time-Lock**: `extractRunRecord` and `refreshWorkoutMetrics` strictly filter prior runs to `thirtyDaysAgo <= $0.date < targetDate` (and exclude `record.id` during refresh) so future runs never leak into historical classification baselines.
- **`HKObserverQuery` Lifecycle**: `startObservingWorkouts()` guards `observerQuery == nil` to avoid duplicate observers, executes a single `HKObserverQuery(sampleType: .workoutType(), predicate: nil)`, awaits `onWorkoutsUpdated?()` on `@MainActor`, and invokes `completionHandler()` only after the async sync completes (or immediately when `error != nil`). `requestAuthorizationIfNeeded()` caches `hasVerifiedAuthorizationThisLaunch` per launch.
- **VO2 Max & Walking Load Queries**: `fetchRecentGlobalVO2Maxes(limit:)` and `fetchUserHeight()` run predicate-free `HKSampleQuery` queries sorted by `HKSampleSortIdentifierEndDate` descending (`fetchVO2MaxClosestTo(date:)` bounds `end: date` with `.strictEndDate`). `fetchRecentWalkingDistanceMeters(windowHours: 48)` is strictly read-only and never inserts `RunRecord` rows.
- **Unit & Minimum Distance Filtering**: `fetchRunningWorkouts(filter:)` reads `useMetricSystem` (falling back to `Locale.current.measurementSystem == .metric`) and `minimumRunDistance` (default `1.0`) from `UserDefaults.standard` to filter workouts in meters (`* 1000.0` or `* 1609.344`).
- **Indoor, Footpod & Combined-Segment Extraction**:
  - Resolves `isIndoor` from `HKMetadataKeyIndoorWorkout` / `"HKIndoorWorkout"` / GymKit indicators (`HKMetadataKeyFitnessMachineDuration` or `"GymKit"` manufacturer), setting `dataSource` to `"gymkit"`, `"footpod"`, or `"wrist"`.
  - Applies `FramboiseEngine.applyIndoorWristPaceSmoothing` only when `isIndoor && !isGymKitMachine`.
  - When `primerSegmentEndOffsetSeconds` leaves `>= 300.0` s for the main run (`hasMainRunRemainder`), `TelemetrySliceCore.splitBuckets` partitions `[0, primerEndOffset]` for drill evaluation and classifies the workout from the main-run slice instead of letting the primer overwrite the main workout type.
- **User Override & Tag Preservation on `refreshWorkoutMetrics(for:in:)`**:
  - Preserves `TrainingCorrection` (where `originalLabel != "Prescribed Drill"`), `.userConfirmed` provenance, and `"userConfirmedClassification"` tags across HealthKit re-extractions.
  - Preserves `"userSetIndoor"` / `"userSetOutdoor"` environment overrides, `"userLinkedDrill"`, `"userUnlinkedDrill"`, `"drillTarget:*"` tags, and the ingestion-time `record.primerSegmentEndOffsetSeconds` value.
  - Saves `ModelContext` immediately and invalidates `WorkoutSnapshotEngine.shared` and `DailyTrainingStateStore.shared`.
- **Non-UI Preferences & Date Formatting**: Note that non-UI `UserDefaults` preference reads here mirror `@AppStorage` keys (`useMetricSystem`, `minimumRunDistance`); cross-target Gregorian day-string formatting (`en_US_POSIX`) for Watch sync lives in `WatchCalibrationBridge` (`../Services/README.md`).

## Verification & Gotchas

Run the unit tests covering `HealthKitManager` (`RunalystTests/Managers/HealthKitManagerTests.swift`, `RunalystTests/Managers/HealthKitManagerSeedingTests.swift`):

```bash
DEVICE_NAME=$(xcrun simctl list devices available | grep -m 1 "iPhone" | sed -E 's/^[[:space:]]+//; s/ \([A-F0-9-]+\).*//')
xcodebuild -project Runalyst.xcodeproj -scheme Runalyst -destination "platform=iOS Simulator,name=$DEVICE_NAME" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO test
```

Run linting and Core Assay checks:

```bash
swiftlint --strict
./assay.sh
```

Gotchas:
- **Mockable Injection Hooks**: `HealthKitManager` is a singleton (`HealthKitManager.shared`) whose `init(healthStore:isHealthDataAvailable:)`, `workoutFetcher`, `runRecordExtractor`, and `walkingWorkoutsFetcher` exist specifically for unit tests—avoid mutating `.shared` hooks without restoring them in teardown.
- **iOS 27 Dynamic Zone Selector**: `extractRunRecord` probes `preferredWorkoutZoneConfigurationForQuantityType:completion:` via `NSSelectorFromString` under `if #available(iOS 27.0, *)` and falls back to `161.5 / 142.0 / 125.0` BPM thresholds when unavailable.
- **Watch Launch Bridge Location**: `WatchCalibrationBridge` is located in [`../Services/WatchCalibrationBridge.swift`](../Services/WatchCalibrationBridge.swift) (see [`../Services/README.md`](../Services/README.md)), not `Runalyst/Managers/`.
