# Change: Unified Watch Session, RunalystWatch-Only Launch, Live Nudge Reliability & Audio Unducking

## Why

A live field run and a code-verified plan review exposed gaps across the iPhone -> Apple Watch -> post-run loop:

1. **The Watch does not execute the primer drill.** `RunalystWatch` never consumes `DrillScheduleCore`; a prescribed drill only fires one metronome burst at calibration completion (`AdaptivePacingCore+SessionBlocks.swift` `evaluateBlocksAtCalibrationComplete`). `preArmEntrainerForPhaseTransition` has no production callers. A "7 min Cadence Pyramids" is effectively a 7-minute free run with one cadence number.
2. **No multi-segment continuity.** `AthleteCalibrationCore.makeIntent` collapses `Primer + Main Run` into one flat `PacingSessionIntent`; `WorkoutManager` runs one open-ended `HKWorkoutSession`. The runner must end the primer, wait for sync, and start a second workout.
3. **Concept collision.** The existing adaptive micro-block engine (`AdaptiveBlockKind`, `AdaptiveBlockState`, `.adaptiveBlockChanged`, `activeBlockBadge`) already owns the header badge and `currentTargetCadenceSPM`. A prescribed plan must be a distinct concept with explicit precedence.
4. **Two competing launch paths.** `DrillInterstitialReadoutView.commitAndStart()` both schedules a WorkoutKit plan into Apple's Workout app **and** launches `RunalystWatch`; `DashboardView.autoSyncStaleWatchDrillIfNeeded()` wipes and re-queues WorkoutKit plans. Two apps may record the same run. `startWatchApp` errors are swallowed, and `RunalystWatchAppDelegate.handle(_:)` starts with `intent: nil`.
5. **Silent nudges (root cause unconfirmed).** Candidates: missing/stale `WatchPacingContext`, `nil` targets, a 120s calibration blackout, indoor suppression, the native Workout app path having recorded the run. No diagnosis was done against today's run.
6. **Audio stays ducked after KM announcements (root cause unconfirmed).** Candidates: `CompanionVoiceRelay` re-applies `.duckOthers` category on every call before its headphone check; deactivation uses `try?` on iPhone and Watch; `ObjectIdentifier(utterance)` matching is unreliable; the Watch configures `.duckOthers` before relaying to the phone.
7. **Post-sync blind spot.** A combined 27-minute workout exceeds the `<= 1200s` / `<= 1320s` primer rules (`RunRecord.swift`, `WorkoutBridge.swift`), so the primer scorecard and `completedPrimerRun` are lost.
8. **Display gaps.** No HR zone ceiling on the Watch, block progress hidden behind `BASELINE`, no `Next:` indicator, no visual explanation when the wrist buzzes, no segment step on the Live Activity, stale `DailyTrainingStateStore` cache keys, and a pull-to-refresh that does not invalidate or re-publish.

## What Changes

- **Task 0 Diagnosis first:** on-device logging and analysis of today's run on the connected iPhone 15 Pro and Apple Watch Series 11 to confirm the silent-nudge and audio-ducking root causes before fixes are finalized.
- **RunalystCore:**
  - New `SessionPlanCore` (`SessionPlan`, `PrescribedSegment`, `PrescribedStep`, `SegmentRole`) built from `DrillScheduleCore.schedule` (primer steps) plus main-run targets, carried as optional `PacingSessionIntent.sessionPlan`.
  - New `AdaptivePacingCore+PrescribedSegments.swift`: a pause-aware `SessionPlanCursor` stepping through segments and steps, calling `preArmEntrainerForPhaseTransition` on every step change, emitting `PacingEvent.segmentTransition` / `.stepTransition` / `.sessionPlanComplete`, a manual `skipToNextSegment()`, and `attachSessionPlan(_:)` for late arrival.
  - Precedence: the prescribed plan owns targets; adaptive upward blocks are disabled whenever a plan is attached; only downward safety blocks (`effortEase`, `cooldownFloor`) may overlay the main run.
  - Lag-aware nudging: cadence cues after a 15s settle; HR-ceiling cues only after a per-segment cardiac-lag grace (90s) so the runner is not nagged right after a pyramid.
  - Core-formatted HR zone labels and pure telemetry slicing (`TelemetrySliceCore`) for post-sync primer scoring.
- **Runalyst iOS:**
  - **RunalystWatch is the only launch path.** Remove all WorkoutKit/`WorkoutScheduler` scheduling (`WorkoutBridge.scheduleDrill`, `PreRunDrill.buildWorkoutPlan`, `autoSyncStaleWatchDrillIfNeeded`, Drills Library and readout scheduling) and run a one-time, flag-gated `WorkoutScheduler.shared.removeAllWorkouts()` cleanup of previously queued Runalyst plans.
  - One-tap **Start Today's Session** with visible launch states (Sending / Started on Watch / Open Runalyst on your Watch) and handled `startWatchApp` errors.
  - `WatchCalibrationBridge.publishContext` always carries today's `sessionPlan`; `DailyTrainingStateStore.CacheKey` gains goal timeline/frequency fields; `WorkoutsView.refreshable` invalidates and re-publishes.
  - New optional `RunRecord.primerSegmentEndOffsetSeconds: Double?`, set once at HealthKit ingestion from Runalyst segment events and preserved by `refreshWorkoutMetrics`; primer scorecard and `completedPrimerRun` read the sliced segment.
  - Robust `CompanionVoiceRelay` audio session lifecycle.
- **RunalystWatch:**
  - `RunalystWatchAppDelegate.handle(_:)` resolves the cached plan and hot-attaches a late `WatchPacingContext`.
  - `WorkoutManager` records `HKWorkoutEvent(.segment)` with Runalyst metadata at segment boundaries and forwards pause state to Core.
  - "Skip to Main Run" control, segment-aware `StartRunView`, HR zone and cadence subtitles, `1/2 · Next:` indicator, a 3-4s transition/nudge banner, and segment fields in `WatchLiveRunSnapshot` for the Live Activity.
  - Scoped `FeedbackDispatcher` audio session with busy-retry deactivation and guaranteed haptics.

## Impact

- **New specs:** `watch-unified-multi-block-session`, `iphone-to-watch-one-tap-start`, `watch-live-nudge-reliability`, `audio-ducking-restoration`, `combined-workout-primer-recognition`.
- **Modules:** `RunalystCore`, `Runalyst`, `RunalystWatch`, `RunalystWidgets` (Live Activity rendering).
- **Breaking (intentional):** WorkoutKit scheduling into Apple's Workout app is removed. `AGENTS.md` sections on WorkoutKit indoor/outdoor scheduling and the `<= 22 min` primer matching doctrine must be updated.
- **Compatibility:** all new `PacingSessionIntent`, `WatchPacingContext`, `WatchLiveRunSnapshot`, and `RunRecord` fields are optional; `WatchPacingContext.schemaVersion` is bumped so mismatched phone/watch builds degrade gracefully.
- **Shipping:** lands in the same PR as the archived `adaptive-goal-session-synthesis` change.
