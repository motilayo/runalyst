## ADDED Requirements

### Requirement: Persisted Primer Segment Boundary
`RunRecord` SHALL gain an optional `primerSegmentEndOffsetSeconds: Double?`, set once at HealthKit ingestion from a Runalyst `.segment` workout event with `role = primer` metadata, and preserved by `refreshWorkoutMetrics(for:in:)` and future refreshes.

#### Scenario: Combined Workout Ingested
- **WHEN** a 27-minute workout with a primer segment event ending at 420s is ingested
- **THEN** `primerSegmentEndOffsetSeconds == 420` is stored on the new `RunRecord`

#### Scenario: Workout Without Segment Events
- **WHEN** a workout without Runalyst segment events is ingested
- **THEN** `primerSegmentEndOffsetSeconds` stays `nil` and the existing duration-based primer rules apply unchanged

### Requirement: Primer Scoring From Sliced Telemetry
When `primerSegmentEndOffsetSeconds` is set, `DrillExecutionScorecard`, `DrillIntervalEvaluator`, and `SessionSynthesisEngine` SHALL evaluate the primer from telemetry sliced to `[0, primerSegmentEndOffsetSeconds]` via a pure `RunalystCore` slicing function, and evaluate the main run from the remainder.

#### Scenario: Daily State After Combined Run
- **WHEN** today's only workout is a combined 27-minute run with a 420s primer boundary
- **THEN** daily state is `.completedToday` with the primer surfaced as completed and its scorecard computed from the first 420 seconds
