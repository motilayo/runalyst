# Technical Design: Adaptive Goal-Progressive Session Synthesis

## Context

A two-pass full-stack audit across `RunalystCore` (`SessionSynthesisCore`, `SessionHorizonCore`, `TrainingZoneCore`, `BanisterReadinessCore`, `AthleteCalibrationCore`, `DrillScheduleCore`) and `Runalyst` Foundry (`SessionSynthesisEngine`, `PreRunDrill+WorkoutPlan`, `WorkoutsView`, `UserProfileView`) identified four categories of gaps:
1. **Static Goal & Frequency Templates**: `activeGoal` is a raw `String` with no target race date/pace or `TrainingPhase` (`base`, `build`, `peak`, `taper`, `recovery`). Half and Marathon share identical 14 km long runs, `SessionHorizonCore` hardcodes 5–6 runs/week regardless of habitual frequency (`3`–`6` days/week), and `TrainingZoneCore.calculateZones` lacks `"Marathon"`/`"Fun"` and goal-pace bridging.
2. **Disconnected Signals & Feedback**: `evaluate30DayTrajectory`, `detectRecentLimiters`, `BanisterReadinessCore` ACWR/deload, `TrainingCorrection` subjective effort feedback, and `subjectiveDistress` are disconnected from horizon and/or daily synthesis.
3. **Correctness & Edge-Case Bugs**: Unbounded cardiac drift lookback (`$0.date < now` without a 48h window) in `SessionSynthesisEngine`, `paceBand = nil` on non-Base templates in `templateSessionForWeekday`, `evaluate30DayTrajectory` falling through to `.stepItUp` on sparse/layoff data, `evaluateSteadyStateSplitDrift` accepting severe walking deceleration, `resolveDynamicMaxHeartRate` off-by-one `zone3Ceiling` naming, and `calibratedCeilings` dropping valid profiles with `maxHR < 170.0`.
4. **Downstream & Hollow Adapter Leaks**: `SessionSynthesisEngine.swift` (1,734 LOC) retains inline domain math; `toPlannedSessionSpec()` / `plannedSession(on:)` leaks completed primer minutes; `AthleteCalibrationCore.makeIntent` drops `prescribedDrillTitle` and adapted cadence target; `WorkoutsView` hardcodes `cadenceFloor + 6`; and `PreRunDrill+WorkoutPlan.swift` duplicates interval geometry instead of binding to `DrillScheduleCore.schedule`.

## Goals / Non-Goals

**Goals:**
- Pure, deterministic `TrainingPhase` resolution, progressive Half vs. Marathon long-run scaling, and adaptive `3`–`6` day/week frequency scheduling in `RunalystCore`.
- Safe `TrainingZoneCore.calculateZones` support for `"Marathon"`, `"Fun"`, and capped (`<= 5%`) goal-pace bridging.
- Wire `evaluate30DayTrajectory`, `detectRecentLimiters`, and `BanisterReadinessCore` deload/ACWR state into `SessionHorizonCore.synthesizeHorizon`.
- Fix all edge-case bugs (48h bounded drift lookback, `TrajectoryVerdict.insufficientData`, split-drift `[-5.0, +25.0] s/km` bound, `resolveDynamicMaxHeartRate` parameter naming, `calibratedCeilings` `< 170` guard, non-Base `paceBand`, completed primer `remainingDurationMinutes`).
- Fix downstream Watch/WorkoutKit/View disconnects (`AthleteCalibrationCore.makeIntent`, `WorkoutsView`, `PreRunDrill+WorkoutPlan`, `UserProfileView` goal settings).
- Extract remaining domain math from `SessionSynthesisEngine.swift` into `RunalystCore` (`SessionSynthesisCore+Load.swift`).

**Non-Goals:**
- Introducing SwiftData schema migrations (goal timeline and frequency preferences are stored via `@AppStorage` / `UserDefaults` with safe `nil` defaults).
- Modifying orphaned `AnalystChatTools` (`GetTrainingScheduleTool`, etc.), which have no active caller.

## Decisions

### 1. Core-First Handshake: `TrainingPhase` & Extended `AthleteSynthesisContext` (`RunalystCore`)
- **Decision**: Add `public enum TrainingPhase: String, Sendable, Equatable { case base, build, peak, taper, recovery }` and extend `AthleteSynthesisContext` with defaulted optional fields:
  - `targetDate: Date? = nil`
  - `targetDistanceKm: Double? = nil`
  - `targetPaceSecPerKm: Double? = nil`
  - `targetDaysPerWeek: Int? = nil`
  - `preferredLongRunWeekday: Int? = nil`
  - `subjectiveDistress: Bool = false`
