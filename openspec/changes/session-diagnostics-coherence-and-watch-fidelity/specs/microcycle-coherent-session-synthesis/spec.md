## MODIFIED Requirements

### Requirement: Physiological Trajectory, Limiter, and ACWR/Deload Wiring in Horizon Synthesis
`SessionHorizonCore.synthesizeHorizon` and `SessionSynthesisEngine` daily prescription synthesis SHALL both evaluate `SessionSynthesisCore.evaluate30DayTrajectory`, `SessionSynthesisCore.detectRecentLimiters`, and `BanisterReadinessCore` ACWR/deload status so Today's Session and the Upcoming Horizon never contradict Dashboard strain verdicts:
- When 30-day trajectory is `.easeUp` (`Cumulative Strain`) or deload is active, **both** Today's Session (`SessionSynthesisEngine`) and Upcoming Horizon (`SessionHorizonCore`) SHALL downgrade high-intensity `.zone4Tempo` / `.zone5Interval` quality sessions to `.zone2Base` or `.zone1Flush` recovery with trimmed duration (`15%–20%`).
- When `detectRecentLimiters` flags `hadExcessiveBounce` or `hadCadenceFade`, the next eligible aerobic/quality session SHALL attach `"Cadence Pyramids"` or `"Rhythm Intervals"`.
- Sparse data (`< 2` runs in either 15-day half-window), missing HR telemetry, or a `> 30` day layoff SHALL return `TrajectoryVerdict.insufficientData` (never `.stepItUp`).

#### Scenario: Overreaching 30-Day Trajectory Downgrades Both Today and Horizon Intensity
- **WHEN** `evaluate30DayTrajectory` returns `.easeUp` (causing Dashboard to display `"Cumulative Strain"` / `"Ease Up on Volume"`) and ACWR is `1.32` (below the `1.40` acute spike threshold)
- **THEN** `SessionSynthesisEngine` MUST NOT prescribe a quality Zone 4/Zone 5 workout such as `"10K Threshold Surges"` for Today
- **AND** Today's Session and Upcoming Horizon SHALL both downgrade to aerobic/recovery stimulus.

#### Scenario: Sparse Data, Missing HR, or Layoff Does Not False-Trigger Step-It-Up
- **WHEN** the runner has `0` runs in the older 15–30 day window, missing heart rate telemetry, or a `> 30` day layoff
- **THEN** `evaluate30DayTrajectory` SHALL return `.insufficientData` (never `.stepItUp`), and `synthesizeHorizon` SHALL hold baseline intensity conservatively.

## ADDED Requirements

### Requirement: Fitness-Anchored Training Zone Calculation
`TrainingZoneCore` SHALL derive the 5-zone anchor pace (`anchorPaceSecPerKm`) from the runner's demonstrated working quality/threshold fitness rather than an unfiltered 30-day all-run rolling average skewed slow by recovery jogs, warmups, and cadence drills.

#### Scenario: 10K Threshold Surges pace band reflects demonstrated tempo fitness rather than easy-run average
- **GIVEN** a runner whose 30-day all-run rolling average is `7:30/km` (`450 s/km`) due to easy/recovery runs, while recent steady/tempo working efforts demonstrate `6:15–6:31/km` (`375–391 s/km`)
- **WHEN** `TrainingZoneCore.resolveFitnessAnchorPace` computes the anchor for `TrainingZoneCore.calculateZones`
- **THEN** `zone4Threshold` SHALL align with demonstrated threshold capacity (faster than the `7:30/km` easy-weighted baseline, e.g., within physiological threshold bounds of recent tempo efforts)
- **AND** `SessionSynthesisEngine` and `WatchCalibrationBridge` MUST NOT prescribe `7:23–7:38/km` or lock Watch `targetPaceSecondsPerKm` at `7:40/km` for `"10K Threshold Surges"`.

#### Scenario: Fallback when no recent quality/tempo runs exist
- **GIVEN** a runner with only easy/recovery runs in the trailing 30 days and no tempo/interval/progression efforts
- **WHEN** `TrainingZoneCore.resolveFitnessAnchorPace` resolves the anchor pace
- **THEN** it SHALL apply a deterministic conservative offset faster than the easy-run average rather than treating the slow recovery average directly as Zone 4 threshold pace.

### Requirement: Structured Main Run Steps in SessionPlan
`SessionPlanCore` SHALL generate ordered `PrescribedStep` arrays for structured Main Run sessions (`"10K Threshold Surges"`, `"5K Rhythm Intervals"`, `"Tempo Surges"`, `"Lactate Threshold Tempo Surges"`) matching the exact warmup, work/recovery repeats, and cooldown geometry displayed in `WorkoutsView`.

#### Scenario: 10K Threshold Surges exports structured 4x (3m / 3m) Watch steps
- **WHEN** `SessionPlanCore.build` constructs segment `.mainRun` for `"10K Threshold Surges"` (`35 min`: `4m in • 4x (3m / 3m) • 7m out`)
- **THEN** the `.mainRun` `PrescribedSegment.steps` SHALL contain: a 240s warmup step, 4 alternating pairs of 180s threshold surge and 180s easy recovery steps, and a 420s cooldown step (never `steps: []`)
- **AND** each step SHALL carry step title, duration, and target cadence/zone metadata so Watch executes and surfaces active step progress throughout the Main Run.
