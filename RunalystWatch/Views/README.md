# RunalystWatch/Views

`RunalystWatch/Views/` owns all SwiftUI watchOS workout presentation surfaces: pre-run session configuration, the horizontal/vertical workout pager, real-time track/metrics/trajectory gauges, workout controls, and the post-run debrief sheet. In accordance with the Hollow Views and Reverse Air-Gap doctrine, these views own **zero** physiological threshold math, Kalman filtering, sensor ingestion, or `HealthKit` / `WCSession` orchestration—all domain state arrives pre-formatted from [`../../RunalystCore/README.md`](../../RunalystCore/README.md) via [`../README.md`](../README.md) (`PacingViewModel`, `WorkoutManager`, `WatchContextStore`).

> Parent watchOS target: [`../README.md`](../README.md) · Wind Tunnel watch harness: [`../Debug/README.md`](../Debug/README.md) · Reference Core: [`../../RunalystCore/README.md`](../../RunalystCore/README.md) · iOS companion transport: [`../../Runalyst/Services/README.md`](../../Runalyst/Services/README.md)

## Architecture & Data Flow

```text
WatchContextStore.shared + PacingViewModel.shared + WorkoutManager.shared
  (RunalystCore: WatchResolvedSessionConfig, PacingDisplayState,
                 LiveTrackSnapshot, LiveTrajectorySummary, WatchRunDebrief)
        |
        v
StartRunView (pre-run hero, SessionPlan preview, Outdoor/Indoor, WatchRunIntent)
  |-- fullScreenCover(isPresented: workoutManager.isNavigatingToGauge)
  v
PacingGaugeView
  |-- Horizontal TabView (.page):
  |     |-- .controls  ---> WatchControlsView (Pause/Resume, End Run, Skip Segment, Voice Cues)
  |     |-- .main      ---> Vertical TabView (.verticalPage):
  |     |                     |-- .track   ---> WatchTrackView (3D 400m oval + ghost + runner dot)
  |     |                     |-- .metrics ---> WatchMetricsView (pace corridor gauge + 2x2 grid)
  |     |                     |-- .chart   ---> WatchTrajectoryChartView (Canvas traces + splits)
  |     |-- .nowPlaying --> WatchKit.NowPlayingView()
  |-- End Run overlay (.confirming -> .saving) ---> RunSummaryView (WatchRunDebrief)
```

## Module / File Map

| File | Key Types & Entry Points | Responsibility |
| :--- | :--- | :--- |
| [`WatchDesignTokens.swift`](WatchDesignTokens.swift) | `Color(token:)`, `WatchColor`, `WatchIcon`, `WatchAmbientAuraBackground`, `WatchLiquidGlassModifier`, `View.watchLiquidGlass(...)`, `WatchCompanionStatusPill`, `WatchSemanticMetricPill`, `WatchBezelTrackShape`, `WatchTransitionBanner` | Canonical watchOS OLED color palette (`LiveTrackCore.paletteRGB(for:)`), Liquid Glass styling, 9-segment bezel shape, and transition banner components. |
| [`StartRunView.swift`](StartRunView.swift) | `StartRunView` | Hollow pre-run lobby rendering `WatchCompanionPresentation`, `SessionPlan` segments, Outdoor/Indoor selector, and `WatchRunIntent` override list. |
| [`PacingGaugeView.swift`](PacingGaugeView.swift) | `WorkoutHorizontalPage`, `WorkoutMetricPage`, `PacingGaugeView` | Root active-workout host managing the 3-page horizontal pager, 3-page vertical metrics pager, End Run confirmation/saving overlays, and `RunSummaryView` presentation. |
| [`WatchControlsView.swift`](WatchControlsView.swift) | `WatchControlsView` | Left-swipe workout controls for Pause/Resume, End Run confirmation trigger, conditional Skip-to-Main-Run segment action, and `watchVoiceCuesEnabled` toggle. |
| [`WatchTrackView.swift`](WatchTrackView.swift) | `WatchTrackView` | 3D perspective-tilted 400m stadium oval (`LiveTrackCore.trackOvalPoint`), runner/ghost dots, center HUD, segment header, and compact bottom stats strip. |
| [`WatchMetricsView.swift`](WatchMetricsView.swift) | `WatchMetricsView` | Sweat-proof 2x2 biometric grid (Pace, Cadence, Heart Rate, Lap/Elapsed), linear normalized pace corridor gauge, prioritized header bar, and top transition banner. |
| [`WatchTrajectoryChartView.swift`](WatchTrajectoryChartView.swift) | `WatchTrajectoryChartView` | `Canvas` chart rendering the green target pace corridor, Neon Pink HR trace, Electric Blue pace trace, and the 4 most recent `TrackLapSplit` chips. |
| [`RunSummaryView.swift`](RunSummaryView.swift) | `RunSummaryView` | Post-run debrief sheet rendering `WatchRunDebrief` distance/averages, `PACING`/`AEROBIC`/`CADENCE` takeaway bullets, and `Done` dismissal action. |

