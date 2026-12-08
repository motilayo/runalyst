# Runalyst/Shared

`Runalyst/Shared/` defines the cross-target ActivityKit contract, App Group storage constants, interactive `LiveActivityIntent` handlers, and biometric color bindings shared between the iOS host app (`Runalyst`) and the WidgetKit extension (`RunalystWidgets`). It explicitly does **not** own `WCSession` transport or ActivityKit lifecycle scheduling (owned by [`../Services/README.md`](../Services/README.md)) or pure track/palette calculations (owned by `LiveTrackCore` in [`../../RunalystCore/README.md`](../../RunalystCore/README.md)).

> Parent layer overview: [`../README.md`](../README.md) · Reference Core: [`../../RunalystCore/README.md`](../../RunalystCore/README.md) · Host service consumer: [`../Services/README.md`](../Services/README.md)

## Architecture & Data Flow

```text
RunalystCore (WatchLiveRunSnapshot, LiveActivityDisplayMode, LiveTrackCore, WatchRemoteCommand)
        |
        v
Runalyst/Shared/RunalystTrackActivityAttributes.swift
  |-- ActivityAttributes + ContentState (shared by Runalyst + RunalystWidgets)
  |-- RunalystAppGroup ("group.com.runalyzer.Runalyzer")
  |-- RunalystLiveActivityBridge (UserDefaults keys + Darwin notify center)
  |-- CycleLiveActivityViewIntent ------> updates Activity.content + posts local Notification
  |-- ToggleWatchWorkoutPauseIntent ---> writes command + posts Darwin notification
        |                                       |
        v                                       v
RunalystWidgets/RunalystTrackLiveActivity   LiveActivityManager -> WatchCalibrationBridge
```

## Module / File Map

| File | Key Types & Entry Points | Responsibility |
| :--- | :--- | :--- |
| [`RunalystTrackActivityAttributes.swift`](RunalystTrackActivityAttributes.swift) | `RunalystTrackActivityAttributes` (`ContentState`, `workoutId`, `athleteIntent`), `RunalystAppGroup` (`suiteName`, `userDefaults`), `RunalystLiveActivityBridge`, `CycleLiveActivityViewIntent`, `ToggleWatchWorkoutPauseIntent`, `Color.init(token:)` | Shared ActivityKit schema, App Group `UserDefaults` and Darwin IPC constants, interactive Lock Screen/Dynamic Island intents, and `LiveTrackCore.paletteRGB(for:)` SwiftUI color bridge. |

## Key Invariants & Contracts

- **Cross-Target Membership**: Symbols in `RunalystTrackActivityAttributes.swift` are compiled into both the host app (`Runalyst`) and the Live Activity widget extension (`RunalystWidgets/RunalystTrackLiveActivity.swift`). Any change to `ContentState` coding keys, App Group suite names, or intent names must preserve compatibility across both targets.
- **Backward-Compatible `ContentState` Decoding**: `ContentState.init(from:)` uses `decodeIfPresent` with safe defaults (`displayMode = .track`, `isWatchReachable = true`, optional segment metadata) so active Live Activities survive incremental schema additions without decode crashes.
- **App Group Suite & Dual-Write IPC**:
  - `RunalystAppGroup.suiteName` is `"group.com.runalyzer.Runalyzer"` (`RunalystAppGroup.userDefaults` falls back to `.standard` if the suite is unavailable). Also consumed by `DailyTrainingStateStore` (`../Engine/DailyTrainingStateStore.swift`) and `RunalystShortcuts` (`../Intents/RunalystShortcuts.swift`).
  - `CycleLiveActivityViewIntent` and `ToggleWatchWorkoutPauseIntent` write state (`runalyst_live_activity_display_mode`, `pendingWatchRemoteCommand`, `pendingWatchRemoteCommandTimestamp`) to both `RunalystAppGroup.userDefaults` and `UserDefaults.standard`.
- **Darwin Cross-Process Notification**: `ToggleWatchWorkoutPauseIntent` derives `.resumeWorkout` vs. `.pauseWorkout` from the first active `Activity<RunalystTrackActivityAttributes>`, persists the command + timestamp, and posts `CFNotificationCenterGetDarwinNotifyCenter()` notification `"com.runalyzer.Runalyzer.remoteCommandPending"` (plus in-process `RunalystRemoteCommandPendingNotification`) so `LiveActivityManager` wakes and relays via `WatchCalibrationBridge`.
- **Canonical Biometric Palette**: `Color(token: PacingAccentToken)` delegates directly to `LiveTrackCore.paletteRGB(for:)` in `RunalystCore`, ensuring identical HR/Pace/Cadence/Zone colors across app and widget targets.

## Verification & Gotchas

Build and test the host app (and verify WidgetKit target compilation) via:

```bash
DEVICE_NAME=$(xcrun simctl list devices available | grep -m 1 "iPhone" | sed -E 's/^[[:space:]]+//; s/ \([A-F0-9-]+\).*//')
xcodebuild -project Runalyst.xcodeproj -scheme Runalyst -destination "platform=iOS Simulator,name=$DEVICE_NAME" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build test
```

Gotchas:
- **Deterministic `Hashable` / `Equatable` on `ContentState`**: `ContentState` implements custom `==` and `hash(into:)` covering `snapshot`, `displayMode`, `isWatchReachable`, and segment fields; adding a new stored property to `ContentState` requires updating `ContentStateCodingKeys`, `==`, `hash(into:)`, and `init(from:)`.
- **Non-Discoverable Intents**: Both `CycleLiveActivityViewIntent` and `ToggleWatchWorkoutPauseIntent` set `isDiscoverable = false` so they trigger strictly from Live Activity buttons rather than appearing in Spotlight/Shortcuts.
