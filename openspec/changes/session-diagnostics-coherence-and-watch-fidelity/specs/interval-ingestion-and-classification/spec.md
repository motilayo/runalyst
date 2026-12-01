## MODIFIED Requirements

### Requirement: Structured Interval Walk Recovery Preservation
The system SHALL preserve intentional walking recovery intervals, warm-up/cool-down phases, and active running buckets experiencing brief wrist-glance cadence dips (`speedMetersPerSecond >= 2.2`) during workout ingestion and working-metrics computation, rather than stripping active segments and compressing workout duration or phase timelines.

#### Scenario: 35-Minute 10K Threshold Surges with Walk Recoveries
- **WHEN** a runner completes a 35-minute (`2100s`), `4.55 km` workout containing a 4-minute warm-up, `4 x (3-minute work surge at 5:22-5:29/km and 158-160 SPM paired with 3-minute walk recovery at 10:24-11:59/km and 114-124 SPM)`, and a 7-minute cool-down
- **THEN** the workout summary SHALL preserve the full `4.55 km` distance and `35:00` moving duration for ledger truth while exposing work-interval metrics (`158-160 SPM` work cadence, `5:22-5:29/km` work pace) for interval execution evaluation.

#### Scenario: Combined treadmill run with internal walk/ease breaks preserves active buckets
- **WHEN** a 45:06 (`2706s`), `5.75 km` combined treadmill workout includes a 10:00 primer, warmup, steady main running through `40:34` (`2434s`), brief internal ease/walk breaks, and a 4.5-minute cooldown
- **THEN** `FramboiseCore.filterRunningSamples` SHALL NOT hard-drop active running buckets whose speed is `>= 2.2 m/s` solely due to a transient wrist-glance cadence dip below `125 SPM`, and `RunalystWatch/WorkoutManager` SHALL explicitly request `.stepCount` HealthKit authorization.

#### Scenario: Unstructured Run with Traffic Stop
- **WHEN** a runner completes a continuous aerobic run containing an isolated stationary stop (`speed <= 0.5 m/s` or isolated walking break with `< 3` work/recovery cycles)
- **THEN** `FramboiseCore` SHALL continue to trim the isolated dead-stop bucket from working pace and cadence calculations.

### Requirement: Multi-Surge Interval Classification and Workout Linking
The system SHALL classify workouts exhibiting `>= 3` alternating work/recovery surge cycles (where work pace exceeds recovery pace by `>= 45 s/km` and work cadence is `>= 145 SPM`) as `"Interval"` or `"Tempo"` and link matching 35-minute `4 x 3m` sessions to `Tempo Surges` (`10K Threshold Surges`), while preventing steady/tempo main runs with uniform working pace (`paceCV < 0.10`) or indoor wrist-pace jitter from being misclassified as deterministic `"Intervals"` (`1.0`).

#### Scenario: 4x3m Threshold Surges Classification
- **WHEN** an ingested 35-minute indoor or outdoor run contains 4 work surges of ~3 minutes (`180s`) at `5:20-5:35/km` (`155-161 SPM`) separated by 3-minute walking recoveries (`10:00-12:00/km`, `110-125 SPM`)
- **THEN** `RunClassifierCore` and `IntervalSegmenterCore` SHALL classify the run as an interval/tempo session (never `"Easy Run"`) and evaluate execution against the interval/tempo target rather than the `Zone 2 Easy Base` ceiling.

#### Scenario: Steady indoor tempo main run is not promoted to deterministic Intervals (1.0)
- **WHEN** an indoor treadmill main run (sliced after `primerSegmentEndOffsetSeconds`) holds steady `~5:52–5:58/km` working pace with brief ease/walk transitions and CoreML predicts `"Tempo Run"` (`0.625`)
- **THEN** `TreadmillKinematicsCore.applyWristPaceSmoothing` SHALL propagate smoothed pace into `distanceMeters` (and `HealthKitManager.generateOverlappingWindows` SHALL preserve smoothed bucket pace rather than recomputing from raw unsmoothed `distanceMeters`), `RunClassifierCore` SHALL NOT emit `"Intervals"` across steady-variance windows, and `ModelManager` SHALL NOT override `"Tempo Run"` with deterministic `"Intervals"` (`1.0`).

## ADDED Requirements

### Requirement: Real-Timestamp Phase Segmentation Without Gap Compression
`IntervalSegmenterCore.segmentPhases` and `HealthKitManager` phase assembly SHALL compute every `IntervalPhaseSegment` `startSeconds` and `endSeconds` from actual workout-relative `bucket.timestamp` offsets rather than accumulating contiguous bucket durations from `0`.

#### Scenario: Internal trimmed gaps do not shift phase end timestamps left
- **GIVEN** a 45:06 (`2706s`) combined run whose main-run running phase continues until `40:34` (`2434s`), with brief dropped gaps between `14:30` (`870s`) and `40:34` (`2434s`)
- **WHEN** `IntervalSegmenterCore.segmentPhases` constructs `IntervalPhaseSegment` values
- **THEN** the final steady running segment SHALL report `endSeconds` near `2434s` (`40:34`) reflecting its true workout timestamp
- **AND** `IntervalSegmenterCore` MUST NOT collapse internal gaps to pull `endSeconds` left to `34:00` (`2040s`).
