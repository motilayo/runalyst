# Runalyst/Services

`Runalyst/Services/` owns iOS runtime transport and companion device orchestration: Apple Watch `WCSession` calibration sync and `HKHealthStore.startWatchApp` launching, ActivityKit Live Activity lifecycle, and headphone-gated `AVSpeechSynthesizer` voice cue relay. In accordance with the Hollow Foundry doctrine, this layer performs **zero** physiological threshold math or workout classification—all calibration and session synthesis comes from [`../../RunalystCore/README.md`](../../RunalystCore/README.md) and `Runalyst/Engine/`.

> Parent layer overview: [`../README.md`](../README.md) · Reference Core: [`../../RunalystCore/README.md`](../../RunalystCore/README.md) · Shared Live Activity & App Group contract: [`../Shared/README.md`](../Shared/README.md) · HealthKit queries: [`../Managers/README.md`](../Managers/README.md)

## Architecture & Data Flow

```text
RunalystCore (AthleteCalibrationCore, SessionPlan) + Runalyst/Engine (SessionSynthesisEngine)
        |
        v
WatchCalibrationBridge (@MainActor, WCSessionDelegate)
  |-- Sole Watch launch path: HKHealthStore.startWatchApp + WCSession pacingContext
  |-- HealthKit extension: DOB age + 30d resting HR -> UserDefaults
  |-- Inbound WCSession messages:
        |-- "watchLiveSnapshot" ----------> LiveActivityManager (ActivityKit, 2s throttle)
        |-- "voiceCueText" ---------------> CompanionVoiceRelay (AVSpeechSynthesizer)
        |-- "requestContextSync" ---------> re-publish WatchPacingContext
        |-- "windTunnelCompletedWorkout" -> WindTunnelPhoneDriver (#if DEBUG)
        ^
        | Darwin IPC ("com.runalyzer.Runalyzer.remoteCommandPending") + App Group UserDefaults
LiveActivityManager <--- Interactive Widget Intents (Runalyst/Shared + RunalystWidgets)
```

## Module / File Map

| File | Key Types & Entry Points | Responsibility |
| :--- | :--- | :--- |
| [`WatchCalibrationBridge.swift`](WatchCalibrationBridge.swift) | `LaunchWatchResult`, `WatchConnectivityManager` (`typealias`), `WatchCalibrationBridge` (`shared`, `publish(...)`, `publishContext(...)`, `publishContextWithWalkingLoad(...)`, `publishDrillIntent(...)`, `republishTodaySessionPlan(...)`, `startTodaySession(...)`, `launchWatchWorkout(isIndoor:)`, `sendRemoteCommand(_:)`, `hydrateContextFromPersistedState(...)`, `purgeLegacyWorkoutKitPlansIfNeeded(...)`) | Hollow `WCSessionDelegate` adapter publishing `WatchPacingContext` / `SessionPlan`, launching `RunalystWatch` via `HKHealthStore.startWatchApp`, hydrating cold-wake state, and dispatching inbound Watch snapshots, sync requests, and voice cues. |
| [`WatchCalibrationBridge+HealthKit.swift`](WatchCalibrationBridge+HealthKit.swift) | `WatchCalibrationBridge.refreshHealthKitCalibrationStatsIfNeeded()` | Asynchronously queries athlete DOB (`runnerAge`) and 30-day `.restingHeartRate` samples (`cachedRestingHRSamples`) from `HKHealthStore` into `UserDefaults.standard`. |
| [`LiveActivityManager.swift`](LiveActivityManager.swift) | `LiveActivityManager` (`shared`, `handleSnapshotUpdate(_:isWatchReachable:)`, `handleReachabilityUpdate(_:)`, `handleDisplayModeDidChange(_:)`, `handlePendingRemoteCommand()`, `cleanUpStaleActivity()`) | `@MainActor` `@Observable` ActivityKit coordinator managing `Activity<RunalystTrackActivityAttributes>` start/update/end lifecycle, 2s coalesced throttling, Darwin IPC remote commands, and background start-prompt local notifications. |
| [`CompanionVoiceRelay.swift`](CompanionVoiceRelay.swift) | `AudioRoutePortInfo`, `AudioSessionControlling`, `SpeechSynthesizing`, `CompanionVoiceRelay` (`shared`, `speakIfHeadphonesConnected(text:language:)`) | `@MainActor` `AVSpeechSynthesizerDelegate` speaking relayed Watch cues only when headphones (`.bluetoothA2DP`, `.bluetoothHFP`, `.bluetoothLE`, `.headphones`) are routed, with busy-session deactivation retries. |

## Key Invariants & Contracts

