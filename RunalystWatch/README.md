# RunalystWatch

`RunalystWatch/` is the standalone watchOS companion application target (`WKApplication`, `workout-processing` background mode) responsible for live `HKWorkoutSession` / `HKLiveWorkoutBuilder` execution, `CoreMotion` cadence and outdoor grade streaming, 1 Hz `TelemetryEngine` conditioning, multimodal haptic/voice cue dispatch, `WCSession` bidirectional sync with iPhone, and `#if DEBUG` Wind Tunnel simulation. It explicitly does **not** own sports-science math, Kalman filter implementations, or iOS SwiftData persistence—all mathematical state machines live in [`../RunalystCore/README.md`](../RunalystCore/README.md), and iPhone-side companion orchestration lives in [`../Runalyst/Services/README.md`](../Runalyst/Services/README.md).

> Subdirectories: [`Views/README.md`](Views/README.md) (hollow SwiftUI pager & gauges) · [`Debug/README.md`](Debug/README.md) (`#if DEBUG` Wind Tunnel harness) · Sibling contracts: [`../RunalystCore/README.md`](../RunalystCore/README.md) · [`../Runalyst/Services/README.md`](../Runalyst/Services/README.md)

## Architecture & Data Flow

```text
iPhone (Runalyst/Services: WatchCalibrationBridge)
  |-- HKHealthStore.startWatchApp(configuration) ---> RunalystWatchAppDelegate.handle(_:)
  |-- WCSession WatchPacingContext (v2) + SessionPlan + WatchRemoteCommand
        |
        v
WatchContextStore (@MainActor, WCSessionDelegate)
  |-- Resolves WatchResolvedSessionConfig via AthleteCalibrationCore
  |-- Receives remote commands (.pauseWorkout, .resumeWorkout, .endWorkout, .toggleVoiceCues)
        |
        v
WorkoutManager (@MainActor, HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate)
  |-- 0.5s tick poller ---> TelemetryEngine (actor, 1 Hz integer-second gate)
  |                             ^-- HKLiveWorkoutBuilder (HR, speed, power, stride, GCT, VO, distance)
  |                             ^-- MotionStreamService (CMPedometer cadence/speed, outdoor CMAltimeter grade)
  |                             |-- AdaptivePacingCore + LiveTrackAccumulator [RunalystCore]
  |                             |-- Drains CompletedSegmentInfo -> HKWorkoutEvent(.segment) metadata
  |                             v
  |                        PacingViewModel (@MainActor) ---> Views/ (StartRunView, PacingGaugeView pager)
  |                             |
  |                             v
  |                        FeedbackDispatcher (haptics, ContinuousClock ticker, AVSpeech / iPhone voice relay)
  |-- WatchLiveRunSnapshot (v1, 2s throttle; 10s trajectory) ---> WatchContextStore ---> iPhone LiveActivityManager
```

## Module / File Map

