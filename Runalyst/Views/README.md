# Views

`Runalyst/Views/` is the SwiftUI presentation layer (Layer 2D) of the Runalyst iOS/iPadOS app, rendering the 4-tab shell (`Dashboard`, `Workouts`, `Analysis`, `Settings`), run detail telemetry, Glass-Box explainers, and Apple Watch workout companion/launch surfaces. Following the Hollow View Doctrine, it explicitly does **not** own sports-science thresholds, interval segmentation math, baseline statistics, HealthKit ingestion loops, or `FoundationModels` prompt execution (delegated to `RunalystCore`, `Runalyst/Engine/`, `Runalyst/CoachingEngine/`, and `Runalyst/Managers/`).

## Architecture & Data Flow

```text
RunalystCore (Pure Math & Snapshots)
  + SwiftData (@Query RunRecord) + Managers/Engines (HealthKitManager, CoachingEngine,
    SessionSynthesisEngine, DailyTrainingStateStore, WatchCalibrationBridge)
        |
        v
ContentView TabView (Dashboard | Workouts | Analysis | Settings)
  |-- Tab 0: DashboardView -> WatchLiveCompanionBannerView, ActivityVolumeSummaryCard,
  |                           FitnessBaselineCard, RunListRowView -> RunDetailView
  |-- Tab 1: WorkoutsView  -> PrescribedSessionCardView, UpcomingScheduleCardView,
  |                           DrillsLibraryView, DrillInterstitialReadoutView
  |-- Tab 2: AnalysisDashboardView -> GoalReadinessCard, ProgressionChartView,
  |                                   OverstrideBiomechanicsView, LifetimeMilestonesCard
  |-- Tab 3: SettingsView  -> UserProfileView, PermissionsSyncSectionView,
  |                           DataManagementSectionView, OnboardingView, AboutRunalystView
        |
        v
Shared Presentation Primitives:
  - Components/   -> LiveTrackCompanionViews, ChartAudioGraphDescriptors, MilestoneAwardDetailSheet
  - DesignSystem/ -> RunalystDesignTokens, LiquidGlassCard, MiniStatTile, PillFilterStrip, GlassBoxExplainerSheet
```

- Subdirectories: [`Components/README.md`](Components/README.md) | [`DesignSystem/README.md`](DesignSystem/README.md)
- Parent app layer: [`../README.md`](../README.md)
- Pure math Reference Core: [`../../RunalystCore/README.md`](../../RunalystCore/README.md)

## Module / File Map

47 top-level Swift files grouped by tab and feature flow (plus 3 files in `Components/` and 5 in `DesignSystem/` = 55 total view files):

### 1. Dashboard Tab & Macro Cockpit (5 files)

| File | Key Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `DashboardView.swift` | `DashboardView` | Tab 0 root cockpit: time-range (`7 Days` / `30 Days`) and distance filters, live Watch companion banner, `@AppStorage`-cached AI coach directive/trends card, macro volume/baseline cards, and value-navigated `RunRecord` history list/grid. |
| `WatchLiveCompanionBannerView.swift` | `WatchLiveCompanionBannerView` | Hollow live Apple Watch workout banner over `WatchCalibrationBridge`: 3-column layout on iPad (`.regular`) or swipeable `TabView` on iPhone (`.compact`), plus remote Pause/Resume/End actions and post-run debrief card. |
| `ActivityVolumeSummaryCard.swift` | `ActivityVolumeSummaryCard` | Hollow renderer over `MacroVolumeSummary` (`MacroVolumeCore.evaluateVolumeSummary`) displaying aggregate distance, moving time, and workout classification breakdown. |
| `FitnessBaselineCard.swift` | `FitnessBaselineCard` | Displays rolling VO2 Max, baseline cadence, baseline pace, and workout density tier comparisons over the active dashboard window. |
| `RunListRowView.swift` | `RunListRowView` | Compact `LiquidGlass` history row showing classification/drill icon and color, relative timestamp, pause-trimmed distance, working pace, and working heart rate. |

### 2. Workouts Tab, Prescriptions & Drills Flow (8 files)

