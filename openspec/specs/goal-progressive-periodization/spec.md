# goal-progressive-periodization Specification

## Purpose
Deterministic goal-progressive periodization, Half vs. Marathon long-run scaling, habitual/target weekly run frequency adaptation, goal-pace zone bridging, and user profile schedule configuration.

## Requirements

### Requirement: Deterministic Training Phase Resolution from Goal Timeline
`SessionSynthesisCore` SHALL resolve a deterministic `TrainingPhase` (`base`, `build`, `peak`, `taper`, `recovery`) from `AthleteSynthesisContext` using `activeGoal`, `targetDate`, `now`, and recent weekly volume, without calling wall-clock `Date()` or `Calendar.current`.

#### Scenario: Marathon Goal 2 Weeks Before Target Race Enters Taper Phase
- **WHEN** `activeGoal` contains `"Marathon"`, `targetDate` is 10 days after `now`, and `TrainingPhase` is evaluated
- **THEN** `SessionSynthesisCore` SHALL return `.taper`, reducing prescribed long-run and weekly volume by 30%–40% while preserving short neuromuscular strides

#### Scenario: Goal Without Target Date Defaults to Safe Build or Base Phase
- **WHEN** `targetDate` is `nil` and `activeGoal` is `"Half Marathon"` or `"Marathon"`
- **THEN** `SessionSynthesisCore` SHALL resolve `.build` when 30-day run count >= 6, or `.base` when 30-day run count < 6 or after a >14-day layoff

### Requirement: Distinct Half Marathon and Marathon Long-Run Progression
`SessionHorizonCore.templateSpecForWeekday` and `SessionHorizonCore.synthesizeHorizon` SHALL differentiate `"Half"` and `"Marathon"` goals with distinct progressive long-run distances anchored to the runner's recent 30-day longest run and `TrainingPhase`, and SHALL scale quality/recovery durations by `TrainingPhase` and `experienceLevel`.

#### Scenario: Marathon Long Run Scales Above Half Marathon Ceiling During Build/Peak
- **WHEN** `activeGoal` is `"Marathon"`, `TrainingPhase` is `.build` or `.peak`, and the runner's recent 30-day max run distance is `20.0 km`
- **THEN** the prescribed Sunday long run SHALL progress by +10% to `22.0 km` (clamped within `[14.0 km, 32.0 km]`), rather than staying hardcoded at `14.0 km`

#### Scenario: Half Marathon Long Run Remains Bounded for Half Distance
- **WHEN** `activeGoal` is `"Half Marathon"`, `TrainingPhase` is `.build`, and recent 30-day max run distance is `16.0 km`
- **THEN** the prescribed Sunday long run SHALL progress within `[12.0 km, 21.0 km]` (e.g., `17.5 km`) rather than using Marathon peak distances

#### Scenario: Cold-Start or Post-Layoff Long Run Clamps Safely
- **WHEN** the runner has `0` runs in the last 30 days or is returning from a >14-day layoff
- **THEN** long-run progression SHALL clamp to the conservative entry distance (`7.0 km` for 5K, `10.0 km` for 10K, `12.0 km` for Half, `14.0 km` for Marathon) and MUST NOT jump to peak volume

### Requirement: Adaptive Weekly Run Frequency and Preferred Long-Run Day
`SessionHorizonCore.synthesizeHorizon` SHALL adapt the number of active run days per week (`3`–`6`) to `targetDaysPerWeek` (or habitual `trailingWeeklyActiveDays` clamped to `[3, 6]` when unset) and place the weekly long run on `preferredLongRunWeekday` (defaulting to Sunday `weekday == 1` or Saturday `weekday == 7` consistently), rather than hardcoding 6 runs/week for all runners.

#### Scenario: 3-Day-Per-Week Runner Receives 3 Runs and 4 Rest Days
- **WHEN** `targetDaysPerWeek` is `3` (or habitual weekly active days is `3`) for a `10K Race` goal
- **THEN** a 7-day horizon SHALL contain 3 run days (1 quality, 1 aerobic base, 1 long run) and 4 rest days rather than 6 run days

### Requirement: Goal-Pace Zone Bridging and Marathon/Fun Goal Support
`TrainingZoneCore.calculateZones` SHALL support `"Marathon"` and `"Fun"` goal archetypes and optional `targetPaceSecPerKm` bridging (nudging tempo/threshold pace bands toward goal pace by at most 5% faster than current fitness anchor so prescriptions remain physiologically safe).

#### Scenario: Marathon Goal Pace Bridged Safely Without Overreaching
- **WHEN** a runner's current fitness anchor pace is `330 s/km` and `targetPaceSecPerKm` is `285 s/km` for `"Marathon"`
- **THEN** `TrainingZoneCore.calculateZones` SHALL cap the bridged anchor shift to at most 5% faster than `330 s/km` rather than prescribing unsustainable `285 s/km` paces immediately

### Requirement: User Profile Goal Timeline and Schedule Preferences
`UserProfileView` SHALL expose `@AppStorage` controls for optional target race date (`targetRaceDateTimestamp`), target finish time (`targetFinishTimeSeconds`), weekly run days (`targetDaysPerWeek`), and preferred long-run day (`preferredLongRunWeekday`), and `SessionSynthesisEngine` SHALL forward them into `AthleteSynthesisContext`.

#### Scenario: User Configures Target Race Date and 4 Days Per Week
- **WHEN** the runner sets a target race date 6 weeks ahead and selects `4` days/week in `UserProfileView`
- **THEN** `SessionSynthesisEngine` SHALL pass `targetDate` and `targetDaysPerWeek = 4` into `AthleteSynthesisContext` for both daily and horizon synthesis
