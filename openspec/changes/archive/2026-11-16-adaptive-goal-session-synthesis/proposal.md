## Why

A full-stack validation of `SessionSynthesisCore`, `SessionHorizonCore`, `SessionSynthesisEngine`, and their upstream/downstream integrations (`TrainingZoneCore`, `BanisterReadinessCore`, `AthleteCalibrationCore`, `DrillScheduleCore`, `WorkoutsView`, `UserProfileView`) revealed critical gaps preventing the engine from reliably guiding a runner to their goal:
1. **Static Goal & Frequency Templates**: `activeGoal` is a raw `String` with no target race date, target pace, or `TrainingPhase` (`base`, `build`, `peak`, `taper`, `recovery`); Half and Marathon share identical 14 km long runs; and `SessionHorizonCore` hardcodes 5–6 runs/week regardless of a runner's habitual frequency (`trailingWeeklyActiveDays`) or preferred schedule.
2. **Disconnected Physiological & Feedback Signals**: `evaluate30DayTrajectory`, `detectRecentLimiters`, `BanisterReadinessCore` ACWR/deload signals, `TrainingCorrection` subjective effort feedback, and `subjectiveDistress` are disconnected from horizon and/or daily synthesis.
3. **Downstream & Watch Integration Leaks**: `AthleteCalibrationCore.makeIntent` drops `prescribedDrillTitle`/`prescribedDrillId` and uses `cadenceFloor` instead of the adapted target cadence; `toPlannedSessionSpec()` leaks completed primer minutes into remaining duration; `WorkoutsView` hardcodes `cadenceFloor + 6`; and `PreRunDrill+WorkoutPlan.swift` duplicates interval geometry instead of binding to `DrillScheduleCore`.
4. **Correctness & Edge-Case Bugs**: Unbounded cardiac drift lookback in `SessionSynthesisEngine` (a 10-day-old drift forces Zone 1 today), `paceBand = nil` on non-Base templates, `evaluate30DayTrajectory` false `.stepItUp` on sparse/layoff data, `evaluateSteadyStateSplitDrift` accepting severe walking deceleration, `resolveDynamicMaxHeartRate` off-by-one `zone3Ceiling` naming, and `calibratedCeilings` discarding valid profiles with `maxHR < 170.0`.

## What Changes

- **Goal-Progressive Periodization & Frequency Adaptation (`RunalystCore` + `UserProfileView`)**:
  - Extend `AthleteSynthesisContext` with `targetDate: Date?`, `targetDistanceKm: Double?`, `targetPaceSecPerKm: Double?`, `targetDaysPerWeek: Int?`, `preferredLongRunWeekday: Int?`, and `subjectiveDistress: Bool`.
  - Add `TrainingPhase` (`base`, `build`, `peak`, `taper`, `recovery`) and `progressiveLongRunKm` in `RunalystCore`, separating Half (12–21 km) from Marathon (14–32 km), adapting weekly run frequency (`3`–`6` days/week) to `targetDaysPerWeek ?? inferredWeeklyFrequency`, and scaling quality/recovery durations by phase and experience.
  - Add `@AppStorage` goal-metadata keys (`targetRaceDateTimestamp`, `targetFinishTimeSeconds`, `targetDaysPerWeek`, `preferredLongRunWeekday`) and lightweight pickers in `UserProfileView`.
  - Add `"Marathon"` and `"Fun"` handling and optional goal-pace bridging in `TrainingZoneCore.calculateZones`.
- **Physiological, Feedback & Horizon Wiring (`RunalystCore` + `SessionSynthesisEngine`)**:
  - Wire `evaluate30DayTrajectory`, `detectRecentLimiters`, and `BanisterReadinessCore` deload/ACWR state into `SessionHorizonCore.synthesizeHorizon` (including missed-day mid-week long-run/quality rebalancing).
  - Bound cardiac drift lookback in `SessionSynthesisEngine` to a 48-hour recency window (fixing the 10-day-old drift bug), wire cumulative multi-session daily load into `synthesizeTomorrowPrescription`, and incorporate recent `TrainingCorrection` ("too hard" / pain) and `subjectiveDistress` signals.
  - Populate `paceBand` on all `templateSessionForWeekday` goals (not only `"Base Building"`).