| File | Key Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `WorkoutsView.swift` | `WorkoutsView` | Tab 1 root view rendering `DailyTrainingState` (`.preRun` vs. `.completedToday` multi-session summary), `PrescribedSessionCardView`, microcycle horizon, `DrillsLibraryView` sheet, and Watch workout launch alerts. |
| `PrescribedSessionCardView.swift` | `WatchSessionLaunchState`, `PrescribedSessionCardView` | Canonical daily session card presenting Pre-Run Primer + Main Run (or Rest & Structural Recovery), indoor/outdoor toggle, rationale Glass-Box explainer, and `RunalystWatch` launch CTA. |
| `UpcomingScheduleCardView.swift` | `UpcomingScheduleCardView` | Color-coded weekly microcycle preview card (`MicrocycleDay`) categorizing rest, long run, speed/tempo, steady aerobic, and easy/recovery days. |
| `DrillsLibraryView.swift` | `DrillsLibraryView` | Browseable Runs & Drills catalog with `Outdoor`/`Indoor` segmented switcher, `PillFilterStrip` (`All`, `Foundation`, `Threshold`, `Speed`), and adaptive iPad 2-column grid. |
| `DrillPrimerCardView.swift` | `DrillCardMetric`, `DrillCardConfig`, `DrillPrimerCardView` | Renders an individual drill card (`PreRunDrillId`) with target cadence/HR metrics and starts `DrillInterstitialReadoutView` via `DrillPrescriptionDTO`. |
| `DrillDeckView.swift` | `DrillDeckView`, `DrillCardView` | Interactive swipeable deck of AI-generated `DrillRecommendation` cards with completion persistence (`isCompleted`) and step-by-step cue disclosure. |
| `DrillInterstitialReadoutView.swift` | `DrillInterstitialReadoutView` | Pre-Watch `.medium`/`.large` half-sheet bridging static prescriptions (`DrillReadout`, `DrillPrescriptionDTO`) to `RunalystWatch` launch with haptic confirmation and phase preview. |
| `WorkoutPhaseTimelineView.swift` | `WorkoutPhaseTimelineView` | Horizontally scrolling phase-block strip visualizing `[WorkoutPhase]` warm-up, ramp-up, work, and recovery intervals. |

### 3. Run Detail, Telemetry Charts & Execution Scorecards (16 files)

