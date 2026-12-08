# Runalyst/Utilities

`Runalyst/Utilities/` provides app-level formatting, UI telemetry highlighting, fallback split synthesis, and mock HealthKit/SwiftData seeding helpers. It explicitly does **not** own production HealthKit ingestion/extraction (owned by [`../Managers/README.md`](../Managers/README.md)), `RunalystCore` biomechanical algorithms (owned by [`../../RunalystCore/README.md`](../../RunalystCore/README.md)), or `#if DEBUG` Wind Tunnel scenario orchestration (owned by [`../Debug/README.md`](../Debug/README.md)).

> Parent layer overview: [`../README.md`](../README.md) · Reference Core: [`../../RunalystCore/README.md`](../../RunalystCore/README.md) · HealthKit Manager: [`../Managers/README.md`](../Managers/README.md)

## Architecture & Data Flow

```text
UserDefaults ("useMetricSystem") ------------------> PaceFormatter (sec/km -> "mm:ss" + "/km"|"/mi")
PhaseSegment[] (from RunSignature) ----------------> RunSplit.synthesize(from:) -> 1km RunSplit[]
Coaching/Chat prose (Markdown + telemetry) --------> TelemetryHighlighter.highlight -> AttributedString
Dev / Preview / Onboarding ("RUNALYST_FORCE_SEED") -> HealthKitSeeder -> HKWorkoutBuilder or SwiftData
```

## Module / File Map

| File | Key Types & Entry Points | Responsibility |
| :--- | :--- | :--- |
| [`PaceFormatter.swift`](PaceFormatter.swift) | `PaceFormatter` (`formatPaceValue(secondsPerKilometer:)`, `formatPace(secondsPerKilometer:)`, `paceUnit()`) | Formats `sec/km` pace values into `"mm:ss"` and `"/km"` or `"/mi"` strings respecting `UserDefaults.standard` `"useMetricSystem"`. |
| [`RunSplitSynthesis.swift`](RunSplitSynthesis.swift) | `RunSplit.synthesize(from:splitDistanceMeters:)` | Extension on `RunSplit` synthesizing 1,000m splits from `PhaseSegment` arrays when physical HealthKit splits are absent. |
| [`TelemetryHighlighter.swift`](TelemetryHighlighter.swift) | `TelemetryHighlighter` (`highlight(_:accentColor:)`) | Converts inline Markdown and telemetry tokens (`SPM`, `BPM`, `mm:ss`, `cm`/`km`/`mi`/`ms`/`%`) into rounded monospaced-digit `AttributedString` with Subconscious Data Binding colors. |
| [`HealthKitSeeder.swift`](HealthKitSeeder.swift) | `MockRunProfile`, `HealthKitSeeder` (`shared`, `totalProgressionRuns`, `seedCouchTo5K(context:)`, `seedAdvancedMockRuns()`, `seedDirectToSwiftData(context:)`) | `@MainActor` mock dataset generator seeding a 38-run, 3-month progression (`HKWorkoutBuilder` 15s samples + VO2 Max, or direct SwiftData `RunRecord` fallback). |

## Key Invariants & Contracts

- **Unit Preference Contract (`PaceFormatter`)**: Reads `UserDefaults.standard.object(forKey: "useMetricSystem") as? Bool`, falling back to `Locale.current.measurementSystem == .metric`. Converts `sec/km` to `sec/mi` via `* 1.609344` and returns `"--:--"` for non-finite or `<= 0` inputs.
- **Fallback Split Synthesis (`RunSplitSynthesis`)**: Only processes segments with `avgPace > 0 && durationSeconds > 0`, weights heart rate and cadence by elapsed segment duration, and appends a trailing partial split only when `accumulatedDist >= 500.0` m (with `elevationGainMeters: 0`).
- **Subconscious Data Binding & Display Hygiene (`TelemetryHighlighter`)**:
  - Applies Neon Pink (`1.0, 0.18, 0.55`) to BPM, Electric Blue (`0.0, 0.55, 1.0`) to pace (`mm:ss` / `s/km` / `s/mi`), Vibrant Green (`0.18, 0.82, 0.35`) to SPM, and `accentColor` to distance/biomechanics units, styled with `.system(size: 15, weight: .bold, design: .rounded).monospacedDigit()`.
  - Strips Markdown table divider rows and horizontal rules, converts `#` headers to bold, `-`/`*`/`+` bullets to `•`, and blockquotes to italics, and defensively strips accidental LaTeX markup (dollar delimiters, VO2 Max, approximation, and multiplication macros) via `sanitizeLatex` before rendering.
- **Deterministic Progression Seeder (`HealthKitSeeder`)**: `totalProgressionRuns` is `38` across 11 `MockRunProfile` types (`index == 36` is GymKit indoor; `index == 37` is indoor Fartlek with cardiac/cadence drift; `index == 9` models a "Not Met" recovery jog). `seedCouchTo5K(context:)` purges existing `RunRecord` rows when HealthKit succeeds (so sync repopulates cleanly) or falls back to `seedDirectToSwiftData(context:)` when HealthKit is denied/unavailable. Invoked automatically by `ContentView` when `RUNALYST_FORCE_SEED == "true"` or when `RUNALYST_PREVIEW_SCREEN` is set with `< 30` runs.

## Verification & Gotchas

Run the unit tests covering `PaceFormatter` (`RunalystTests/Utilities/PaceFormatterTests.swift`):

```bash
DEVICE_NAME=$(xcrun simctl list devices available | grep -m 1 "iPhone" | sed -E 's/^[[:space:]]+//; s/ \([A-F0-9-]+\).*//')
xcodebuild -project Runalyst.xcodeproj -scheme Runalyst -destination "platform=iOS Simulator,name=$DEVICE_NAME" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO test
```

Gotchas:
- **`PaceFormatter` Reads `UserDefaults.standard` Directly**: Tests mutating `"useMetricSystem"` in `UserDefaults.standard` must clean up the key in teardown to avoid cross-test pollution.
- **Destructive SwiftData Purge in `HealthKitSeeder`**: Both `seedDirectToSwiftData(context:)` and `seedCouchTo5K(context:)` delete all existing `RunRecord` rows in the passed `ModelContext` before seeding; never invoke against a user's production store outside explicit dev/preview triggers.
