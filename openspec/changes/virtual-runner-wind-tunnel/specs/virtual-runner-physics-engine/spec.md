## ADDED Requirements

### Requirement: Deterministic Seeded Virtual Runner Physics
`WindTunnelPhysicsEngine` inside `RunalystCore` SHALL generate reproducible 1 Hz `TelemetryTick` streams, 15-second `TelemetryBucket` sequences, `.segment` boundaries, and cumulative distances from a `WindTunnelScenario`, explicit `startDate`, and `UInt64` `seed` using a pure deterministic PRNG (`SplitMix64`), without importing any Apple infrastructure framework or invoking wall-clock `Date()` / `Calendar.current`.

#### Scenario: Bit-for-bit identical output across runs with matching scenario and seed
- **WHEN** `WindTunnelPhysicsEngine.generate(scenario:startDate:seed:)` is invoked twice with the same scenario, `startDate`, and `seed == 42`
- **THEN** every `TelemetryTick`, `TelemetryBucket`, `primerSegmentEndOffsetSeconds`, and `seedHistory` entry SHALL be bit-for-bit identical across both invocations
- **AND** `WindTunnelCore.swift`, `WindTunnelScenariosCore.swift`, and `WindTunnelOracleCore.swift` MUST NOT import `HealthKit`, `SwiftData`, `CoreML`, `SwiftUI`, `OSLog`, or invoke `Date()` / `Calendar.current`.

### Requirement: Four-Environment Causal Physics Modeling
`WindTunnelPhysicsEngine` SHALL synthesize physiologically coherent biomechanical telemetry across all four v1 running environments: `.indoorTreadmill`, `.outdoorTrack`, `.outdoorRoad`, and `.outdoorTrail`, including planted adversarial events (`WindTunnelAdversarialEvent`).

#### Scenario: Indoor Treadmill environment with incline trap and wrist-glance dips
- **WHEN** a scenario targets `.indoorTreadmill` with `.inclineRamp` and `.wristGlanceCadenceDip` events
- **THEN** `gradeFraction` SHALL reflect the treadmill incline (`+4%` to `+8%`) while reported belt `speedMetersPerSecond` remains flat, driving upward heart rate drift (`+12` to `+18 BPM`) and slight cadence slowdown
- **AND** `.wristGlanceCadenceDip` windows SHALL drop `cadenceSPM` below `125 SPM` for 15 seconds while maintaining running speed `>= 2.2 m/s`, testing wrist-glance rescue vs real walking drops.

#### Scenario: Outdoor Track 400m interval workout
- **WHEN** a scenario targets `.outdoorTrack` with structured work/recovery intervals
- **THEN** distance accumulation SHALL track crisp 400m lap crossings at track interval speed (`>= 3.3 m/s`) and elevated cadence (`>= 162 SPM`) separated by jog/walk recoveries (`1.6–2.0 m/s`, `115–130 SPM`), with zero elevation gain (`gradeFraction == 0.0`).

#### Scenario: Outdoor Road / Urban with red-light dead stops and GPS multipath spike
- **WHEN** a scenario targets `.outdoorRoad` with `.redLightDeadStop` and `.gpsMultipathSpike` events
- **THEN** dead-stop intervals SHALL emit `speedMetersPerSecond <= 0.3` and `cadenceSPM == 0` while `.gpsMultipathSpike` injects an isolated 1–3s speed outlier (`>= 7.5 m/s`) that Kalman/outlier conditioning must reject without poisoning lap splits or target pace.

#### Scenario: Outdoor Trail with steep grades and cadence compression
- **WHEN** a scenario targets `.outdoorTrail` with alternating `+8%` to `+12%` climbs and `-6%` to `-10%` descents
- **THEN** `gradeFraction` SHALL track uphill/downhill segments, uphill speed SHALL slow proportionally to gradient cost while heart rate rises, and stride length / cadence SHALL reflect technical trail compression.

### Requirement: Pre-Built Scenario Catalog & Ground-Truth Oracle Evaluator
`WindTunnelScenarioCatalog` and `WindTunnelEvaluator` SHALL provide a named catalog of canonical scenarios (including a reconstruction of the `2026-11-23 PK=97` combined treadmill session and an overreaching `ACWR >= 1.32` / `.easeUp` microcycle) paired with deterministic `WindTunnelOracle` answer keys producing structured `WindTunnelReport` PASS/FAIL assertions.

#### Scenario: Oracle grades observed telemetry against expected ground truth
- **WHEN** `WindTunnelEvaluator.evaluate(observed:oracle:)` runs against `WindTunnelObservedRun` metrics collected from live Watch execution and post-run ingestion
- **THEN** it SHALL evaluate each assertion (`expectedClassification`, `expectedWorkingDurationRangeSeconds`, `expectedPhaseEndToleranceSeconds`, `expectedInclineReviewFlag`, `expectedPrimerHitCount`, `expectedHeaderTitleDuringMain`, `expectedForbiddenDeviationStrings`, `expectedTodaySessionDowngrade`, `expectedProhibitedPromptTokens`)
- **AND** `WindTunnelReport.passed` SHALL be `true` if and only if every assertion in `assertions` passes.