| File | Key Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `RunDetailView.swift` | `RunDetailView` | Single-run deep dive with incline-review and mixed-effort confirmation banners, `.task(id: runRecord.id)` drill auto-matching, `.refreshable` micro HealthKit refresh, and Glass-Box explainer sheets. |
| `RunDetailView+Cards.swift` | `RunDetailView` (`heroMetricsCard`, `secondaryBiomechanicsCard`, `performanceAndAnalysisSection`, `aiRunAnalysisCard`) | Composes hero Big-3 metrics, stride/running economy `MiniStatTile` grid, iPad `.regular` side-by-side scorecard + AI analysis layout, and `CoachingEngine` on-demand run analysis. |
| `RunDetailView+PillsAndHelpers.swift` | `RunAnalysisTakeawayItem`, `RunDetailView` (`takeawaySummary`, `environmentPill`, `classificationPill`, `updateClassification`) | Computes deterministic `RunTakeawaySummary` adapters, `Outdoor`/`Indoor` switcher (preserving `userSetIndoor`/`userSetOutdoor` tags), classification override menu (`TrainingCorrection`), and invalid drill-tag cleanup. |
| `DrillLinkControlView.swift` | `DrillLinkControlView` | Pill menu on `RunDetailView` to manually link, swap, or unlink a `PreRunDrillId` (`userLinkedDrill` / `userUnlinkedDrill` tags) and persist immediately. |
| `DrillExecutionScorecard.swift` | `DrillExecutionScorecard` | Evaluates and renders drill/aerobic target adherence badges, interval rep adherence pips, work/recovery cadence tiles, HR ceiling control, and expandable per-rep breakdowns. |
| `DrillExecutionScorecard+Evaluation.swift` | `DrillAdherenceTier`, `DrillDisplayRep`, `DrillAdherenceCalculation`, `DrillExecutionScorecard.calculateAdherence` | Aggregates primer-sliced telemetry (`TelemetrySliceCore`, `FramboiseCore`, `DrillIntervalEvaluator`) and `AerobicStrainEvaluation` into deterministic adherence tiers. |
| `DrillExecutionScorecard+Subviews.swift` | `DrillExecutionScorecard` (rep rows & metric tiles) | Renders expandable interval rep rows, cadence/HR/pace deltas, and `metricTile` helper views. |
| `IntervalPerformanceCard.swift` | `IntervalPerformanceCard` | Execution scorecard for unprescribed interval/fartlek workouts tracking rep pacing repeatability, cadence floor retention, and HR recovery drops. |
| `AdaptiveWorkoutTelemetryCard.swift` | `AdaptiveWorkoutTelemetryCard` | Context-driven telemetry switcher toggling between `HeartRateTrajectoryMapView` (aerobic/continuous) and `RunVarianceMapView` (intervals/cadence rhythm). |
| `HeartRateTrajectoryMapView.swift` | `HeartRateTrajectoryMapView` | Aerobic workout HR trajectory container highlighting Zone 2/3 ceilings, cardiac stability, and drift markers. |
| `HeartRateTrajectoryMapView+Chart.swift` | `HRPlotPoint`, `HeartRateTrajectoryMapView` (chart & scrubbing) | Swift Charts HR trajectory plot with interactive tactile scrubbing and `HRWaveAudioGraphDescriptor` VoiceOver support. |
| `RunVarianceMapView.swift` | `RunVarianceMapView` | Swift Charts pace/cadence surge and recovery phase visualizer with cadence floor overlay and `RunVarianceAudioGraphDescriptor`. |
| `HeroCardView.swift` | `HeroCardView`, `MetricView` | Legacy/secondary hero metric breakdown card comparing run metrics against time-locked `SessionSynthesisEngine` baselines. |
| `StatBox.swift` | `MetricPolarity`, `StatBox` | Compact `LiquidGlass` stat tile displaying a metric value and polarity-colored baseline delta arrow. |
| `ProactiveCoachCard.swift` | `ProactiveCoachCard` | Pre-run primer summary card computing readiness-adjusted duration/target via `ReadinessEvaluator` and `ReadinessModifier` and launching `DrillInterstitialReadoutView`. |
| `AIDisclaimerFooter.swift` | `AIDisclaimerFooter` | Standardized on-device Apple Intelligence + Apple Health privacy badges and coaching/medical disclaimer footer. |

### 4. Analysis Tab & Biomechanics Progression (5 files)

| File | Key Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `AnalysisDashboardView.swift` | `AnalysisDashboardView` | Tab 2 scroll container hosting `GoalReadinessCard`, `ProgressionChartView`, `AppleWatchBiomechanicsBridgeView`, and `LifetimeMilestonesCard`. |
| `GoalReadinessCard.swift` | `GoalReadinessCard`, `GoalSpecData` | Connects `UserProfileView` training goal and race target settings to empirical SwiftData readiness telemetry. |
| `ProgressionChartView.swift` | `ProgressionMetric`, `ChartTimeHorizon`, `ChartRunPoint`, `ChartSegment`, `ProgressionChartView` | Interactive multi-horizon Swift Charts longitudinal trend view (pace, cadence, HR, efficiency, VO2 Max) with `ProgressionAudioGraphDescriptor`. |
| `OverstrideBiomechanicsView.swift` | `BiomechanicalCardView`, `AppleWatchBiomechanicsBridgeView`, `CorrectiveCuesCardView`, `OverstrideBiomechanicsSheet` | Visualizes vertical oscillation / overstride kinematics and connects Apple Watch sensor insights to corrective cadence cues. |
| `LifetimeMilestonesCard.swift` | `MilestoneBadge`, `LifetimeMilestonesCard` | Computes lifetime distance/streak/PR badge specs (`RunalystCore`) and presents `MilestoneAwardDetailSheet` with `RunDetailView` navigation. |

### 5. Settings, Profile, Onboarding & Diagnostics (8 files)