- **Sole Watch Launch Path & Legacy WorkoutKit Purge**: `RunalystWatch` is launched exclusively via `HKHealthStore().startWatchApp(with:)` (`performWatchWorkoutLaunch(isIndoor:)`) paired with `WCSession` context/message transport (`["pacingContext": data]`). WorkoutKit scheduling is removed; `purgeLegacyWorkoutKitPlansIfNeeded` executes `WorkoutScheduler.shared.removeAllWorkouts()` once on first launch (`didPurgeLegacyWorkoutKitPlans`).
- **Hollow Foundry Adapter & `en_US_POSIX` Calendar**: `WatchCalibrationBridge` delegates all calibration, readiness, and session-plan generation to `AthleteCalibrationCore` and `SessionSynthesisEngine`. Day-key formatting (`AthleteCalibrationCore.formatDayString`) explicitly uses `Calendar(identifier: .gregorian)` with `Locale(identifier: "en_US_POSIX")`.
- **Cold-Wake Context Hydration & Preference Sync**:
  - `publish` persists `WatchPacingContext` JSON (`runalyst_persisted_watch_pacing_context`) and same-day completion flags (`runalyst_persisted_today_completed_day`, `runalyst_persisted_today_completed_summary`) to `UserDefaults.standard`.
  - When `lastPublishedContext` is unavailable after background wake, `hydrateContextFromPersistedState` restores same-day/new-day calibrated profiles or hydrates from persisted `MacroProfile`, `cachedRestingHRSamples`, and `runnerAge`.
  - `isIndoorPreferred` (`preferredWorkoutIsIndoor`), `useMetricSystem`, and `watchVoiceCuesEnabled` propagate in every `WatchPacingContext`.
- **Snapshot Validation & 46-Second Staleness Watchdog**: `handleReceivedLiveSnapshotData` drops unsupported schemas, stale snapshots (`snapshot.isStale`), completed snapshots at or before `lastDismissedWatchSnapshotEpoch`, and out-of-order timestamps; active non-paused runs arm a 46s `snapshotStalenessTask` that clears `latestWatchSnapshot` and ends stale Live Activities.
- **Live Activity Throttling & Cross-Process IPC**:
  - `LiveActivityManager` coalesces routine updates to `>= 2.0` s intervals, but bypasses throttling immediately on phase, lap, display mode, Watch reachability, or segment changes.
  - Display mode (`runalyst_live_activity_display_mode`) and pending Pause/Resume commands (`pendingWatchRemoteCommand`) are synced via `RunalystAppGroup.userDefaults` + `UserDefaults.standard` and Darwin notification `com.runalyzer.Runalyzer.remoteCommandPending`.
  - When `UIApplication.shared.applicationState != .active`, `startNewLiveActivity` falls back to a one-tap local notification (`runalyst.liveActivity.startPrompt`), suppressed when `WindTunnelPhoneDriver.isActive` in `#if DEBUG`.
  - Completed runs end Live Activities with `.after(Date().addingTimeInterval(20))`; disconnected or stale runs call `.end(nil, dismissalPolicy: .immediate)`.
- **Headphone-Only Voice Relay & Audio Session Deactivation**: `CompanionVoiceRelay` never plays cues over the iPhone speaker; it verifies headphone routes, activates `.playback` / `.spokenAudio` with `[.duckOthers, .interruptSpokenAudioAndMixWithOthers]`, tracks utterances by `ObjectIdentifier` -> `UUID`, and retries `setActive(false, options: .notifyOthersOnDeactivation)` up to 3 times at 150ms backoff when `AVAudioSession.ErrorCode.isBusy` occurs.

## Verification & Gotchas

Run the Services unit tests (`RunalystTests/Managers/WatchCalibrationBridgeTests.swift`, `RunalystTests/Managers/CompanionVoiceRelayTests.swift`):

```bash
DEVICE_NAME=$(xcrun simctl list devices available | grep -m 1 "iPhone" | sed -E 's/^[[:space:]]+//; s/ \([A-F0-9-]+\).*//')
xcodebuild -project Runalyst.xcodeproj -scheme Runalyst -destination "platform=iOS Simulator,name=$DEVICE_NAME" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO test
```

Gotchas:
- **`typealias WatchConnectivityManager = WatchCalibrationBridge`**: Legacy references to `WatchConnectivityManager` resolve to `WatchCalibrationBridge`.
- **App Group vs. `UserDefaults.standard` Dual-Write**: Both `LiveActivityManager` and the WidgetKit `LiveActivityIntent`s read/write `RunalystAppGroup.userDefaults` first and mirror to `UserDefaults.standard`—keep both keys consistent when debugging Live Activity toggles or Simulator runs.
- **`sessionDidDeactivate` Multi-Watch Reactivation**: `WCSessionDelegate.sessionDidDeactivate` immediately calls `WCSession.default.activate()` to support paired Apple Watch switching.
