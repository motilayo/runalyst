# Design: Unified Watch Session, RunalystWatch-Only Launch, Live Nudge Reliability & Audio Unducking

## Context

Verified against code (2026-11-16 plan review):
- `RunalystWatch` never consumes `DrillScheduleCore`; prescribed drills only fire one burst in `evaluateBlocksAtCalibrationComplete` (`AdaptivePacingCore+SessionBlocks.swift` L164-L173). `preArmEntrainerForPhaseTransition` (L137) has no production callers.
- `AdaptiveBlockKind` / `AdaptiveBlockState` / `.adaptiveBlockChanged` already drive `activeBlockBadge` and `currentTargetCadenceSPM`.
- `DrillInterstitialReadoutView.commitAndStart()` schedules WorkoutKit **and** calls `startWatchApp`; `startWatchApp` ignores errors (`WatchCalibrationBridge.swift` L416); `RunalystWatchAppDelegate.handle(_:)` passes `intent: nil`.
- `CompanionVoiceRelay` sets `.duckOthers` before its headphone check (L31-L50), deactivates with `try?` (L101), matches utterances with `ObjectIdentifier`.
- No mid-session intent update API exists in Core. No `RunalystWatch` test target exists.
- File sizes: `AdaptivePacingCore.swift` 680, `+Presentation` 765, `+SessionBlocks` 707, `AthleteCalibrationCore.swift` 607 LOC.

## Goals / Non-Goals

- **Goals:** one continuous Watch workout that really executes the primer steps and the main run; RunalystWatch as the single launch path; confirmed and fixed causes of silent nudges and stuck ducking; post-sync primer scoring for combined workouts; glanceable segment display on Watch and Live Activity.
- **Non-Goals:** WorkoutKit / Apple Workout app support (removed); new Watch screens (only in-screen banner and subtitles); changing the Air-Gap (Core stays Foundation-only).

## Decisions

### D0. Diagnose before fixing (Task 0)
Add `os_log` (Foundry only) around Watch context resolution, target hydration, cue gating decisions, and every `AVAudioSession` call on iPhone and Watch. Inspect today's run: `HKSource` (Runalyst vs Workout app), cached `WatchPacingContext.intent.validForDay`, target nil-ness, indoor flag. Record findings in a `## Diagnosis Findings` section of this file and map each to a regression test. Fix decisions D5/D6 are adjusted if findings differ.

### D1. `SessionPlanCore` as a distinct concept (not "blocks")
New file `RunalystCore/Sources/RunalystCore/SessionPlanCore.swift`:
- `SegmentRole` (`primer`, `mainRun`), `PrescribedStep` (`durationSeconds`, `targetCadenceSPM?`, `phase` label from `DrillScheduleCore`), `PrescribedSegment` (`id`, `title`, `role`, `drillId?`, `durationSeconds`, `steps`, `targetCadenceSPM?`, `paceBandSecPerKm?`, `hrCeilingBPM?`, `zoneLabel`), `SessionPlan` (`segments`).
- `SessionPlanCore.makePlan(...)` builds primer steps from `DrillScheduleCore.schedule` (same geometry as the iPhone readout) and the main-run segment from `SessionSynthesisCore` targets; HR ceiling from `TrainingZoneCore` / calibrated ceilings; zone label formatted in Core.
- `PacingSessionIntent.sessionPlan: SessionPlan?` (optional `Codable`). `WatchPacingContext.schemaVersion` bumped. `AthleteCalibrationCore.makeIntent` delegates to `SessionPlanCore` (keeps `AthleteCalibrationCore.swift` from growing).

### D2. Plan cursor and precedence in `AdaptivePacingCore+PrescribedSegments.swift`
- `SessionPlanCursor` (segment index, step index, active elapsed seconds per segment/step). Ticks only when the tick's `isPaused == false`.
- Step change -> set `currentTargetCadenceSPM`, call `preArmEntrainerForPhaseTransition`, emit `.stepTransition`. Segment change -> switch targets, emit `.segmentTransition`, reset per-segment settle/grace timers. Final -> `.sessionPlanComplete`, open-ended.
- `skipToNextSegment()` and `attachSessionPlan(_:)` (accepted only while segment 0 is within its 15s settle; preserves baseline and elapsed).
- Precedence: when a plan is attached, `tryOpenCadenceResetBlock` / `tryOpenThresholdSurgeBlock` are not called; `effortEase` / `cooldownFloor` allowed only in `.mainRun`.
- Display: new `PacingDisplayState` fields `segmentTitle`, `segmentRemainingFormatted`, `segmentIndexLabel` (`1/2`), `nextSegmentLabel`, `hrZoneSubtitle`, `bannerText?` (3-4s TTL in Core ticks). Adaptive badge fields stay separate.
- `PacingEvent.feedbackSpec` gains mappings for the three new events.

### D3. Lag-aware gating
Per-segment timers: cadence cues after 15s settle; HR-ceiling cues after 90s grace (cardiac lag). The 120s unprescribed calibration window is unchanged for free runs. `isIndoorEffortAndCadenceHealthy` suppresses pace drift only.