## Key Invariants & Contracts

- **Hollow Views & Reverse Air-Gap (`./assay.sh` Gate 1c)**: `RunalystWatch/Views/` is explicitly scanned by `./assay.sh` Gate 1c (`LEAKED_MATH_PATTERN`). Views must never compute heart-rate zone thresholds, pace/cadence drift math, or workout phase arithmetic; all formatted strings, normalized coordinates (`0.0...1.0`), and accent tokens (`PacingAccentToken`) come from `PacingDisplayState`, `LiveTrackSnapshot`, `LiveTrajectorySummary`, `WatchResolvedSessionConfig`, and `WatchRunDebrief`.
- **Sweaty Hands Ergonomics & Typography**:
  - Primary interactive buttons (`StartRunView` CTA, Indoor/Outdoor buttons, `WatchControlsView` Pause/End/Skip/Voice tiles, `PacingGaugeView` End Run/Cancel buttons, `RunSummaryView` Done button) enforce `>= 44pt` hit targets (`minHeight: 44` to `70`).
  - Dynamic numeric readouts pair `.font(.system(..., design: .rounded))` with `.monospacedDigit()` (and `.contentTransition(.numericText())` on live track/metrics digits) to prevent horizontal jitter during motion.
  - Subconscious biometric color tokens are uniform across surfaces via `WatchColor` and `Color(token:)`: Electric Blue (`pace`), Neon Pink (`heartRate`), Vibrant Green (`cadence`), `surgeTeal`, `recoverAmber`, and `calibratingBlue`.
- **Segment Header Priority (`WatchMetricsView` / `WatchTrackView`)**: Prescribed `SessionPlan` segment headers (`segmentTitle` + `segmentRemainingFormatted` + `segmentIndexLabel · nextSegmentLabel`) take precedence over standalone block badges, refractory cooldown (`refractoryCountdownFormatted`), baseline calibration progress, and `deviationTitle`.
- **Unit & Voice Preference Sync**: Metric vs. imperial display uses `@AppStorage("useMetricSystem")`, and voice cue toggling uses `@AppStorage("watchVoiceCuesEnabled")`, matching `WatchContextStore` and `FeedbackDispatcher`.
- **End-of-Run State Machine (`PacingGaugeView`)**: Ending a workout transitions strictly through `EndWorkoutUIState` (`.idle` -> `.confirming` -> `.saving`), awaiting `workoutManager.endWorkout()` (or observing `pacingViewModel.completedDebrief`) before presenting `RunSummaryView`.

## Verification & Gotchas

Run the Reverse Air-Gap and strict Watch lint gates from the repository root:

```bash
./assay.sh
swiftlint --strict RunalystWatch
```

Build the `RunalystWatch` target for watchOS Simulator:

```bash
WATCH_SIM=$(xcrun simctl list devices available | grep -m 1 "Apple Watch" | sed -E 's/^[[:space:]]+//; s/ \([A-F0-9-]+\).*//')
xcodebuild -project Runalyst.xcodeproj -scheme RunalystWatch -destination "platform=watchOS Simulator,name=$WATCH_SIM" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build
```

Gotchas:
- **Preview Environment Injection (`RUNALYST_PREVIEW_SCREEN`)**: `StartRunView` suppresses `WatchContextStore.shared.requestLatestContextIfNeeded()` and `workoutManager.requestAuthorizationIfNeeded()` when `RUNALYST_PREVIEW_SCREEN` is set, and `START_CUSTOM_OVERRIDE` pre-selects `.pushPerformance` for UI snapshot verification.
- **Wind Tunnel Authorization Skip**: `StartRunView.task` skips `requestAuthorizationIfNeeded()` when `WindTunnelWatchDriver.isActive` is true in `#if DEBUG` so automated simulator Wind Tunnel runs do not stall on a HealthKit permission sheet.
- **Skip-to-Main-Run Visibility**: `WatchControlsView` only shows the `"Skip to Main Run"` button when `pacingViewModel.displayState.nextSegmentLabel` is non-nil and non-empty—multi-segment `SessionPlan`s expose this during the primer segment and hide it once the final segment is active.
