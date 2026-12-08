# Components

`Runalyst/Views/Components/` owns specialized reusable sub-views and accessibility chart descriptors shared across Runalyst's iPhone/iPad UI: Swift Accessibility Audio Graph descriptors, Apple Watch live-companion stadium track/metrics/chart pages, and the metallic milestone award detail sheet. It explicitly does **not** own WatchConnectivity transport, HealthKit queries, SwiftData persistence mutations, or sports-science threshold calculations (all owned by `RunalystCore` and upstream managers/models).

## Architecture & Data Flow

```text
RunalystCore (LiveTrackCore, WatchLiveRunSnapshot, MilestoneBadgeSpec)
  + Charts / Accessibility / RunRecord
        |
        v
Runalyst/Views/Components/
  - ChartAudioGraphDescriptors.swift -> AXChartDescriptorRepresentable adapters
  - LiveTrackCompanionViews.swift      -> Hollow WatchLiveRunSnapshot companion pages
  - MilestoneAwardDetailSheet.swift    -> Metallic medallion + qualifying RunRecord sheet
        |
        v
Top-Level Views: WatchLiveCompanionBannerView, HeartRateTrajectoryMapView,
                 RunVarianceMapView, ProgressionChartView, LifetimeMilestonesCard
```

- Parent layer: [`../README.md`](../README.md)
- Sibling design tokens & glass containers: [`../DesignSystem/README.md`](../DesignSystem/README.md)

## Module / File Map

| File | Key Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `ChartAudioGraphDescriptors.swift` | `HRWaveAudioGraphDescriptor`, `RunVarianceAudioGraphDescriptor`, `ProgressionAudioGraphDescriptor` | Implements `AXChartDescriptorRepresentable` to expose elapsed HR wave, cadence/pace variance, and longitudinal progression series to VoiceOver Audio Graphs. |
| `LiveTrackCompanionViews.swift` | `StadiumTrackShape`, `CompanionTrackPageView`, `CompanionMetricsPageView`, `CompanionChartPageView` | Hollow 400m stadium track oval (with cadence-synced 30 fps `TimelineView` avatar + ghost pacer), 2x2 monospaced telemetry grid + pace corridor gauge, and rolling 8-minute pace/HR `Canvas` chart + 400m lap split chips. |
| `MilestoneAwardDetailSheet.swift` | `HexagonShape`, `MetallicMedallionView`, `MilestoneAwardDetailSheet` | Renders Apple Fitness-style multi-bezel circular, split-horizon, and hexagonal medallions (`MilestoneBadgeSpec`) inside a `.medium`/`.large` detail sheet with locked progress bar or unlocked qualifying `RunRecord` navigation. |

## Key Invariants & Contracts

- **Hollow Companion Rendering (`LiveTrackCompanionViews.swift`)**:
  - `CompanionTrackPageView`, `CompanionMetricsPageView`, and `CompanionChartPageView` are strictly read-only views over `WatchLiveRunSnapshot` and `LiveTrackCore.trackOvalPoint(progress:)`.
  - Color mapping uses `Color(token:)` tokens from `RunalystCore` (`LiveBiometricStatusToken` / `electricBlue`, `vibrantGreen`, `neonPink`, `calibratingBlue`, `surgeTeal`, `recoverOrange`).
  - `TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: ...))` pauses automatically when `runnerStrideHz <= 0`.
- **Single-Source Milestone Provenance (`MilestoneAwardDetailSheet.swift`)**:
  - Medallion geometry (`medallionShape`), narrative prose (`earnedNarrativeProse`), and metric subtitles (`earnedMetricSubtitle`, `workoutCardMetricText`) come directly from `RunalystCore`'s `MilestoneBadgeSpec`.
  - Qualifying date formatting uses `DateFormatter` with `Locale(identifier: "en_US_POSIX")`.
  - Qualifying workout selection supports either an optional `onSelectWorkout` callback or value-based `NavigationLink(value: run)` wired to `.navigationDestination(for: RunRecord.self)`.
- **Audio Graph Axis Bounds (`ChartAudioGraphDescriptors.swift`)**:
  - All three `AXChartDescriptorRepresentable` structs clamp `maxX >= minX + 1.0` and `maxY >= minY + 10.0` (or `+ 0.1` for progression) to avoid degenerate zero-span `AXNumericDataAxisDescriptor` ranges on empty or single-point telemetry.

## Verification & Gotchas

Run the Assay Reverse Air-Gap check and SwiftLint against `Runalyst/Views/Components`:

```bash
./assay.sh
swiftlint --strict Runalyst/Views/Components
```

Gotchas:
- **Nested `NavigationStack` in `MilestoneAwardDetailSheet`**: `MilestoneAwardDetailSheet` wraps its content in a `NavigationStack` (with `.navigationBarHidden(true)` and `.navigationDestination(for: RunRecord.self)`) specifically so tapping the qualifying workout inside the modal sheet pushes `RunDetailView` when `onSelectWorkout` is `nil`.
- **Tuple-based Audio Graph Inputs**: `ChartAudioGraphDescriptors` takes raw Swift tuple arrays (`[(minute: Double, bpm: Double)]`, etc.) rather than SwiftData `@Model` objects, keeping chart accessibility decoupled from `RunRecord` persistence.
- **44pt Close Button**: `MilestoneAwardDetailSheet`'s dismiss `xmark.circle.fill` button explicitly sets `.frame(width: 44, height: 44)` and `.contentShape(Rectangle())` for Sweaty Hands accessibility.
