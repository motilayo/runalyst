# RunalystTests/Workouts

`RunalystTests/Workouts/` owns `XCTest` verification of pre-run/main-run `DrillReadout` prose, phase-duration timelines, indoor ramp/jog adaptations, and `UpcomingScheduleCardView` schedule-string parsing. It explicitly does **not** own pure `DrillScheduleCore` phase math ([`../../RunalystCore/Tests/RunalystCoreTests/README.md`](../../RunalystCore/Tests/RunalystCoreTests/README.md)) or HealthKit drill-pattern recognition ([`../Engine/README.md`](../Engine/README.md)).

## Architecture & Data Flow

```text
PreRunDrillId / DrillDuration / DrillPrescriptionDTO / ReadinessAssessment
  |
  +--> DrillReadout & ActiveDrillReadoutItem (Runalyst/Models/DrillReadout.swift)
  +--> PreRunDrill (Runalyst/Engine/PreRunDrill.swift)
  +--> RunDetailView (cadence floor diagnostic copy)
  +--> UpcomingScheduleCardView (schedule title parsing & category classification)
  v
DrillReadoutTests (XCTestCase, 19 tests)
```

- Parent test suite overview: [`../README.md`](../README.md)
- Foundry targets under test: [`../../Runalyst/Models/README.md`](../../Runalyst/Models/README.md), [`../../Runalyst/Engine/README.md`](../../Runalyst/Engine/README.md), [`../../Runalyst/Views/README.md`](../../Runalyst/Views/README.md)
- App Foundry overview: [`../../Runalyst/README.md`](../../Runalyst/README.md)
- Layer 1 Core Crucible tests: [`../../RunalystCore/Tests/RunalystCoreTests/README.md`](../../RunalystCore/Tests/RunalystCoreTests/README.md)

## Module / File Map

| File | Tested Foundry Module(s) | Framework | Key Test Scenarios |
| :--- | :--- | :--- | :--- |
| [`DrillReadoutTests.swift`](DrillReadoutTests.swift) | `Runalyst/Models/DrillReadout.swift` (`DrillReadout`, `ActiveDrillReadoutItem`), `Runalyst/Engine/PreRunDrill.swift`, `Runalyst/Models/DrillTemplate.swift`, `Runalyst/Views/RunDetailView.swift`, `Runalyst/Views/Components/UpcomingScheduleCardView.swift` | `XCTest` (`DrillReadoutTests`, 19 tests) | Verifies `DrillReadout` geometry & prose (`tempoSurges`, `strides`, `zone2Run`, `rhythmIntervals`, `neuromuscularPrimer`), template-to-readout coaching-tip parity, exact phase-sum invariants across all `PreRunDrillId x DrillDuration`, readiness-modulated durations (`7 min`, `12m 30s`, `11 min`, `4m 10s`), `1.5m out` sub-minute cooldown formatting, indoor 12s `Ramp Up` + `Easy Jog Recovery` switching, `RunDetailView` cadence-floor equality copy, and `UpcomingScheduleCardView` schedule parsing & category icons. |

## Key Invariants & Contracts

- **Exact Phase-to-Subtitle Duration Cohesion**: Readiness-adapted drills (`Cadence Pyramids` under `.acuteFatigue` -> `420s` / `7 min`; `Strides` under `.deload` -> `750s` / `12m 30s`, under `.acuteFatigue` -> `660s` / `11 min`) must format exact phase totals in `subtitle` and `breakdown` without rounding up or leaking stale template durations into `overview`.
- **Sub-Minute Cooldown Precision**: `PreRunDrill.preciseStructureSummary` formats `90s` cooldowns as `"1.5m out"`, never truncating to `"1m out"`.
- **Indoor Phase Transformation**: `DrillReadout.updatingLocation(isIndoor: true)` converts outdoor sprint/walk intervals into 12-second `"Ramp Up"` belt transitions and `"Easy Jog Recovery"` phases.
- **UserDefaults Isolation**: `setUp()` and `tearDown()` clear `"preferredWorkoutIsIndoor"` in `UserDefaults.standard` before and after every test.

## Verification & Gotchas

```bash
DEVICE_NAME=$(xcrun simctl list devices available | grep -m 1 "iPhone" | sed -E 's/^[[:space:]]+//; s/ \([A-F0-9-]+\).*//')
xcodebuild -project Runalyst.xcodeproj -scheme Runalyst -destination "platform=iOS Simulator,name=$DEVICE_NAME" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO -only-testing:RunalystTests/DrillReadoutTests test
swiftlint --strict RunalystTests/Workouts
```

- **Gotcha — `@MainActor` View Helpers**: `testRunDetailCadenceFloorMatchingDiagnosticCopy`, `testUpcomingScheduleCardView_ParseSessionSchedule`, and `testUpcomingScheduleCardView_ScheduleCategoryScannability` require `@MainActor` because they instantiate SwiftUI `RunDetailView` and call `UpcomingScheduleCardView` helpers directly.