| File | Key Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `SettingsView.swift` | `SettingsView` | Tab 3 `Form` managing unit system (`useMetricSystem`), default environment (`preferredWorkoutIsIndoor`, synced to Watch via `WatchCalibrationBridge`), permissions, data diagnostics, and walkthrough replay. |
| `UserProfileView.swift` | `UserProfileView` | Runner identity (`runnerName`, `runnerAge`, `userHeightCm`), `trainingGoal`, `userExperienceLevel` (`Auto` or override), and race date/finish-time/schedule preferences. |
| `PermissionsSyncSectionView.swift` | `PermissionsSyncSectionView` | Displays live Apple Health authorization status (`HealthKitManager`), triggers authorization requests, and deep-links to iOS Settings when already prompted. |
| `DataManagementSectionView.swift` | `DataManagementSectionView` | Houses "Resync Health Data & Rebuild AI Insights" (deletes `RunRecord` cache, clears `@AppStorage` headlines, resets `DailyTrainingStateStore`), DEBUG sample seeder, and CoreML `TrainingCorrection` reset. |
| `AboutRunalystView.swift` | `AboutRunalystView`, `AboutFeatureRow` | App overview, privacy pledge, and feature summary sheet/destination from `SettingsView`. |
| `OnboardingView.swift` | `OnboardingView` | Multi-page first-launch (and replayable) walkthrough introducing Runalyst telemetry, Glass-Box explainers, and HealthKit authorization onboarding. |
| `SyncProgressBannerView.swift` | `SyncProgressBannerView` | Floating bottom progress pill displayed via `ContentView.safeAreaInset` when background HealthKit calibration processes > 5 runs. |
| `AnimatedLoadingView.swift` | `AnimatedLoadingView` | Reusable animated runner/spinner loading indicator used during initial sync and LLM generation states. |

### 6. Glass-Box Explainer Modals & Preview / Tour Harness (5 files)

| File | Key Types / Entry Points | Responsibility |
| :--- | :--- | :--- |
| `MetricExplainerSheet.swift` | `MetricExplainerSheet` | Thin wrapper adapting `MetricExplainerInfo` into `GlassBoxExplainerSheet`. |
| `ReadinessMathModal.swift` | `ReadinessMathModal`, `TrainingLoadStatusBar`, `DrillCoachingCueBox`, `DrillPrescriptionPanel` | Exposes ACWR acute/chronic math, training load status bar, and drill prescription breakdown inside a modal sheet. |
| `RunClassificationExplainerSheet.swift` | `RunClassificationExplainerSheet` | Thin wrapper adapting `MetricDetailExplainer.classification` into `GlassBoxExplainerSheet`. |
| `AppStoreTourView.swift` | `AppStoreTourView` | Automated multi-screen presentation wrapper cycling `DashboardView` and `WorkoutsView` for App Store capture/demos. |
| `PreviewRouterView.swift` | `PreviewRouterView`, `RunDetailPreviewContainer`, `WorkoutsCompletedTodayPreview` | Routes `RUNALYST_PREVIEW_SCREEN` launch arguments/env vars directly to specific view states (`RUN_DETAIL*`, `DRILL_CARD`, `WORKOUTS`, etc.) for deterministic screenshot/UI verification. |

## Key Invariants & Contracts

- **Hollow View Doctrine & Reverse Air-Gap (`./assay.sh` Gate 1c)**:
  - Views are read-only renderers and platform adapters over `RunalystCore` structs (`MacroVolumeSummary`, `DailyTrainingState`, `RunTakeawaySummary`, `WatchLiveRunSnapshot`, `MilestoneBadgeSpec`).
  - Gate 1c literally greps `Runalyst/Views` (and `Runalyst/Models`, `RunalystWatch/Views`) for leaked threshold/duration patterns (`percentZone4 >`, `workingAvgHeartRate > (`, `raw >= 7 && raw <= 8`, `isRec ? 135 : 144`). Compute new thresholds or phase math in `RunalystCore` first, then bind in Views.
- **Sweaty Hands UX & iPad Proportionality (`horizontalSizeClass`)**:
  - Use `RunalystColor` (`heartRate` Neon Pink, `pace` Electric Blue, `cadence` Vibrant Green), `RunalystIcon`, `LiquidGlassCard` / `.liquidGlass(...)`, `SF Pro Rounded`, and `.monospacedDigit()`.
  - Interactive pills/buttons maintain `>= 44x44pt` hit targets with `UIImpactFeedbackGenerator` / `UISelectionFeedbackGenerator` feedback.
  - On `horizontalSizeClass == .regular` (iPad), `DashboardView`, `WorkoutsView`, `RunDetailView+Cards`, `DrillsLibraryView`, `WatchLiveCompanionBannerView`, and `AnalysisDashboardView` widen container `maxWidth` (`880`–`1040pt`) and place paired cards/columns side-by-side (`HStack` / 2-column `LazyVGrid`).