| File | Key Types & Entry Points | Responsibility |
| :--- | :--- | :--- |
| [`RunalystWatchApp.swift`](RunalystWatchApp.swift) | `RunalystWatchApp`, `RunalystWatchAppDelegate` (`handleActiveWorkoutRecovery()`, `handle(_ workoutConfiguration:)`) | `@main` watchOS entry point handling `RUNALYST_PREVIEW_SCREEN` mocks, `#if DEBUG` Wind Tunnel launch, active workout recovery, and `startWatchApp` delegation. |
| [`WatchContextStore.swift`](WatchContextStore.swift) | `WatchContextStore` (`shared`, `resolveSession(...)`, `requestLatestContextIfNeeded()`, `publishLiveSnapshot(_:forceImmediate:)`, `markCompletedToday(...)`), `WatchResolvedSessionConfig.isIndoor` | `@MainActor` `WCSessionDelegate` persisting `WatchPacingContext` (v2), resolving daily session config, streaming `WatchLiveRunSnapshot` (v1), and forwarding Wind Tunnel DTOs in `#if DEBUG`. |
| [`WorkoutManager.swift`](WorkoutManager.swift) | `WorkoutManager` (`shared`, `startWorkout(...)`, `recoverActiveWorkoutIfNeeded(...)`, `attachSessionPlan(...)`, `skipToNextSegment()`, `pauseWorkout()`, `resumeWorkout()`, `endWorkout()`, `handleRemoteCommand(_:)`) | `@MainActor` HealthKit workout coordinator managing `HKWorkoutSession`, `HKLiveWorkoutBuilder`, 1 Hz tick scheduling, `.segment` `HKWorkoutEvent` recording, and companion snapshot broadcasts. |
| [`TelemetryEngine.swift`](TelemetryEngine.swift) | `CompletedSegmentInfo`, `TelemetryEngine` (`actor`, `processTick(...)`, `attachSessionPlan(...)`, `skipToNextSegment()`, `drainCompletedSegments()`, `finalizeActiveSegmentOnEnd()`, `buildRunDebrief(...)`, `ingestWindTunnelTick(...)`) | Actor aligning live HealthKit/CoreMotion streams at 1 Hz with staleness nulling, driving `AdaptivePacingCore` and `LiveTrackAccumulator`, and queuing completed segment boundaries. |
| [`MotionStreamService.swift`](MotionStreamService.swift) | `MotionStreamService` (`shared`, `startStreaming(...)`, `pauseStreaming()`, `resumeStreaming(...)`, `stopStreaming()`) | `CMPedometer` (cadence SPM, pace-derived speed, distance) and outdoor-only `CMAltimeter` grade streamer with pause-adjusted elapsed timestamps. |
| [`FeedbackDispatcher.swift`](FeedbackDispatcher.swift) | `FeedbackDispatcher` (`shared`, `dispatch(...)`, `updateTactileCue(...)`, `stopTactileTicker()`, `pauseTactileTicker()`, `reset()`) | `@MainActor` multimodal feedback engine driving discrete `WKHapticType` pulses, `ContinuousClock` tactile metronome/effort loops, and routed voice cues. |
| [`PacingViewModel.swift`](PacingViewModel.swift) | `PacingViewModel` (`shared`, `displayState`, `latestEvents`, `isPaused`, `completedDebrief`, `latestTrackSnapshot`, `latestTrajectorySummary`, `update(...)`, `reset(...)`) | `@MainActor` `@Observable` state container binding `TelemetryEngine` outputs and `FeedbackDispatcher` to [`Views/README.md`](Views/README.md). |
| [`Views/`](Views/README.md) | `StartRunView`, `PacingGaugeView`, `WatchControlsView`, `WatchTrackView`, `WatchMetricsView`, `WatchTrajectoryChartView`, `RunSummaryView`, `WatchDesignTokens` | 8 hollow SwiftUI view/token files rendering the Watch companion UI and pager gauges. |
| [`Debug/`](Debug/README.md) | `WindTunnelWatchDriver` | `#if DEBUG` deterministic Wind Tunnel replay driver feeding `TelemetryEngine` and `WatchContextStore`. |

## Key Invariants & Contracts

- **Sole Watch Workout Launch Path & Recovery**:
  - iPhone launches `RunalystWatch` exclusively via `HKHealthStore.startWatchApp(with:)` + `WCSession` `WatchPacingContext` (`currentSchemaVersion = 2`, carrying optional `SessionPlan`). Legacy WorkoutKit scheduling is absent.
  - `RunalystWatchAppDelegate.handle(_ workoutConfiguration:)` requests the latest context if reachable, resolves `WatchResolvedSessionConfig`, respects `(workoutConfiguration.locationType == .indoor || resolved.isIndoor)`, and starts `WorkoutManager`.
  - `handleActiveWorkoutRecovery()` calls `healthStore.recoverActiveWorkoutSession()` to resume in-progress or paused workouts after a watchOS process restart.
- **1 Hz Pacing Loop, Staleness Nulling & Indoor Suppression**:
  - `WorkoutManager.startTickLoop` wakes every 500ms while `sessionState == .running`, while `TelemetryEngine.processTick` gates on `Int(elapsed) > lastEmittedSecond` so `AdaptivePacingCore.ingest` receives exactly one `TelemetryTick` per whole elapsed second.
  - `TelemetryStalenessPolicy.validValue` nulls stale metrics (`liveWorkoutMaxSampleAgeSeconds = 12.0` s for HR, speed, and pedometer cadence) before ingestion.
  - When `location == .indoor`, `MotionStreamService` skips `CMAltimeter` grade streaming, and `AdaptivePacingCore` clamps `±25%` speed outliers (`.indoorSpeed` Kalman filter) and suppresses `.paceDrift` cues while keeping cadence (`.cadenceDrift`), HR effort cues, and `ActiveTactileCue` loops active.
