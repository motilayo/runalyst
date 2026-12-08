# Runalyst/Intents

`Runalyst/Intents/` exposes Runalyst's Siri, Apple Shortcuts, and CoreSpotlight semantic indexing integration (`Layer 2B`) via `AppIntents` and `AppShortcutsProvider`. It explicitly **does not** own Live Activity interactive workout control intents (`CycleLiveActivityViewIntent` and `ToggleWatchWorkoutPauseIntent` live in `../Shared/RunalystTrackActivityAttributes.swift` for cross-target sharing with `RunalystWidgets`), nor does it own daily prescription computation (`RunalystCore` + `../Engine/DailyTrainingStateStore.swift`).

## Architecture & Data Flow

```text
  RunalystCore (Layer 1 Pure Math)             Foundry Stores (Layer 2A)
  [../../RunalystCore/README.md]               [../README.md]
    - DrillScheduleCore                          - DailyTrainingStateStore
      (cadence_pyramids / aerobic_flush)           (writes CachedPrescribedShortcut)
    - AthleteCalibrationCore                     - RunalystAppGroup.userDefaults
      (formatDayString, en_US_POSIX)               ("group.com.runalyzer.Runalyzer")
                 |                                            |
                 +---------------------+----------------------+
                                       v
+------------------------------------------------------------------------------+
|                   Runalyst/Intents/RunalystShortcuts.swift                   |
|                                                                              |
|  - AppShortcutsProvider: RunalystAppShortcuts (3 Siri/Shortcuts phrases)     |
|  - AppIntents (openAppWhenRun = false):                                      |
|      * CheckReadinessIntent        -> ReadinessSiriSnippetView               |
|      * GetPrescribedWorkoutIntent  -> PrescribedWorkoutSiriSnippetView       |
|      * ReportSubjectiveDistressIntent -> sets subjectiveFatigueOverrideToday |
|  - Spotlight Entity: RunRecordAppEntity (IndexedEntity) + Query stub         |
+------------------------------------------------------------------------------+
```

- Layer 1 pure schedule and calibration primitives: [`../../RunalystCore/README.md`](../../RunalystCore/README.md)
- Parent iOS app Foundry overview: [`../README.md`](../README.md)

## Module / File Map

| File | Key Types & Entry Points | Responsibility |
| :--- | :--- | :--- |
| `RunalystShortcuts.swift` | `RunRecordAppEntity`, `RunRecordEntityQuery`, `CheckReadinessIntent`, `GetPrescribedWorkoutIntent`, `ReportSubjectiveDistressIntent`, `RunalystAppShortcuts`, `ReadinessSiriSnippetView`, `PrescribedWorkoutSiriSnippetView` | Declares Siri/Shortcuts `AppIntent`s, `AppShortcutsProvider` voice phrases, Siri snippet views, and CoreSpotlight `IndexedEntity` metadata. |

## Key Invariants & Contracts

- **Non-Disruptive Background Execution**: All three intents (`CheckReadinessIntent`, `GetPrescribedWorkoutIntent`, `ReportSubjectiveDistressIntent`) set `openAppWhenRun = false`, returning `IntentResult` values, `IntentDialog` speech responses, or inline Siri SwiftUI snippet views without foregrounding the app.
- **Biological Safety Override Priority**: `CheckReadinessIntent` and `GetPrescribedWorkoutIntent` inspect `UserDefaults.standard.bool(forKey: "subjectiveFatigueOverrideToday")` first. When active, `GetPrescribedWorkoutIntent` overrides any cached prescription with a 15-minute `aerobic_flush` (`"Zone 1 Recovery"`) from `RunalystCore.DrillScheduleCore`. `ReportSubjectiveDistressIntent` writes `subjectiveFatigueOverrideToday = true` to activate the override via voice.
- **Day-Locked Shortcut Cache (`en_US_POSIX`)**: `GetPrescribedWorkoutIntent` reads `DailyTrainingStateStore.CachedPrescribedShortcut` from `RunalystAppGroup.userDefaults` (falling back to `UserDefaults.standard`) and validates `cached.validForDay == todayDay` using a Gregorian `en_US_POSIX` calendar via `AthleteCalibrationCore.formatDayString`. Stale caches fall back to `DrillScheduleCore.schedule(for: "cadence_pyramids", durationMinutes: 10, readinessState: "productive")`.
- **App Store & Siri Phrase Naming Compliance**: `RunalystAppShortcuts` uses Apple's dynamic `\(.applicationName)` token in every `AppShortcut` phrase rather than hardcoding the app name, satisfying Apple App Shortcuts localization and App Review validation rules.
- **Live Activity & Watch Control Separation**: Interactive `LiveActivityIntent`s (`CycleLiveActivityViewIntent` and `ToggleWatchWorkoutPauseIntent`, both `isDiscoverable = false`) are declared in `Runalyst/Shared/RunalystTrackActivityAttributes.swift` rather than `Runalyst/Intents/`, communicating Watch pause/resume commands via `RunalystAppGroup` and Darwin notifications (`com.runalyzer.Runalyzer.remoteCommandPending`).

## Verification & Gotchas

Validate syntax, strict lint, and core schedule/calibration dependencies:

```bash
./assay.sh
swiftlint --strict Runalyst/Intents
xcodebuild build -project Runalyst.xcodeproj -scheme Runalyst -destination 'platform=iOS Simulator,name=iPhone 16'
```

Gotchas:
- **`RunRecordEntityQuery` is a stub**: `entities(for:)` and `suggestedEntities()` currently return `[]`, so `RunRecordAppEntity` defines the Spotlight schema without active SwiftData query resolution yet.
- **`UserDefaults.standard` vs. App Group split**: `subjectiveFatigueOverrideToday` and `cachedMacroHeadline` are read/written via `UserDefaults.standard` (host app domain), whereas `GetPrescribedWorkoutIntent` checks `RunalystAppGroup.userDefaults` first for `CachedPrescribedShortcut`. Keep `DailyTrainingStateStore` writing to both stores so Shortcuts and extensions stay synchronized.
- **Snippet View Font Discipline**: Both `ReadinessSiriSnippetView` and `PrescribedWorkoutSiriSnippetView` enforce `SF Pro` `.rounded` typography with `.monospacedDigit()` on duration and cadence bands per Runalyst's Sweaty Hands UX rules.
