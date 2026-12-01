## ADDED Requirements

### Requirement: Watch Primer Target Cadence Metadata & Per-Rep Evaluation Fidelity
When `RunalystWatch` records a `.segment` workout event for a primer segment, `WorkoutManager` SHALL attach the prescribed target cadence band (`RunalystTargetCadence`), and `HealthKitManager` / `WorkoutBridge` / `DrillEvaluationCore` SHALL evaluate execution against that exact target while populating per-rep pace and duration telemetry.

#### Scenario: Watch-launched Cadence Pyramids grades against prescribed 152-158 SPM band
- **GIVEN** `Cadence Pyramids` was prescribed with target cadence `152–158 SPM` (`152-158`) and launched directly on Apple Watch with reps averaging `147`, `154`, `151`, and `155 SPM`
- **WHEN** `WorkoutManager` writes the primer `.segment` event and iPhone ingests `HKWorkout`
- **THEN** event metadata SHALL include `"RunalystTargetCadence": "152-158"`, `RunRecord.framboiseTags` SHALL include `"drillTarget:152-158"`, and Rep 3 (`151 SPM`) SHALL be graded a miss (`2/4` reps hit) rather than falling back to `150 SPM` (`3/4` reps hit).

#### Scenario: Tier 3 waveform evaluation populates per-rep pace and duration
- **GIVEN** a Watch-recorded primer with a single `.segment` boundary and no per-rep `HKWorkoutActivity` objects falls back to Tier 3 waveform evaluation (`DrillEvaluationCore.evaluateFromWaveform`)
- **WHEN** `DrillIntervalRepCore` reps are built from matched work/recovery bucket ranges
- **THEN** `durationSeconds`, `workPaceSecondsPerKm`, and `recoveryPaceSecondsPerKm` SHALL be computed from the corresponding buckets rather than remaining `nil` and serializing empty `:::` segments in `drillRepDetails`.

### Requirement: Telemetry-Grounded Ground Contact & Vertical Oscillation AI Directives
`PhysiologicalDiagnosisCore` and `RunAnalyzerActor` SHALL gate all ground-contact-time (GCT) and vertical-oscillation coaching directives on real sensor availability, ensuring the on-device LLM never fabricates foot-strike/GCT critiques when wrist-only indoor telemetry lacks GCT/oscillation sensors.

#### Scenario: Wrist-only indoor run with improved cadence receives no GCT critique
- **GIVEN** a wrist-only indoor run (`dataSource == "wrist"`, `groundContactTime == nil`, `verticalOscillation == nil`, `strideLength == nil`) whose working cadence (`151.7 SPM`) is `+3.3 SPM` above the runner's 30-day baseline (`148.5 SPM`) but below the `154 SPM` height floor
- **WHEN** `RunAnalyzerActor` constructs `cadenceContext` and `directiveContext`
- **THEN** `RunAnalyzerActor` MUST NOT inject `"prolonged ground contact"`, `"longer ground contact"`, or a synthetic `9.5 cm` oscillation default into the LLM prompt
- **AND** any cadence-floor coaching cue SHALL reference step rate / turnover mechanics without claiming unmeasured ground contact duration.

### Requirement: Non-Truncating Primer Interval Summary Copy
`DrillScheduleCore+Breakdown` (`shortWorkSummary`) and `DrillPrimerCardView` (`MiniStatTile`) SHALL format compact interval copy without clipping inside 2-column grid tiles on iPhone portrait width.

#### Scenario: Indoor Cadence Pyramids INTERVALS tile renders without ellipsis truncation
- **GIVEN** an indoor `Cadence Pyramids` 10-minute primer (`4x` `30s` work with `5s` ramp lead-in)
- **WHEN** `DrillPrimerCardView` renders the `INTERVALS` `MiniStatTile`
- **THEN** `shortWorkSummary` SHALL return concise copy (`"4x 30s"`) without trailing ellipsis truncation (`"4x 30s (+5s ra..."`), while `preciseStructureSummary` and the phase bar retain full ramp detail (`"4x (5s ramp + 30s / 40s)"`).