- **Combined `Primer -> Main Run` `.segment` Event Metadata**:
  - When a `SessionPlan` segment ends by timer, `skipToNextSegment()`, or `endWorkout()`, `TelemetryEngine` queues `CompletedSegmentInfo` and `WorkoutManager.recordCompletedSegment` writes `HKWorkoutEvent(type: .segment, dateInterval:metadata:)` onto `HKLiveWorkoutBuilder` with `"RunalystSegmentRole"` (`"primer"` / `"mainRun"`), `"RunalystDrillId"`, and optional `"RunalystTargetCadence"`.
  - `endWorkout()` only marks the local calendar day completed (`WatchContextStore.markCompletedToday`) when `activeSessionIntent?.sessionPlan == nil || activeWorkoutIncludesMainRun || elapsed > 1200.0`, keeping `<= 20 min` standalone primer drills from locking out Today's Main Run.
  - Mid-session `WatchPacingContext` updates are ignored if `validForDay != activeSessionDay`, and mid-session `SessionPlan` attachment (`attachSessionPlan`) is skipped if the user chose a manual `WatchRunIntent` override (`isUserIntentOverride`).
- **Bidirectional `WatchLiveRunSnapshot` (v1) & Remote Commands**:
  - `WatchContextStore.publishLiveSnapshot` throttles routine updates to `>= 2.0` s, bypassing throttle on phase transitions, lap completions, segment events, or `.completed` snapshots (`forceImmediate: true`). Completed snapshots also call `transferUserInfo` for guaranteed background delivery.
  - `WorkoutManager.broadcastLiveSnapshot` attaches `LiveTrajectorySummary` every `>= 10` s, on lap completion, or on workout completion, and clears `prescribedDrillTitle` once a structured `SessionPlan` transitions into open cooldown (`displayState.segmentTitle == nil`).
  - `WatchContextStore` forwards inbound `"remoteCommand"` strings (`WatchRemoteCommand`: `pauseWorkout`, `resumeWorkout`, `endWorkout`, `toggleVoiceCues`, `requestContextSync`) to `WorkoutManager.handleRemoteCommand`.
- **Haptics, Tactile Metronome & Audio Routing (`FeedbackDispatcher`)**:
  - Discrete `.paceDrift` and `.cadenceDrift` haptics are throttled by `minHapticInterval = 1.5` s; milestone, transition, and recovery semantics bypass throttling.
  - `ContinuousClock` drives `ActiveTactileCue` duty-cycled loops (`cadenceMetronome`, `effortDown`, `effortUp`), updating in-place without restarting when `mode` is unchanged and stopping immediately on pause or completion.
  - `WatchVoiceDeliveryTarget.resolve` relays `voiceCueText` over `WCSession` to iPhone (`CompanionVoiceRelay`) when Watch lacks Bluetooth headphones and iPhone is reachable, falling back to local `AVSpeechSynthesizer` (`AVAudioSession` `.playback` / `.spokenAudio` with 3x 150ms retry backoff on `AVAudioSession.ErrorCode.isBusy`).
- **Reverse Air-Gap & Assay Enforcement**: `TelemetryEngine`, `MotionStreamService`, and `Views/` perform zero threshold math or inline filtering. `./assay.sh` enforces Gate 1c (Reverse Air-Gap on `RunalystWatch/Views`) and Gate 2 (`swiftlint --strict RunalystCore/Sources RunalystWatch`).

## Verification & Gotchas

Run the repository Assay (includes Gate 1c Reverse Air-Gap and Gate 2 strict SwiftLint on `RunalystWatch`):

```bash
./assay.sh
swiftlint --strict RunalystWatch
```

Build the `RunalystWatch` scheme for watchOS Simulator:

```bash
WATCH_SIM=$(xcrun simctl list devices available | grep -m 1 "Apple Watch" | sed -E 's/^[[:space:]]+//; s/ \([A-F0-9-]+\).*//')
xcodebuild -project Runalyst.xcodeproj -scheme RunalystWatch -destination "platform=watchOS Simulator,name=$WATCH_SIM" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build
```

Gotchas:
- **Zero-Data Workout Discard**: `WorkoutManager.endWorkout()` discards workouts shorter than `10.0` s with `< 10.0` m total distance (`builder.discardWorkout()`) and skips `markCompletedToday`.
- **Day-Key Formatting**: `WatchContextStore.todayDayString()` and `RunalystWatchApp` preview setup must pair `Calendar(identifier: .gregorian)` with `Locale(identifier: "en_US_POSIX")` before calling `AthleteCalibrationCore.formatDayString`.
- **Audio Session Route Check Order**: `FeedbackDispatcher.playVoiceCue` inspects `AVAudioSession.sharedInstance().currentRoute.outputs` *before* activating the Watch audio session so iPhone-routed headphone playback is never hijacked unless local fallback is required.
- **No Separate `RunalystWatchTests` Target**: `Runalyst.xcodeproj` defines targets `Runalyst`, `RunalystWidgets`, `RunalystWatch`, and `RunalystTests`; Watch pacing state machines and snapshot serialization are unit-tested inside `RunalystCoreTests` (e.g., `AdaptivePacingCore+WatchCompanionTests`, `WatchCompanionStateTests`).
