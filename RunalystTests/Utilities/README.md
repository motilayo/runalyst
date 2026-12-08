# RunalystTests/Utilities

`RunalystTests/Utilities/` owns unit tests for app-level presentation/formatting utilities in `Runalyst/Utilities/`. It explicitly does **not** own `HealthKitSeeder` seeding tests (which live in [`../Managers/README.md`](../Managers/README.md)) or pure `RunalystCore` unit-formatting parity tests (which live in [`../../RunalystCore/Tests/RunalystCoreTests/README.md`](../../RunalystCore/Tests/RunalystCoreTests/README.md)).

## Architecture & Data Flow

```text
UserDefaults.standard ("useMetricSystem": true | false)
  |
  v
PaceFormatter (Runalyst/Utilities/PaceFormatter.swift)
  |  formatPace(secondsPerKilometer:) / formatPaceValue(...) / paceUnit()
  v
PaceFormatterTests (XCTestCase, 2 tests: metric "/km" & imperial "/mi" 1.609344 conversion)
```

- Parent test suite overview: [`../README.md`](../README.md)
- Foundry target under test: [`../../Runalyst/Utilities/README.md`](../../Runalyst/Utilities/README.md)
- App Foundry overview: [`../../Runalyst/README.md`](../../Runalyst/README.md)
- Layer 1 Core Crucible tests: [`../../RunalystCore/Tests/RunalystCoreTests/README.md`](../../RunalystCore/Tests/RunalystCoreTests/README.md)

## Module / File Map

| File | Tested Foundry Module(s) | Framework | Key Test Scenarios |
| :--- | :--- | :--- | :--- |
| [`PaceFormatterTests.swift`](PaceFormatterTests.swift) | `Runalyst/Utilities/PaceFormatter.swift` (`PaceFormatter`) | `XCTest` (`PaceFormatterTests`, 2 tests) | Verifies metric `"5:00/km"` / `"/km"` formatting and imperial `300 * 1.609344 -> "8:03/mi"` / `"/mi"` formatting driven by `UserDefaults.standard` `"useMetricSystem"`. |

## Key Invariants & Contracts

- **Shared `UserDefaults.standard` Hygiene**: `PaceFormatter` reads `"useMetricSystem"` directly from `UserDefaults.standard`. `PaceFormatterTests` resets `"useMetricSystem"` to `true` in both `defer` and `tearDown()` so imperial runs cannot leak into subsequent suites.
- **Exact Mile Conversion Factor**: Tests assert the `1.609344` sec/km -> sec/mi multiplier (`300 s/km -> 482.8032 s/mi -> "8:03/mi"`).

## Verification & Gotchas

```bash
DEVICE_NAME=$(xcrun simctl list devices available | grep -m 1 "iPhone" | sed -E 's/^[[:space:]]+//; s/ \([A-F0-9-]+\).*//')
xcodebuild -project Runalyst.xcodeproj -scheme Runalyst -destination "platform=iOS Simulator,name=$DEVICE_NAME" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO -only-testing:RunalystTests/PaceFormatterTests test
swiftlint --strict RunalystTests/Utilities
```

- **Gotcha — Coverage Scope**: Other files in `Runalyst/Utilities/` are tested outside this folder (`HealthKitSeeder` in `../Managers/HealthKitManagerSeedingTests.swift`; `TelemetryHighlighter` in `../Engine/IndoorIntelligenceTests.swift`).