### D4. RunalystWatch-only launch path
- Remove `WorkoutScheduler` usage: `WorkoutBridge.scheduleDrill`, `PreRunDrill.buildWorkoutPlan` (`PreRunDrill+WorkoutPlan.swift`), `DashboardView.autoSyncStaleWatchDrillIfNeeded`, scheduling in `DrillInterstitialReadoutView`, `DrillsLibraryView`, `DrillPrimerCardView`, `PermissionsSyncSectionView` (WorkoutKit authorization), and related tests (`WorkoutPlanTests`). Drill readout geometry continues to come from `DrillScheduleCore`.
- One-time cleanup: on launch, if `!UserDefaults.standard.bool(forKey: "didPurgeLegacyWorkoutKitPlans")`, call `WorkoutScheduler.shared.removeAllWorkouts()` then set the flag. This is the last remaining WorkoutKit call.
- `WatchCalibrationBridge.launchWatchWorkout` returns a result; the CTA shows Sending / Started on Watch / "Open Runalyst on your Watch".
- `RunalystWatchAppDelegate.handle(_:)` starts with `WatchContextStore.resolveSession()`; `WatchContextStore` forwards a late context to `WorkoutManager` -> `attachSessionPlan`.

### D5. Audio session lifecycle (refined by D0 findings)
- `CompanionVoiceRelay`: check headphone route first; set category + activate only when speaking; `[UUID: AVSpeechUtterance]` pending map; deactivate when map empty; retry busy up to 3 x 150ms; log final failure.
- `FeedbackDispatcher`: configure/activate the Watch session only inside `speakLocally`; same pending-count + retry deactivation; haptics always dispatched first.

### D6. Combined-workout recognition
- `RunRecord.primerSegmentEndOffsetSeconds: Double?` added as an optional property within `RunalystSchemaV1` (additive optional per AGENTS.md).
- `HealthKitIngestor` reads `HKWorkout.workoutEvents` for `.segment` events with metadata `RunalystSegmentRole == "primer"` once at insertion; `refreshWorkoutMetrics` preserves the field.
- `TelemetrySliceCore` (pure) slices buckets by offset interval; `DrillExecutionScorecard`, `DrillIntervalEvaluator`, `RunRecord.prescribedDrillName`, and `SessionSynthesisEngine` use the primer slice when the field is set, otherwise the existing `<= 1200s` / `<= 1320s` rules.

### D7. Live Activity
`WatchLiveRunSnapshot` gains optional `segmentTitle`, `segmentIndexLabel`, `segmentRemainingSeconds`; `RunalystTrackActivityAttributes.ContentState` and the widget render them. Updates only on segment change plus the existing cadence.

## Edge Cases
- Main run done first, primer later: plan contains only the primer segment.
- Primer only / main run only / rest day / `.completedToday`: CTA hidden or adapted.
- Midnight crossing mid-run: the attached plan keeps running; a new day's context is ignored while a workout is active.
- Mismatched phone/watch builds: optional fields + `schemaVersion` fall back to legacy single-intent behavior.
- Workout ended mid-primer: the partial `.segment` event is still written.

## Risks / Trade-offs
- Removing WorkoutKit drops native Workout app users; accepted because `RunalystWatch` installs automatically with the iPhone app.
- `startWatchApp` cannot wake a locked Watch; mitigated by always publishing the plan first and clear CTA feedback.
- No `RunalystWatch` test target: all state logic lives in Core with unit tests; Watch is verified with an on-device checklist.

## Diagnosis Findings
- **Instrumented Build Deployed:** `os_log` tracing (`com.runalyst.app`) is active on `Joshua’s iPhone` (`com.runalyzer.Runalyzer` v2.8.0 b11) and `Joshua’s Apple Watch`.
- **Silent Nudges (Code-Verified & Field-Consistent):**
  1. `RunalystWatchAppDelegate.handle(_:)` passes `intent: nil` when woken by `HKHealthStore.startWatchApp`, and `WorkoutManager` never reads `DrillScheduleCore` (so a 7m primer is an unguided free run).
  2. `AdaptivePacingCore` enforces a 120s calibration blackout and returns `nil` for cadence/pace drift whenever `currentTargetCadenceSPM == nil` or `currentTargetPaceSecondsPerKm == nil`, while `WatchMetricsView` has `subtitle: nil` on Heart Rate.
- **Audio Ducking (Code-Verified & Field-Consistent):**
  1. `CompanionVoiceRelay.speakIfHeadphonesConnected` calls `audioSession.setCategory(..., options: [.duckOthers, ...])` unconditionally before checking `hasHeadphones`.
  2. `CompanionVoiceRelay.handleUtteranceCompleted` uses `ObjectIdentifier(utterance)` and `try? audioSession.setActive(false, options: .notifyOthersOnDeactivation)` with no retry on busy, and `FeedbackDispatcher` configures `.duckOthers` on Watch even when relaying to iPhone and swallows `AVAudioSessionErrorCodeIsBusy` with `try?`.
- **Conclusion:** Proceed with D1–D7 (including D5 UUID-map + pending-count + 3x150ms busy-retry unducking and route-first category configuration), and verify live console output during Task 7.3 on-device checklist.
