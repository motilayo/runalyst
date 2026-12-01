# microcycle-coherent-session-synthesis Specification

## Purpose
Coherent, physiologically wired daily and multi-day microcycle session synthesis across `RunalystCore` and `Runalyst` Foundry.

## Requirements

### Requirement: Steady-State Cardiac Drift Filtering Without False-Positive Ping-Pong
The system SHALL only infer split-based cardiac drift (`inferredCardiacDrift`) on continuous aerobic/steady workouts within the **last 48 hours** (never on structured interval/tempo surge workouts, and never from stale runs > 48 hours old) and SHALL require a meaningful steady-pace heart rate rise (`>= 12 BPM` across steady mid-to-late splits after warmup, with `paceDelta` bounded to `[-5.0, +25.0] s/km` so severe walking deceleration is excluded) before flagging acute cardiac drift, using the actual measured `hrRise` rather than inflating minor rises (`5 BPM`) to a hardcoded `18 BPM`.

#### Scenario: Structured Interval Workout Does Not Trigger False Cardiac Drift Penalty
- **WHEN** a runner completes a structured interval or threshold surge session (`runType == "Intervals"` or `"Tempo"`, or containing `>= 3` work/recovery surge cycles) where heart rate rises from warmup (`106 BPM`) to later surges (`167 BPM`)
- **THEN** `SessionSynthesisEngine` MUST NOT flag false-positive aerobic cardiac drift on that session or force an automatic `Zone 1 Active Recovery Flush` penalty the next day unless explicit fatigue tags, subjective distress, or high workload (`ACWR >= 1.35`) are present

#### Scenario: Normal 5-8 BPM Aerobic Warmup-to-Steady Rise
- **WHEN** a runner completes a continuous aerobic run where split heart rate rises by `5-8 BPM` from the first kilometer (cardiac warmup lag) to the final kilometer at steady pace without explicit `"Cardiac Drift"` tags
- **THEN** the engine SHALL NOT inflate `driftBPM` to `18 BPM` or lock the runner into a 2-day ping-pong loop between `Zone 1 Active Recovery Flush` and `10K Threshold Surges`

#### Scenario: Stale Cardiac Drift Older Than 48 Hours Does Not Force Recovery Today
- **WHEN** the runner's most recent run was 5–10 days ago and exhibited cardiac drift, with no runs in the last 48 hours
- **THEN** `SessionSynthesisEngine` SHALL NOT trigger an acute cardiac-drift Zone 1 recovery downgrade today

#### Scenario: Severe Walking Deceleration Does Not Register as Steady-State Cardiac Drift
- **WHEN** a runner's final split pace slows by `> 25.0 s/km` compared to the baseline split (e.g., `+60.0 s/km` walk break) while heart rate rises by `>= 12 BPM`
- **THEN** `SessionHorizonCore.evaluateSteadyStateSplitDrift` SHALL return `nil` rather than classifying severe deceleration as steady-state cardiac decoupling

### Requirement: Multi-Stimulus Microcycle Variety and Horizon Alignment
When readiness is productive and no recent quality stimulus was completed in the last 48 hours, `SessionSynthesisEngine` and `SessionHorizonCore` SHALL rotate quality and aerobic sessions across the training week, populate `paceBand` across **all** goal templates (not only `"Base Building"`), and align `plannedSession(on:)` day offsets accurately when today's workout is completed.

#### Scenario: Completed Quality Session Followed by Productive Aerobic Base Progression
- **WHEN** a runner with a `10K Race` goal has already completed a quality interval/threshold session within the last 48 hours and readiness is normal (not acutely fatigued)
- **THEN** the engine SHALL prescribe a varied aerobic or progression session (`Easy Aerobic Base` or `Tempo Progression` / `Long Aerobic Endurance` on weekend long-run days) rather than repeating `10K Threshold Surges` back-to-back or forcing `Zone 1 Active Recovery Flush`

#### Scenario: Non-Base Goal Templates Populate Non-Nil Pace Band
- **WHEN** `templateSessionForWeekday` synthesizes a session for `"5K Race"`, `"10K Race"`, `"Half Marathon"`, or `"Marathon"`
- **THEN** `PlannedSession.paceBand` SHALL be populated from `SessionSynthesisCore.resolvePaceBand` rather than `nil`

#### Scenario: Tomorrow Horizon Offset Consistency After Completing Today's Run
- **WHEN** the runner completes today's workout (`.completedToday`) and inspects future days via `plannedSession(on:)`
- **THEN** `plannedSession(on:)` SHALL map calendar day offsets deterministically without off-by-one shifts caused by `startsAfterTomorrow`

### Requirement: Dynamic Heart Rate Ceilings and Experience-Scaled Quality Durations
The system SHALL compute heart rate ceiling strings (`maxHeartRate`) dynamically from the runner's `TrainingZoneCore` / `CalibratedZoneCeilings` boundaries using explicitly named parameters (`zone1Ceiling`, `zone2Ceiling`, `zone4TempoCeiling`, `zone5IntervalCeiling`) without off-by-one parameter aliasing, SHALL accept calibrated profiles regardless of `maxHR < 170.0` whenever `!profile.isFallback`, and SHALL scale quality/aerobic session durations by runner experience level and `TrainingPhase` while preserving default baseline expectations (`35 MIN` for Intermediate `10K` quality, `30 MIN` for Intermediate `5K` quality).