- **Dual-Scope Refresh Lifecycle**:
  - **Macro (`DashboardView` / `WorkoutsView`)**: `.refreshable` guards `!isSyncing`, runs `await onSync(false)` inside an unstructured `Task { ... }` so SwiftUI cancellation does not abort HealthKit ingestion, invalidates `DailyTrainingStateStore.shared`, clears `@AppStorage` cached headlines/bodies (`cachedHeadline_7Day`, `cachedBody_7Day`, `cachedHeadline_30Day`, `cachedBody_30Day`, `cachedHeadline_AllTime`, `cachedBody_AllTime`), and re-queries VO2 Max / republishes Watch context.
  - **Micro (`RunDetailView`)**: `.refreshable` invokes `HealthKitManager.shared.refreshWorkoutMetrics(for: runRecord, in: modelContext)` to recompute working metrics in-place while preserving manual user tags (`userLinkedDrill`, `userUnlinkedDrill`, `userSetIndoor`, `userSetOutdoor`, `userConfirmedClassification`, `drillTarget:*`) and `TrainingCorrection` records, then forces `CoachingEngine.shared.requestAnalysis(for: runRecord, force: true)`.
- **Headline Fingerprinting & `@AppStorage` Caching (`DashboardView`)**:
  - `DashboardView.checkAndFetchInsight()` computes `currentFingerprint = "\(trainingGoal)_\(dashboardTrajectorySynthesis.directiveCode)_\(DailyTrainingStateStore.computeFingerprint(runs: runRecords))"`, invalidating all `@AppStorage` headline/body caches when `lastInsightFingerprint` changes.
  - `SettingsView` -> `DataManagementSectionView` ("Resync Health Data & Rebuild AI Insights") clears the same `UserDefaults` keys alongside deleting `RunRecord` rows.
- **Navigation, SwiftData & Environment Discipline**:
  - Root tabs live in `ContentView.swift`; `DashboardView`, `WorkoutsView`, and `AnalysisDashboardView` own their own `NavigationStack`, while `SettingsView` is wrapped in a `NavigationStack` by `ContentView`.
  - Push `RunDetailView` via value-based `.navigationDestination(for: RunRecord.self)` or `.navigationDestination(item: $selectedRunForDetail)`.
  - Filter SwiftData `@Query` arrays with `!$0.isDeleted && $0.modelContext != nil` in computed projections (`DashboardView`) to avoid reading detached/deleted models during resync.

## Verification & Gotchas

Run the Reverse Air-Gap gate, lexicon audit, and strict SwiftLint on Views:

```bash
./assay.sh
swiftlint --strict Runalyst/Views
xcodebuild test -project Runalyst.xcodeproj -scheme Runalyst -destination 'platform=iOS Simulator,name=iPhone 16'
```

Gotchas:
- **Zero historical repair loops in `.task`**: Do not scan or mutate all historical `RunRecord` entries inside a view `.task` modifier; `RunDetailView.task(id: runRecord.id)` only reconciles missing tags/drill matches for the single inspected run and checks `guard !runRecord.isDeleted, runRecord.modelContext != nil`.
- **Unstructured `Task` inside `.refreshable`**: SwiftUI cancels `.refreshable` tasks if the user scrolls or switches tabs; `DashboardView` and `WorkoutsView` deliberately wrap `onSync(false)` in `Task { ... }` and await `syncTask.value`.
- **Legacy `HeroCardView.swift` vs `RunDetailView+Cards.swift`**: `RunDetailView` currently renders `heroMetricsCard` (from `RunDetailView+Cards.swift`) rather than `HeroCardView.swift`; check both before modifying hero metric presentation.
- **Availability gating**: Any view calling `CoachingEngine.shared` (`DashboardView`, `RunDetailView+Cards`, `RunDetailView`) must guard with `if #available(iOS 26.0, *)`.