- **Pure Method**: `SessionSynthesisCore.resolveTrainingPhase(activeGoal:targetDate:now:runs:calendar:) -> TrainingPhase`:
  - `"Recovery"` / `"Injury"` -> `.recovery`
  - `targetDate` within `0...14` days of `now` -> `.taper`
  - `targetDate` within `15...35` days -> `.peak`
  - `targetDate` > 35 days (or `nil` with >= 6 runs in 30d) -> `.build`
  - `0`–`5` runs in 30d or >14-day layoff -> `.base`

### 2. Progressive Long Runs, Frequency Adaptation & Zone Bridging (`RunalystCore`)
- **Decision**: Add `SessionHorizonCore.progressiveLongRunKm(activeGoal:phase:runs:now:calendar:) -> Double` scaling `recentMaxKm * 1.10` (`* 0.65` in `.taper`) clamped per goal: `5K: [6, 10]`, `10K: [8, 14]`, `Half: [12, 21]`, `Marathon: [14, 32]`.
- **Weekly Frequency**: Add `SessionHorizonCore.effectiveWeeklyRunDays(targetDaysPerWeek:trailingActiveDays:) -> Int` clamped to `[3, 6]`. When `< 6`, `synthesizeHorizon` converts lowest-priority aerobic days into `.rest` while preserving 1 quality day, 1 long run (on `preferredLongRunWeekday`), and `effectiveDays - 2` easy base days.
- **TrainingZoneCore**: Add `"Marathon"` and `"Fun"` cases to `calculateZones(anchorPaceSecPerKm:activeGoal:targetPaceSecPerKm:)` and cap goal-pace bridging at `max(anchor * 0.95, targetPace)` for tempo/threshold bands.

### 3. Edge-Case Safety & Horizon Signal Wiring (`RunalystCore`)
- Add `TrajectoryVerdict.insufficientData` in `evaluate30DayTrajectory` when `recent.count < 2 || older.count < 2` (with HR > 0) or >30-day layoff.
- Bound `evaluateSteadyStateSplitDrift` to `paceDelta >= -5.0 && paceDelta <= 25.0`.
- Rename `resolveDynamicMaxHeartRate` parameters to `(zone:zone1Ceiling:zone2Ceiling:zone4TempoCeiling:zone5IntervalCeiling:)`.
- Wire `evaluate30DayTrajectory`, `detectRecentLimiters`, and `isDeloadActive: Bool` into `synthesizeHorizon` (downgrading Zone 4/5 to Zone 2 on `.easeUp` or deload, and attaching biomechanical primers on limiters).

### 4. Extracting Load Math & Fixing Foundry Leaks (`SessionSynthesisCore+Load.swift` + `SessionSynthesisEngine.swift`)
- Create `RunalystCore/Sources/RunalystCore/SessionSynthesisCore+Load.swift` with:
  - `hasRecentQualityStimulus(runs:withinHours:of:)`
  - `weeklyRunCountAndMinutes(runs:priorTo:calendar:)`
  - `cumulativeDailyLoad(runsOnDay:)` (total duration, max HR strain, combined fatigue)
  - `recentBoundedDriftRun(runs:withinHours:of:)` (strictly 48h window, fixing the 10-day-old drift bug)
- In `SessionSynthesisEngine.swift`:
  - Remove `&& profile.maxHR >= 170.0` in `calibratedCeilings`.
  - Populate `paceBand` in `templateSessionForWeekday` for all goals.
  - Use `remainingDurationMinutes` in `toPlannedSessionSpec()` and `plannedSession(on:)` when `completedPrimerRun != nil`.
  - Forward `subjectiveDistress`, recent `TrainingCorrection` effort/pain flags, and `preferredWorkoutIsIndoor` into synthesis and `PreRunDrill`.

### 5. Downstream Watch, WorkoutKit & UI Alignment
- `AthleteCalibrationCore.makeIntent`: Forward `prescribedDrillTitle` and `prescribedDrillId` from `PlannedSessionSpec` and compute `targetCadenceSPM` from `SessionSynthesisCore.targetCadenceBand` midpoint rather than raw `cadenceFloor`.
- `PreRunDrill+WorkoutPlan.swift`: Bind warmup/interval phase geometry directly to `DrillScheduleCore.schedule`.
- `WorkoutsView.swift` & `UserProfileView.swift`: Bind `WorkoutsView` cadence label to `SessionSynthesisEngine` / `SessionSynthesisCore.targetCadenceBand` (zero inline `cadenceFloor + 6`), and add `@AppStorage` goal timeline/frequency pickers to `UserProfileView`.

## Risks / Trade-offs
- **Existing Test Call Sites**: Adding `TrajectoryVerdict.insufficientData` and renaming `resolveDynamicMaxHeartRate` labels will require updating call sites in `SessionSynthesisEngineTests.swift`. -> Mitigation: Update all call sites and verify with `./assay.sh`.
- **iOS Simulator Test Hang**: Earlier `xcodebuild test` hung connecting to `iPhone 17`. -> Mitigation: Boot a simulator explicitly or test on `iPhone 18 Pro` during `/opsx:verify`.
