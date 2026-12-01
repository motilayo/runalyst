## ADDED Requirements

### Requirement: Diagnosed Root Cause Before Fix
The change SHALL begin with an on-device diagnosis of the silent-nudge run, recording which app captured the workout, whether a valid-for-today `WatchPacingContext` was cached, whether targets were `nil`, and whether the run was indoor, and the confirmed cause SHALL be covered by a regression test.

#### Scenario: Diagnosis Recorded
- **WHEN** Task 0 completes
- **THEN** the confirmed cause is written to `design.md` under Diagnosis Findings and mapped to a regression test

### Requirement: Lag-Aware Prescribed Nudging
With a `SessionPlan` attached, `AdaptivePacingCore` SHALL evaluate cadence cues after a 15-second settle window per segment, and SHALL evaluate HR-ceiling cues only after a 90-second cardiac-lag grace at the start of each segment, instead of the 120-second unprescribed calibration blackout.

#### Scenario: Low Cadence in Minute 1
- **WHEN** the runner holds cadence below the step target beyond the settle and debounce windows in the first minute
- **THEN** a cadence cue fires

#### Scenario: HR Above Ceiling Right After Pyramid
- **WHEN** segment 1 (`Zone 1 Recovery`) starts with HR above its ceiling
- **THEN** no HR-ceiling cue fires during the first 90 seconds of the segment, and one fires if HR remains above the ceiling after the grace and debounce windows

### Requirement: Indoor HR and Cadence Nudges Preserved
Indoor pace-drift suppression SHALL NOT suppress HR-ceiling or cadence cues.

#### Scenario: Treadmill Overshoot
- **WHEN** an indoor runner exceeds the segment HR ceiling after the grace window
- **THEN** a recovery cue fires even though pace drift is suppressed

### Requirement: Haptics Independent of Audio Route
`FeedbackDispatcher` SHALL play a distinct Watch haptic for step, segment, plan-complete, drift, and split events regardless of headphone or companion availability, and spoken cues SHALL respect `watchVoiceCuesEnabled`.

#### Scenario: No Headphones
- **WHEN** a segment transition fires with no audio route
- **THEN** the Watch haptic still plays
