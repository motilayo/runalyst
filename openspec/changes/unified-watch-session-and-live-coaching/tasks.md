# Tasks: Unified Watch Session, RunalystWatch-Only Launch, Live Nudge Reliability & Audio Unducking

## 0. Diagnosis (on connected iPhone 15 Pro + Apple Watch Series 11)

- [x] 0.1 `[Mid/Jnr | flash]` Add `os_log` instrumentation (Foundry only) to `WatchContextStore`, `WorkoutManager`, `TelemetryEngine` cue gating, `FeedbackDispatcher`, and `CompanionVoiceRelay` around every `setCategory` / `setActive` call.
- [x] 0.2 `[Staff/Lead | parent]` Analyze today's run (HK source app, cached context `validForDay`, nil targets, indoor flag) and a device repro of two KM announcements with music; record results in `design.md` Diagnosis Findings and adjust D5 if needed.

## 1. RunalystCore: Session Plan & Segment Engine

- [x] 1.1 `[Senior | pro]` Create `SessionPlanCore.swift` (`SegmentRole`, `PrescribedStep`, `PrescribedSegment`, `SessionPlan`, `makePlan` from `DrillScheduleCore.schedule` + `SessionSynthesisCore` + `TrainingZoneCore`), add optional `PacingSessionIntent.sessionPlan`, bump `WatchPacingContext.schemaVersion`, and delegate from `AthleteCalibrationCore.makeIntent`.
- [x] 1.2 `[Senior | pro]` Create `AdaptivePacingCore+PrescribedSegments.swift`: pause-aware `SessionPlanCursor`, step/segment/plan-complete events with `feedbackSpec` mappings, `preArmEntrainerForPhaseTransition` on step change, `skipToNextSegment()`, `attachSessionPlan(_:)`, precedence over upward adaptive blocks, 15s cadence settle + 90s HR grace, indoor pace-only suppression, and new `PacingDisplayState` segment/banner fields.
- [x] 1.3 `[Senior | pro]` Create `TelemetrySliceCore.swift` (pure offset-interval slicing) for primer/main-run evaluation.
- [x] 1.4 `[Mid/Jnr | flash]` Core tests: plan building (paired, primer done, legacy decode), step and segment transitions, pause freezing countdowns, skip, late attach, precedence, cadence settle vs HR grace, indoor HR cue, banner TTL, slicing.

## 2. Audio Session Fixes

- [x] 2.1 `[Senior | pro]` Rewrite `CompanionVoiceRelay` lifecycle: route check before category, UUID pending map, deactivate when idle, busy retry (3 x 150ms), logging; add a protocol seam and iOS unit tests.
- [x] 2.2 `[Senior | pro]` Fix `FeedbackDispatcher`: Watch session only for local speech, pending-count + busy-retry deactivation, haptics always dispatched, voice respects `watchVoiceCuesEnabled`.

## 3. RunalystWatch Wiring

- [x] 3.1 `[Senior | pro]` `RunalystWatchAppDelegate.handle(_:)` resolves cached intent/plan; `WatchContextStore` forwards late context to `WorkoutManager` -> `attachSessionPlan`; ignore new-day context while a workout is active.
- [x] 3.2 `[Senior | pro]` `WorkoutManager` / `TelemetryEngine`: forward pause state to Core, write `HKWorkoutEvent(.segment)` with `RunalystSegmentRole` / drill id metadata on segment end, skip, or early end, and dispatch new events to `FeedbackDispatcher`.
- [x] 3.3 `[Mid/Jnr | flash]` Add "Skip to Main Run" (44pt) to `WatchControlsView` during primer segments.

## 4. iPhone: Launch Path, Context & Cache

- [x] 4.1 `[Senior | pro]` Remove all WorkoutKit scheduling (`WorkoutBridge.scheduleDrill`, `PreRunDrill+WorkoutPlan.swift`, `autoSyncStaleWatchDrillIfNeeded`, scheduling in `DrillInterstitialReadoutView`, `DrillsLibraryView`, `DrillPrimerCardView`, WorkoutKit auth in `PermissionsSyncSectionView`, `WorkoutPlanTests`), add the one-time flag-gated `removeAllWorkouts()` cleanup, and make `launchWatchWorkout` return a result.
- [x] 4.2 `[Senior | pro]` `WatchCalibrationBridge.publishContext` always includes today's `sessionPlan`; extend `DailyTrainingStateStore.CacheKey` with goal timeline/frequency fields.
- [x] 4.3 `[Mid/Jnr | flash]` "Start Today's Session" CTA in `PrescribedSessionCardView` / `WorkoutsView` with Sending / Started on Watch / Open Runalyst on your Watch states, hidden on rest day and `.completedToday`; `WorkoutsView.refreshable` invalidates the store and re-publishes context.

## 5. Post-Sync Combined Workout Recognition

- [x] 5.1 `[Senior | pro]` Add optional `RunRecord.primerSegmentEndOffsetSeconds`, set once in `HealthKitIngestor` from primer `.segment` events, preserved by `refreshWorkoutMetrics`.
- [x] 5.2 `[Senior | pro]` Use `TelemetrySliceCore` in `DrillExecutionScorecard`, `DrillIntervalEvaluator`, `RunRecord.prescribedDrillName`, and `SessionSynthesisEngine` when the field is set; keep duration rules otherwise.
- [x] 5.3 `[Mid/Jnr | flash]` Foundry tests: combined 27-min run -> `.completedToday` with primer scorecard from first 420s; workout without events unchanged; refresh preserves field.

## 6. Display Polish (Hollow Views)

- [x] 6.1 `[Mid/Jnr | flash]` `StartRunView`: ordered plan summary (`7m Cadence Pyramids -> 20m Zone 1 Recovery`).
- [x] 6.2 `[Mid/Jnr | flash]` `WatchMetricsView` / `WatchTrackView`: segment title, remaining, `1/2 · Next:` from second 0 (not hidden by `BASELINE`), HR zone subtitle, active cadence target.
- [x] 6.3 `[Mid/Jnr | flash]` 3-4s banner overlay bound to `PacingDisplayState.bannerText` on both live views.
- [x] 6.4 `[Mid/Jnr | flash]` `WatchLiveRunSnapshot` optional segment fields -> `RunalystTrackActivityAttributes.ContentState` -> Lock Screen / Dynamic Island rendering.

## 7. Docs, Verification & Device Validation

- [x] 7.1 `[Mid/Jnr | flash]` Update `AGENTS.md` (remove WorkoutKit scheduling doctrine, update `<= 22 min` primer rule to segment-first) and `docs/` references.
- [x] 7.2 `[Mid/Jnr | flash]` Run `./assay.sh`, `swiftlint --strict`, iOS `xcodebuild test`, and the watchOS build; fix violations.
- [ ] 7.3 `[Staff/Lead | parent]` On-device checklist on iPhone 15 Pro + Watch Series 11: one-tap launch, locked-Watch fallback, pyramid step haptics, auto-transition banner, pause, skip, HR grace, music unducks after each KM, Live Activity segment step, post-sync `.completedToday` with primer scorecard.
- [x] 7.4 `[Scout | flash_lite]` `/opsx:verify` against all 5 delta specs.
