## ADDED Requirements

### Requirement: Session Plan Payload With Drill Steps
The system SHALL represent today's prescribed session as an optional `SessionPlan` on `PacingSessionIntent`, containing ordered `PrescribedSegment` items (`role: .primer` or `.mainRun`), where a primer segment contains ordered `PrescribedStep` items derived from `DrillScheduleCore.schedule`, and every segment carries its target cadence, pace band, HR ceiling, and Core-formatted zone label computed on iPhone.

#### Scenario: Paired Cadence Pyramids and Zone 1 Recovery
- **WHEN** today's prescription is an uncompleted 7-minute `Cadence Pyramids` primer followed by a 20-minute `Zone 1 Recovery` main run
- **THEN** `sessionPlan` contains segment 0 (`.primer`, 420s, steps matching `DrillScheduleCore.schedule` with per-step cadence targets) followed by segment 1 (`.mainRun`, 1200s, pace band, HR ceiling, zone label)

#### Scenario: Primer Already Completed
- **WHEN** today's primer is complete and only the main run remains
- **THEN** `sessionPlan` contains only the `.mainRun` segment

#### Scenario: Legacy Payload
- **WHEN** a Watch build decodes a `PacingSessionIntent` without `sessionPlan`
- **THEN** decoding succeeds with `sessionPlan == nil` and the Watch runs the legacy single-intent behavior

### Requirement: Prescribed Plan Precedence Over Adaptive Micro-Blocks
While a `SessionPlan` is attached, `AdaptivePacingCore` SHALL source targets from the active prescribed segment/step, SHALL NOT open upward adaptive blocks (`cadenceReset`, `thresholdSurge`), and MAY overlay only downward safety blocks (`effortEase`, `cooldownFloor`) during a `.mainRun` segment.

#### Scenario: Threshold Surge Suppressed
- **WHEN** a plan is attached and conditions would otherwise open a `thresholdSurge` block
- **THEN** no upward adaptive block opens and segment targets remain in force

### Requirement: Continuous Pause-Aware Segment and Step Execution
`AdaptivePacingCore` SHALL advance through steps and segments inside one continuous `HKWorkoutSession` using active (non-paused) time, call `preArmEntrainerForPhaseTransition` on each step change, and emit `PacingEvent.stepTransition`, `.segmentTransition`, and `.sessionPlanComplete`.

#### Scenario: Pyramid Step Change
- **WHEN** a primer work step ends and the next step has a different cadence target
- **THEN** Core switches `currentTargetCadenceSPM`, pre-arms the metronome burst, and emits `stepTransition`

#### Scenario: Primer to Main Run
- **WHEN** segment 0 accumulates 420 active seconds
- **THEN** Core switches to segment 1 targets, emits `segmentTransition`, and the `HKWorkoutSession` continues

#### Scenario: Paused Mid-Segment
- **WHEN** the runner pauses for 60 seconds during segment 0
- **THEN** segment and step countdowns do not advance during the pause

#### Scenario: Plan Complete
- **WHEN** the final segment reaches `0:00`
- **THEN** Core emits `sessionPlanComplete` and keeps recording in an open-ended state until the runner ends the workout

### Requirement: Runner Segment Control
`RunalystWatch` SHALL provide a 44pt "Skip to Main Run" control during a primer segment, invoking `AdaptivePacingCore.skipToNextSegment()`, and ending the workout early SHALL still record the partial primer boundary.

#### Scenario: Skip Primer
- **WHEN** the runner taps "Skip to Main Run" at 4:00 of the primer
- **THEN** Core advances to segment 1 immediately and `WorkoutManager` records the segment boundary at 4:00

### Requirement: Launch Hydration and Late Plan Attachment
`RunalystWatchAppDelegate.handle(_:)` SHALL start `WorkoutManager` with the cached valid-for-today intent and plan, and `AdaptivePacingCore.attachSessionPlan(_:)` SHALL accept a plan that arrives via `WCSession` after start, preserving baseline and elapsed time, only while segment 0 is still within its settle window.

#### Scenario: Context Arrives 5 Seconds After Launch
- **WHEN** the Watch starts from `startWatchApp` with no cached plan and the plan arrives 5 seconds later
- **THEN** the plan is attached and segment 0 begins without resetting the workout

### Requirement: Segment Boundary Workout Events
`WorkoutManager` SHALL add an `HKWorkoutEvent` of type `.segment` to `HKLiveWorkoutBuilder` for each completed or skipped segment, with metadata identifying the Runalyst segment role and drill id.

#### Scenario: Primer Segment Recorded
- **WHEN** the primer segment ends by timer or skip
- **THEN** a `.segment` event spanning the primer interval with `role = primer` metadata is added to the builder

### Requirement: Live Watch Display of Prescribed Targets
`WatchMetricsView`, `WatchTrackView`, `StartRunView`, and `PacingViewModel` SHALL render, from Core-formatted fields only: the ordered plan summary before start; segment title, remaining time, and `1/2 · Next: ...` from second 0 (not hidden by `BASELINE`); the HR zone label and ceiling under heart rate; the active cadence target; and a 3-4s banner on any segment, step, or nudge cue.

#### Scenario: Transition Banner
- **WHEN** `segmentTransition` to `Zone 1 Recovery` fires
- **THEN** the haptic plays and both live views show a 3-4s banner such as `Zone 1 Recovery · 20:00 · HR <= 138`

### Requirement: Live Activity Segment Step
`WatchLiveRunSnapshot` SHALL carry optional segment title, index label, and remaining time, and the iPhone Live Activity SHALL display them on the Lock Screen and Dynamic Island.

#### Scenario: Lock Screen During Main Run
- **WHEN** segment 1 of 2 is active
- **THEN** the Live Activity shows `2/2 Zone 1 Recovery` with its remaining countdown