- **Edge-Case & Calibration Safety Fixes (`RunalystCore` + `SessionSynthesisEngine`)**:
  - Add `TrajectoryVerdict.insufficientData` for sparse/missing-HR/layoff (`> 30d`) windows; bound `evaluateSteadyStateSplitDrift` deceleration to `[-5.0, +25.0] s/km`; rename `resolveDynamicMaxHeartRate` parameters (`zone4TempoCeiling`, `zone5IntervalCeiling`); and remove the `profile.maxHR >= 170.0` discard guard in `calibratedCeilings`.
- **Downstream Watch, WorkoutKit & Hollow View Alignment**:
  - Fix `toPlannedSessionSpec()` / `plannedSession(on:)` to report `remainingDurationMinutes` when `completedPrimerRun != nil`.
  - Preserve `prescribedDrillTitle`, `prescribedDrillId`, and adapted target cadence in `AthleteCalibrationCore.makeIntent` so `WatchCompanionStateCore.headerTitle` displays the prescribed drill.
  - Bind `WorkoutsView` target cadence to `SessionSynthesisCore` (`targetCadenceBand`) and bind `PreRunDrill+WorkoutPlan.swift` phase geometry to `DrillScheduleCore.schedule`.
  - Respect `preferredWorkoutIsIndoor` in `PreRunDrill` construction instead of hardcoding `isIndoor: false`.
- **Comprehensive Core & Foundry Test Coverage**:
  - Expand `SessionSynthesisCoreTests.swift` and `SessionSynthesisEngineTests.swift` to cover all new periodization, frequency adaptation, Watch intent, primer-remaining duration, bounded drift, and edge-case behaviors.

## Capabilities

### New Capabilities
- `goal-progressive-periodization`: Deterministic `TrainingPhase` resolution (`base`, `build`, `peak`, `taper`, `recovery`), distinct Half vs. Marathon long-run progression, habitual/target weekly frequency adaptation (`3`–`6` days/week), goal-pace zone bridging, and `UserProfileView` goal timeline/frequency settings.

### Modified Capabilities
- `microcycle-coherent-session-synthesis`: Wire 30-day trajectory, recent limiters, ACWR/deload, `TrainingCorrection` effort feedback, cumulative multi-session fatigue, `subjectiveDistress`, and `preferredWorkoutIsIndoor` into horizon and daily synthesis; fix unbounded cardiac drift lookback, missing `paceBand`, completed-primer duration leak, `WatchCompanionStateCore` dropped drill identity, `WorkoutsView`/`PreRunDrill` geometry duplication, and Core edge-case bugs.

## Impact & Air-Gap Assessment

- **Architectural Boundaries Touched**:
  - **RunalystCore (Sans-I/O Core)**: `SessionSynthesisCore.swift`, `SessionSynthesisCore+Load.swift` (new companion), `SessionHorizonCore.swift`, `TrainingZoneCore.swift`, `AthleteCalibrationCore.swift`. Zero Apple frameworks and zero `Date()` / `Calendar.current`.
  - **Runalyst Foundry (Adapters & Views)**: `SessionSynthesisEngine.swift` (thinned Hollow Adapter), `PreRunDrill+WorkoutPlan.swift`, `WorkoutsView.swift`, `UserProfileView.swift` (all views strictly Hollow Renderers over Core properties).
- **CONSTITUTION & Assay Compliance**: Verified via `./assay.sh` (Air-Gap, SwiftLint `--strict`, Grounded Voice lexicon, and `RunalystCoreTests`).
