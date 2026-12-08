# RunalystWidgets

`RunalystWidgets/` implements the iOS WidgetKit extension (`com.apple.widgetkit-extension`, bundle ID `com.runalyzer.Runalyzer.RunalystWidgets`) that renders Runalyst's Lock Screen Live Activities and Dynamic Island presentations for active and completed Apple Watch runs. Following the Hollow Views and Thin AI doctrine, it performs **zero** biomechanical math, `WCSession` transport, or ActivityKit lifecycle scheduling—all telemetry, 400m oval geometry, and color palettes come from [`../RunalystCore/README.md`](../RunalystCore/README.md), while ActivityKit updates and IPC contracts are owned by [`../Runalyst/Services/README.md`](../Runalyst/Services/README.md) and [`../Runalyst/Shared/README.md`](../Runalyst/Shared/README.md).

> Shared ActivityKit & App Group contract: [`../Runalyst/Shared/README.md`](../Runalyst/Shared/README.md) · Host ActivityKit lifecycle: [`../Runalyst/Services/README.md`](../Runalyst/Services/README.md) · Reference Core (`LiveTrackCore`): [`../RunalystCore/README.md`](../RunalystCore/README.md)

## Architecture & Data Flow

```text
RunalystCore (LiveTrackCore, WatchLiveRunSnapshot, LiveActivityDisplayMode, WatchRunDebrief)
        |
        v
Runalyst/Shared/RunalystTrackActivityAttributes.swift  [compiled into Runalyst + RunalystWidgets]
  |-- RunalystTrackActivityAttributes.ContentState (snapshot, displayMode, isWatchReachable, segment*)
  |-- Color(token:) -> LiveTrackCore.paletteRGB(for:)
  |-- CycleLiveActivityViewIntent ------> updates Activity.content + writes RunalystAppGroup
  |-- ToggleWatchWorkoutPauseIntent ---> writes command + posts Darwin IPC to LiveActivityManager
        |
        v
RunalystWidgetsBundle (@main) -> RunalystTrackLiveActivity (ActivityConfiguration)
  |-- Dynamic Island (expanded leading/trailing/center/bottom, compactLeading/Trailing, minimal)
  |     +-- DynamicIslandTrackDotView
  +-- Lock Screen (LockScreenLiveActivityRootView)
        |-- phase == .completed && completedDebrief != nil -> completedDebriefView(debrief:)
        +-- activeWorkoutView(state:)
              |-- .track   -> LiveActivityTrackView -> DynamicIslandTrackDotView
              |-- .metrics -> LiveActivityMetricsView (2x2 telemetry grid + pace gauge)
              |-- .chart   -> LiveActivityChartView (8-min pace/HR canvas + up to 4 lap splits)
              +-- Interactive Bar: Button(CycleLiveActivityViewIntent) + Button(ToggleWatchWorkoutPauseIntent)
```

## Module / File Map

### Swift Sources

| File | Key Types & Entry Points | Responsibility |
| :--- | :--- | :--- |
| [`RunalystTrackLiveActivity.swift`](RunalystTrackLiveActivity.swift) | `RunalystWidgetsBundle` (`@main`), `RunalystTrackLiveActivity` (`Widget` / `ActivityConfiguration`), `LockScreenLiveActivityRootView` (`activeWorkoutView(state:)`, `completedDebriefView(debrief:)`) | WidgetKit entry point, Dynamic Island regions (`expanded`, `compactLeading`, `compactTrailing`, `minimal`), Lock Screen active/debrief switcher, and interactive `LiveActivityIntent` action bar. |
| [`LiveActivityTrackViews.swift`](LiveActivityTrackViews.swift) | `LiveActivityTrackView`, `LiveActivityMetricsView`, `LiveActivityChartView` | Renders the three `LiveActivityDisplayMode` Lock Screen presentations: 400m lap progress bar, 2x2 high-contrast telemetry grid with pace gauge, and rolling 8-minute trajectory canvas with recent lap splits. |
| [`RunnerTrackAvatarView.swift`](RunnerTrackAvatarView.swift) | `TrackOvalShape`, `RunnerTrackAvatarView`, `DynamicIslandTrackDotView` | Draws the 64-step 400m stadium oval (`LiveTrackCore.trackOvalPoint`), oval runner avatar (`figure.run`/`figure.walk`), and linear 400m runway with 100m/200m/300m ticks and ghost pacer dot. |

### Extension Configuration & Cross-Target Shared Source

| File | Key Symbols / Keys | Responsibility |
| :--- | :--- | :--- |
| [`Info.plist`](Info.plist) | `NSExtensionPointIdentifier` (`com.apple.widgetkit-extension`), `CFBundlePackageType` (`XPC!`) | Configures the `.appex` extension bundle metadata for WidgetKit hosting. |
| [`RunalystWidgets.entitlements`](RunalystWidgets.entitlements) | `<dict/>` (extension entitlements plist) | Code-signing entitlements file referenced by the `RunalystWidgets` Xcode target (`CODE_SIGN_ENTITLEMENTS`). |
| [`../Runalyst/Shared/RunalystTrackActivityAttributes.swift`](../Runalyst/Shared/RunalystTrackActivityAttributes.swift) | `RunalystTrackActivityAttributes`, `RunalystAppGroup`, `RunalystLiveActivityBridge`, `CycleLiveActivityViewIntent`, `ToggleWatchWorkoutPauseIntent`, `Color.init(token:)` | Cross-target file compiled into both `Runalyst` and `RunalystWidgets` defining ActivityKit attributes, App Group/Darwin IPC constants, interactive intents, and `LiveTrackCore` color mapping. |

