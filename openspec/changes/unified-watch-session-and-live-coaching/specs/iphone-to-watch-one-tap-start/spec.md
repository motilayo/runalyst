## ADDED Requirements

### Requirement: RunalystWatch Is the Only Launch Path
The iPhone app SHALL start runs exclusively through `RunalystWatch` (`WatchCalibrationBridge` context publish + `HKHealthStore.startWatchApp`) and SHALL NOT schedule workouts into Apple's Workout app via WorkoutKit `WorkoutScheduler`.

#### Scenario: Drill Readout Start
- **WHEN** the runner starts a drill or session from any iPhone surface (`WorkoutsView`, `PrescribedSessionCardView`, `DrillInterstitialReadoutView`, `DrillsLibraryView`, `DashboardView`)
- **THEN** no `WorkoutScheduler.schedule` call is made and only `RunalystWatch` is launched

#### Scenario: One-Time Cleanup of Legacy Scheduled Plans
- **WHEN** the updated app launches for the first time
- **THEN** it calls `WorkoutScheduler.shared.removeAllWorkouts()` once, gated by a persisted flag, and never again

### Requirement: One-Tap Start Today's Session With Launch Feedback
On a `.preRun` day, `PrescribedSessionCardView` / `WorkoutsView` SHALL show a primary "Start Today's Session" control that publishes the current `sessionPlan`, calls `startWatchApp`, and reflects launch state: Sending, Started on Watch, or a recoverable failure prompting the runner to open Runalyst on the Watch.

#### Scenario: Successful Launch
- **WHEN** the runner taps "Start Today's Session" and `startWatchApp` succeeds
- **THEN** the control shows "Started on Watch"

#### Scenario: Watch Locked or Unreachable
- **WHEN** `startWatchApp` returns an error
- **THEN** the control shows a non-blocking message to open Runalyst on the Watch, and the plan remains published so opening the Watch app shows it ready

#### Scenario: Nothing to Start
- **WHEN** today is a rest day or `.completedToday`
- **THEN** the control is hidden

### Requirement: Always-Current Watch Context and Cache Keys
`WatchCalibrationBridge.publishContext` SHALL include today's `sessionPlan` on every `DailyTrainingState` evaluation; `DailyTrainingStateStore.CacheKey` SHALL include `targetRaceDateTimestamp`, `targetFinishTimeSeconds`, `targetDaysPerWeek`, and `preferredLongRunWeekday`; and `WorkoutsView.refreshable` SHALL invalidate the store and re-publish context after sync.

#### Scenario: Pull to Refresh With No New Runs
- **WHEN** the runner pulls to refresh in `WorkoutsView` and no new workout is ingested
- **THEN** the daily state is recomputed and the Watch context is re-published
