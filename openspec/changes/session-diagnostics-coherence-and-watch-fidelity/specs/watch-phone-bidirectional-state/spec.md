## MODIFIED Requirements

### Requirement: Preference Synchronization (Phone <-> Watch)
`WatchPacingContext` SHALL synchronize `useMetricSystem` and `watchVoiceCuesEnabled` alongside `isIndoorPreferred`, `profile`, and `intent` from iPhone to Apple Watch, SHALL persist the latest published context on iPhone across process restarts, and SHALL hydrate Watch `requestContextSync` replies from persisted `MacroProfile` and today's run completion state rather than sending uncalibrated fallback defaults.

#### Scenario: Unit preference change syncs immediately to Watch
- **GIVEN** the runner toggles `Unit System` (`useMetricSystem`) in iOS `SettingsView`
- **WHEN** `WatchCalibrationBridge.shared.sendPacingContext(...)` runs
- **THEN** the encoded `WatchPacingContext` carries the updated `useMetricSystem` flag
- **AND** `WatchContextStore` persists `useMetricSystem` to Watch `UserDefaults.standard` upon receipt in `didReceiveApplicationContext` or `didReceiveMessage`.

#### Scenario: Watch pulls latest context on StartRunView appear after iPhone cold wake
- **GIVEN** iPhone `WatchCalibrationBridge` has restarted in the background with `lastPublishedContext == nil` in memory, while persisted `MacroProfile` and today's completed run state (`isTodayCompleted == true`) exist on disk
- **WHEN** `WatchContextStore.shared.requestLatestContextIfNeeded()` sends `WatchRemoteCommand.requestContextSync`
- **THEN** iPhone restores the persisted context or hydrates `WatchPacingContext` from persisted `MacroProfile` and today's completion state
- **AND** iPhone MUST NOT overwrite Watch cache with `profile.isFallback == true`, bare `.steady` intent, and `isTodayCompleted == false` when calibrated data exists.

### Requirement: Live Watch Workout Mirroring on iPhone
Active Watch workouts and post-run debriefs SHALL be represented by pure `Codable` `WatchLiveRunSnapshot` payloads streamed from Watch to iPhone and exposed cleanly on `@Observable WatchCalibrationBridge`, with active-segment header coherence and contradiction-free status badges.

#### Scenario: Watch publishes phase and metric snapshots to iPhone
- **GIVEN** a workout starts, transitions phases (`.calibrating`, `.running`, `.surge`, `.recover`, `.paused`), or finishes (`.completed`) in `WorkoutManager`
- **WHEN** `WatchContextStore.shared.publishLiveSnapshot(...)` is invoked
- **THEN** `WatchContextStore` updates `applicationContext` and transmits interactively via `sendMessage` when reachable (and `transferUserInfo` upon `.completed` with `WatchRunDebrief` attached)
- **AND** iPhone `WatchCalibrationBridge` updates `latestWatchSnapshot` and `latestCompletedDebrief` reactively on `@MainActor`.

#### Scenario: Active Main Run segment replaces Primer header title on Live Companion Card
- **GIVEN** a combined workout has progressed past segment 0 (`Cadence Pyramids`) into segment 1 (`segmentTitle == "10K Threshold Surges"`) at `33:02`
- **WHEN** `WatchLiveRunSnapshot.headerTitle` is evaluated while active
- **THEN** `headerTitle` SHALL return `"10K Threshold Surges"` (the active segment title) rather than remaining stuck on `prescribedDrillTitle` (`"Cadence Pyramids"`).

#### Scenario: Watch finishes run and surfaces debrief on iPhone Dashboard
- **GIVEN** the runner taps End Run on Apple Watch producing a `WatchRunDebrief`
- **WHEN** iPhone receives the `.completed` `WatchLiveRunSnapshot`
- **THEN** `WatchLiveCompanionBannerView` on `DashboardView` displays the 3-bullet "Coach's Takeaway" (`Adaptations`, `Efficiency Score`, `Form Insight`) until dismissed and allows triggering HealthKit sync.

## ADDED Requirements

### Requirement: Indoor, Recovery, and Completed Deviation Suppression
`AdaptivePacingCore` and `WatchCompanionStateCore` SHALL suppress pace deviation warnings (`"Too Slow"`, `"Too Fast"`) whenever belt/GPS pace alerts are invalid or safety recovery takes precedence.

#### Scenario: Indoor run in Protecting Zone / EASE EFFORT suppresses Too Slow
- **WHEN** `location == .indoor`, OR `state == .recover`, OR `activeBlock.kind == .effortEase`
- **THEN** `PacingDisplayState.deviationTitle` SHALL be empty (`""`) and `WatchLiveCompanionBannerView` MUST NOT display `"Too Slow"` or `"Too Fast"` alongside `"Protecting Zone"` or `"EASE EFFORT"`.

#### Scenario: Completed snapshot clears live deviation and announces Completed for VoiceOver
- **WHEN** a workout transitions to `phase == .completed`
- **THEN** `WatchLiveRunSnapshot` SHALL clear `deviationTitle` (`""`), `LiveTrackCalculator.buildAccessibilitySummary` SHALL prefix `"Completed."` rather than `"Paused."`, and `TelemetryEngine.finalizeTrackSnapshot` SHALL distinguish completion from mid-run pause while still halting avatar stride animation.

### Requirement: Coherent Debrief Cadence Semantics
`WatchRunDebriefCore` SHALL eliminate unexplained contradictions between the summary `averageCadenceFormatted` metric and the `formInsightBullet` narrative.

#### Scenario: Combined or warmup/cooldown run debrief cadence consistency
- **GIVEN** a 45:06 session whose all-tick session average (`>= 80 SPM`) is `134 SPM` while its working main-run running average (`>= 130 SPM`) is `153 SPM`
- **WHEN** `WatchRunDebriefCore` builds the completed debrief
- **THEN** the primary summary cadence metric and `formInsightBullet` SHALL both report working/running cadence (`153 SPM`) OR explicitly qualify session-wide vs running cadence so two contradictory bare SPM numbers (`134 SPM` vs `153 SPM`) are never presented without context.