#### Scenario: Dynamic Zone Ceilings on Prescribed Sessions
- **WHEN** `SessionSynthesisEngine` or `SessionHorizonCore` generates a recovery, aerobic base, tempo, or threshold session
- **THEN** `maxHeartRate` SHALL reflect the athlete's calculated zone ceiling (`< zone1Ceiling BPM` for Zone 1 recovery, `< zone2Ceiling BPM` for Zone 2 aerobic, `< zone4TempoCeiling BPM` for Zone 4 tempo, `< zone5IntervalCeiling BPM` for Zone 5 intervals) rather than disconnected static string literals

#### Scenario: Older or Lower-MaxHR Calibrated Athlete Retains Personalized Ceilings
- **WHEN** a runner has a valid non-fallback `AthleteCalibrationCore` profile with `maxHR = 162.0 BPM`
- **THEN** `SessionSynthesisEngine.calibratedCeilings` SHALL return the calibrated `CalibratedZoneCeilings` rather than discarding them in favor of hardcoded 135/148/158/168 BPM defaults

### Requirement: Physiological Trajectory, Limiter, and ACWR/Deload Wiring in Horizon Synthesis
`SessionHorizonCore.synthesizeHorizon` SHALL evaluate `SessionSynthesisCore.evaluate30DayTrajectory`, `SessionSynthesisCore.detectRecentLimiters`, and `BanisterReadinessCore` ACWR/deload status and adapt the horizon accordingly:
- When 30-day trajectory is `.easeUp` or deload is active, high-intensity `.zone4Tempo` / `.zone5Interval` sessions SHALL be downgraded to `.zone2Base` and durations trimmed by 15%–20%.
- When `detectRecentLimiters` flags `hadExcessiveBounce` or `hadCadenceFade`, the next eligible aerobic/quality session SHALL attach `"Cadence Pyramids"` or `"Rhythm Intervals"`.
- Sparse data (`< 2` runs in either 15-day half-window), missing HR telemetry, or a `> 30` day layoff SHALL return `TrajectoryVerdict.insufficientData` (never `.stepItUp`).

#### Scenario: Overreaching 30-Day Trajectory Downgrades Horizon Intensity
- **WHEN** `evaluate30DayTrajectory` returns `.easeUp`
- **THEN** `synthesizeHorizon` SHALL downgrade scheduled Zone 4/Zone 5 sessions in the horizon to Zone 2 Easy Aerobic with reduced duration

#### Scenario: Sparse Data, Missing HR, or Layoff Does Not False-Trigger Step-It-Up
- **WHEN** the runner has `0` runs in the older 15–30 day window, missing heart rate telemetry, or a `> 30` day layoff
- **THEN** `evaluate30DayTrajectory` SHALL return `.insufficientData` (never `.stepItUp`), and `synthesizeHorizon` SHALL hold baseline intensity conservatively

### Requirement: Multi-Session Cumulative Load, Subjective Feedback, and Indoor Preference Wiring
`SessionSynthesisEngine` SHALL operate as a Hollow Adapter over `RunalystCore`:
- `evaluateDailyState` SHALL pass cumulative daily load (all `todayRuns`) into tomorrow's prescription synthesis rather than `primaryRun` alone.
- `evaluateDailyState` SHALL forward `subjectiveDistress` and recent `TrainingCorrection` effort/pain feedback into both daily prescription synthesis and `buildWatchReadinessHint`.
- `PreRunDrill` construction in `SessionSynthesisEngine` SHALL respect `preferredWorkoutIsIndoor` rather than hardcoding `isIndoor: false`.

#### Scenario: Double-Run Day Transfers Cumulative Fatigue to Tomorrow's Prescription
- **WHEN** a runner completes two sessions on the same day (e.g., 25 min morning run + 25 min evening run)
- **THEN** `synthesizeTomorrowPrescription` SHALL evaluate the combined daily duration and strain rather than `primaryRun` alone

#### Scenario: Indoor Treadmill Preference Propagates to Synthesized PreRunDrill
- **WHEN** `preferredWorkoutIsIndoor` is `true`
- **THEN** `SessionSynthesisEngine` SHALL construct `PreRunDrill` with `isIndoor: true`

### Requirement: Downstream Primer Duration, Watch Intent, and Drill Geometry Coherence
- When `completedPrimerRun` is attached to `PlannedSession`, `toPlannedSessionSpec()` and `plannedSession(on:)` SHALL expose `remainingDurationMinutes` rather than `totalDurationMinutes`.
- `AthleteCalibrationCore.makeIntent` SHALL preserve `prescribedDrillTitle`, `prescribedDrillId`, and adapted target cadence so `WatchCompanionStateCore.headerTitle` displays the prescribed drill name and Watch targets match the adapted band.
- `WorkoutsView` SHALL bind target cadence to `SessionSynthesisCore` (`targetCadenceBand`) rather than hardcoding `cadenceFloor + 6`, and `PreRunDrill+WorkoutPlan.swift` SHALL bind warmup/interval phase geometry to `DrillScheduleCore.schedule`.

#### Scenario: Completed Primer Subtracts Primer Minutes from Remaining Session Spec
- **WHEN** a runner has completed a 10-minute pre-run primer today ahead of a 35-minute main run
- **THEN** `toPlannedSessionSpec()` and `plannedSession(on:)` SHALL report `35` minutes remaining rather than `45` minutes

#### Scenario: Watch Intent Preserves Prescribed Drill Title
- **WHEN** `SessionSynthesisEngine` publishes a `PlannedSessionSpec` with `primerTitle = "Cadence Pyramids"`
- **THEN** `AthleteCalibrationCore.makeIntent` SHALL populate `prescribedDrillTitle = "Cadence Pyramids"` so `WatchCompanionStateCore.headerTitle` surfaces `"Cadence Pyramids"`