## Key Invariants & Contracts

- **Cross-Target Contract (`../Runalyst/Shared/README.md`)**:
  - `RunalystWidgets` compiles `Runalyst/Shared/RunalystTrackActivityAttributes.swift` directly alongside its own 3 Swift files and embeds inside `Runalyst.app` (`Embed Foundation Extensions` + `PBXTargetDependency`).
  - `RunalystAppGroup.suiteName` is `"group.com.runalyzer.Runalyzer"` (`RunalystAppGroup.userDefaults` falls back to `.standard` if the suite is unavailable).
  - Interactive Lock Screen buttons bind to `CycleLiveActivityViewIntent` (cycles `.track -> .metrics -> .chart` across active `Activity<RunalystTrackActivityAttributes>.activities` and persists `runalyst_live_activity_display_mode`) and `ToggleWatchWorkoutPauseIntent` (writes `pendingWatchRemoteCommand` + `pendingWatchRemoteCommandTimestamp` and posts Darwin notification `"com.runalyzer.Runalyzer.remoteCommandPending"` via `CFNotificationCenterGetDarwinNotifyCenter()`). Both intents set `isDiscoverable = false`.
- **Lock Screen & Dynamic Island Presentation**:
  - `LockScreenLiveActivityRootView` renders `completedDebriefView(debrief:)` when `snapshot.phase == .completed` and `snapshot.completedDebrief != nil`; otherwise it renders `activeWorkoutView(state:)` with `.activityBackgroundTint(Color.black.opacity(0.85))`, `.activitySystemActionForegroundColor(.white)`, and `.environment(\.colorScheme, .dark)`.
  - Segment metadata on `ContentState` (`segmentTitle`, `segmentIndexLabel`, `segmentRemainingSeconds`) takes precedence over `snapshot.segment*` fields and formats via `WatchLiveRunSnapshot.formatSegmentStepLabel` and `WatchLiveRunSnapshot.formatSegmentRemaining`.
  - When `!isWatchReachable`, the remote Pause/Resume button displays `"Watch Offline"` (`applewatch.slash`) and applies `.disabled(true)`.
  - Ghost pacer markers in both `DynamicIsland` bottom region and `LiveActivityTrackView` are suppressed whenever `snapshot.phase == .calibrating` or `trackSnapshot?.isGhostVisible == false`.
- **Delegation to `RunalystCore` (`LiveTrackCore`)**:
  - Biometric colors (`electricBlue` for Pace, `vibrantGreen` for Cadence/Target, `neonPink` for Heart Rate, `calibratingBlue`, `recoverOrange`) must go through `Color(token:)` -> `LiveTrackCore.paletteRGB(for:)`.
  - `TrackOvalShape` (64 steps over `0.0...1.0`) and `RunnerTrackAvatarView` delegate stadium coordinates exclusively to `LiveTrackCore.trackOvalPoint(progress:)`.
  - All numeric telemetry uses `.font(.system(..., design: .rounded).monospacedDigit())` and combined VoiceOver summaries (`accessibilityElement(children: .combine)`).

## Verification & Gotchas

Build the `RunalystWidgets` scheme directly or run the host app test suite (which builds and embeds `RunalystWidgets.appex`):

```bash
DEVICE_NAME=$(xcrun simctl list devices available | grep -m 1 "iPhone" | sed -E 's/^[[:space:]]+//; s/ \([A-F0-9-]+\).*//')
xcodebuild -project Runalyst.xcodeproj -scheme RunalystWidgets -destination "platform=iOS Simulator,name=$DEVICE_NAME" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build
swiftlint --strict RunalystWidgets
```

Gotchas:
- **Target Membership for Shared Types**: Because `RunalystWidgets` is a separate `.appex` target (iOS 26.0, Swift 6.0) that links `RunalystCore` but does **not** import the `Runalyst` app module, any new type or helper needed by both the host app and Live Activity views must live in `RunalystCore` or `Runalyst/Shared/RunalystTrackActivityAttributes.swift` with membership in both targets.
- **App Group Entitlement Parity**: `RunalystWidgets/RunalystWidgets.entitlements` and `Runalyst/Runalyst.entitlements` do not currently declare `com.apple.security.application-groups` in the repository plist files; without provisioning that capability for `"group.com.runalyzer.Runalyzer"` on both targets, `RunalystAppGroup.userDefaults` falls back to each process's own `UserDefaults.standard` across the app/extension sandbox boundary.
- **WidgetKit & Lock Screen Budget Constraints**: Live Activity views run in a tightly memory- and height-constrained extension process—keep interactive buttons at `minHeight: 36`, cap rendered lap split chips to the pre-bounded `recentLapSplits` slice (up to 4) from `LiveTrajectorySummary`, avoid heavy timers/animations inside `body`, and preserve `ContentState` `decodeIfPresent` backward compatibility because active Live Activities survive across updates.
- **Host Info.plist Dependency**: Live Activities require `NSSupportsLiveActivities` in [`../Runalyst/Info.plist`](../Runalyst/Info.plist) on the host app target and `ActivityKit` throttling/lifecycle management in `LiveActivityManager` (2s coalesce window).
