# Runalyst/CoachingEngine

`Runalyst/CoachingEngine/` is the Foundry-side AI orchestration, telemetry context assembly, and deterministic coaching bridge (`Layer 2B`). It translates `RunRecord` history, HealthKit/WeatherKit context, and pure `RunalystCore` math into locked training prescriptions, structured tool payloads, and serialized on-device `FoundationModels` insights—while explicitly **not** owning SwiftData schema definitions (`../Models/`), HealthKit workout ingestion (`../Managers/`), Watch connectivity (`../Services/`), or SwiftUI rendering (`../Views/`).

## Architecture & Data Flow

```text
  RunalystCore (Layer 1 Pure Math)             Runalyst App Layer (Layer 2A)
  [../../RunalystCore/README.md]               [../README.md]
    - RunGradeCore, TrainingZoneCore             - RunRecord, MacroProfile (SwiftData)
    - PhysiologicalDiagnosisCore                 - DailyTrainingStateStore, SessionSynthesisEngine
    - HistoricalQueryCore, WeatherProxyCore      - DashboardView, RunDetailView
    - OrthogonalToolsCore
                 |                                            |
                 +---------------------+----------------------+
                                       v
+------------------------------------------------------------------------------+
|                   Runalyst/CoachingEngine/ (Layer 2B)                        |
|                                                                              |
|  1. Deterministic Diagnosis & Context                                        |
|     PhysiologicalDiagnosisEngine + RunGrade + RecoveryTimeline               |
|     + TrainingZoneEngine -> WorkoutAnalysisContext (+ Formatting JSON)       |
|     HistoricalRunMatcher -> RunComparisonFacts / PerformanceArcFacts         |
|     CoachingAssetLibrary -> compactExplainers / MetricExplainerInfo          |
|                                                                              |
|  2. Background Analysis & On-Device FoundationModels (@available(iOS 26.0))  |
|     RunAnalyzerActor (@ModelActor) -> prepares 30-day RunDataForAI           |
|       -> CoachingEngine.shared -> ModelInferenceSerializer                   |
|       -> LanguageModelSession.respond(generating: RunInsight /               |
|          DashboardFatigueInsight) -> persists CoachingInsight & drills       |
|                                                                              |
|  3. Orthogonal Native Chat Tools (@available(iOS 26.0, *))                   |
|     AnalystChatTools: GetTrainingScheduleTool, GetReadinessAndWorkloadTool,  |
|     QueryWorkoutHistoryTool, InspectWorkoutTool, ExecuteCoachActionTool      |
+------------------------------------------------------------------------------+
```

- Layer 1 pure sports-science package: [`../../RunalystCore/README.md`](../../RunalystCore/README.md)
- Parent iOS app Foundry overview: [`../README.md`](../README.md)

## Module / File Map

### On-Device LLM Orchestration & Background Analysis

| File | Key Types & Entry Points | Responsibility |
| :--- | :--- | :--- |
| `CoachingEngine.swift` | `BaselineStats`, `RunDataForAI`, `AggregateRunDataForAI`, `DashboardFatigueInsight`, `SuggestedDrill`, `RunInsight`, `CoachingEngine`, `ModelInferenceSerializer` | Deduplicates per-run analysis tasks, serializes `FoundationModels` inference, builds bounded prompts, and provides localized fallbacks. |
| `RunAnalyzerActor.swift` | `RunAnalyzerActor` (`@ModelActor`, `generateAnalysis(for:force:)`, `deterministicPromptContexts(for:)`) | Computes 30-day rolling baselines and deterministic safety directives in the background before persisting `CoachingInsight` and `DrillRecommendation`s. |
| `AnalystChatTools.swift` | `UnifiedWorkoutToolResponse`, `HistoricalRunCatalog`, `RunComparisonFacts`, `PerformanceArcFacts`, `ScheduleDay`, `ReadinessFacts`, `GetTrainingScheduleTool`, `GetReadinessAndWorkloadTool`, `QueryWorkoutHistoryTool`, `InspectWorkoutTool`, `ExecuteCoachActionTool` | Defines strongly-typed JSON tool schemas and `@available(iOS 26.0, *)` `FoundationModels` `Tool` / `@Generable` argument contracts. |
| `CoachingAssetLibrary.swift` | `CoachingAssetLibrary`, `Asset`, `AssetDomain`, `WorkoutFeatureSet` | Provides deterministic canonical definitions as both compact 1–2 sentence LLM tool explainers and multi-section UI bottom-sheet copy. |

### Telemetry Context, Grading & Longitudinal Matching

| File | Key Types & Entry Points | Responsibility |
| :--- | :--- | :--- |
| `WorkoutAnalysisContext.swift` | `WorkoutEvaluationModality`, `IntervalRepEvaluation`, `SplitEvaluation`, `WorkoutAnalysisContext` | Synthesizes splits, interval reps, cardiac drift, stride archetype, environmental modifiers, run grade, physics verdicts, and locked prescriptions. |
| `WorkoutAnalysisContextFormatting.swift` | `WorkoutAnalysisContext.buildUnifiedWorkoutToolResponse()`, `unifiedWorkoutAnalysisJSON()`, `compactTelemetryAnalysis(focus:)` | Encodes `WorkoutAnalysisContext` into compact, sorted-key `UnifiedWorkoutToolResponse` JSON payloads for native tool responses. |
| `HistoricalRunMatcher.swift` | `HistoricalQueryCriteria`, `HistoricalRunMatcher` (`TelemetryData`, `ComparisonTelemetry`, `PerformanceArcAnalysis`), `RunRecord.toHistoricalCandidateSample` | Bridges SwiftData `RunRecord` pools to `HistoricalQueryCore` and `WorkoutMathCalculatorCore` for run lookups, 30-day arcs, and pairwise deltas. |

### Deterministic Diagnosis, Zones & Recovery Engines

| File | Key Types & Entry Points | Responsibility |
| :--- | :--- | :--- |
| `PhysiologicalDiagnosisEngine.swift` | `WeatherProxyEngine`, `PhysiologicalInput`, `PhysiologicalDiagnosisEngine` | Extracts HealthKit/WeatherKit ambient conditions (`WeatherProxyCore`) and adapts run telemetry into `PhysiologicalDiagnosisCore.evaluate`. |
| `TrainingZoneEngine.swift` | `LockedTrainingPrescription`, `TrainingZoneInput`, `TrainingZoneEngine` | Computes locked 5-zone pace matrices via `TrainingZoneCore`, handles subjective distress and cold-start fallbacks, and delegates prescriptions to `SessionSynthesisEngine`. |
| `RecoveryTimeline.swift` | `RecoveryTimeline` | Calculates deterministic 48h/72h hard-session recovery clearances and human-readable time phrases from `ReadinessRunSnapshot` and `ReadinessAssessment`. |
| `RunGrade.swift` | `RunGrade`, `RunGradeInput`, `RunGradeReport` | Delegates deterministic per-run performance grading to `RunalystCore.RunGradeCore`. |

## Key Invariants & Contracts

- **FoundationModels Gating & Compile Safety**: All `FoundationModels` `@Generable` structs, `Tool` conformances, `CoachingEngine`, and `RunAnalyzerActor` are gated behind `#if canImport(FoundationModels)` and `@available(iOS 26.0, *)`, with `#else` fallback stubs in `CoachingEngine.swift` when the SDK is unavailable.
- **Serialized Model Inference**: All `LanguageModelSession.respond` calls in `CoachingEngine` route through the private `ModelInferenceSerializer` actor (FIFO continuation queue) to prevent concurrent on-device model contention.
- **Orthogonal Native Tools & `OrthogonalToolsCore` Boundary**: `AnalystChatTools.swift` separates independent domains into 5 single-responsibility `Tool` endpoints (`getTrainingSchedule`, `getReadinessAndWorkload`, `queryWorkoutHistory`, `inspectWorkout`, `executeCoachAction`). Pure domain projections and safety rules live in `RunalystCore/Sources/RunalystCore/OrthogonalToolsCore.swift`; Swift emits structured facts/enums/JSON, never scripted conversational prose.
- **Deterministic Directives & Safety Overrides**: `RunAnalyzerActor` resolves fatigue (`paceDiff < 0 && hrDelta > 0`), indoor treadmill thermoregulation (`+8 BPM` tolerance without praising belt-enforced pacing), sub-floor cadence warnings, and drill targets deterministically in Swift before prompting. When fatigue is detected, Swift strips `trainingGoal` and injects recovery priority; `TrainingZoneEngine` likewise intercepts `isSubjectiveDistress` with `"FULL_REST_OVERRIDE"`.
- **TN3193 4,096-Token Budget Discipline**:
  - `CoachingAssetLibrary.selectExplainers` caps dynamic explainer maps to 4–6 compact summaries.
  - `WorkoutAnalysisContextFormatting` prefixes at most 12 interval reps or splits (`prefix(12)`), uses sorted compact JSON, and omits HR fields when `runRecord.isHeartRateSensorLowConfidence` is true (`sensor_lock_anomaly`).
  - `HistoricalRunMatcher.listRecentRuns` defaults to `limit: 10` summaries.
  - `@Generable` schemas use concise `@Guide` constraints (`MAX 2 DRILLS`, zero numbers in `observation`/`body`).
- **Sensor & Temporal Guardrails**:
  - `RunAnalyzerActor` skips AI insight generation (and deletes stale insights) if `workingAvgCadence <= 0 && workingAvgHeartRate <= 0`.
  - Runs older than 7 days omit `DrillRecommendation` creation.
  - `"All Time"` dashboard queries in `CoachingEngine.generateDashboardInsight` bypass LLM inference entirely and return deterministic milestone copy.
  - Every `LanguageModelSession.respond` call is wrapped in `do-catch` returning `String(localized:)` fallback insights.
- **Thread Safety**: `RunAnalyzerActor` executes SwiftData fetches (`$0.date >= thirtyDaysAgo && $0.date < targetDate`) inside its `@ModelActor` executor; `CoachingEngine` tracks `inFlightTasks` on `@MainActor` using `PersistentIdentifier` and spawns `Task.detached` per run.

## Verification & Gotchas

Run the full RunalystCore + reverse-air-gap + grounded-voice assay and iOS test suite:

```bash
./assay.sh
xcodebuild test -project Runalyst.xcodeproj -scheme Runalyst -destination 'platform=iOS Simulator,name=iPhone 16' \
  -only-testing:RunalystTests/CoachingEngineDataTests \
  -only-testing:RunalystTests/ToolPayloadSchemaTests \
  -only-testing:RunalystTests/DynamicAssetGroundingTests \
  -only-testing:RunalystTests/ProgressionAndTemporalScopingTests
swiftlint --strict Runalyst/CoachingEngine
```

Gotchas:
- **Dual `TrainingZoneEngine` paths**: Passing `runs.count > 1` routes next-session synthesis through `DailyTrainingStateStore.shared.resolveState` (updating the shared cache); passing 0 or 1 run calls `SessionSynthesisEngine.evaluateDailyState` directly to avoid polluting `DailyTrainingStateStore` during per-run `WorkoutAnalysisContext` or test evaluations.
- **Snake-case JSON keys**: `AnalystChatTools.swift` intentionally wraps `Codable` tool payload structs in `// swiftlint:disable identifier_name ... // swiftlint:enable identifier_name` to match the JSON schema expected by `FoundationModels` tools.
- **Cache invalidation after analysis**: `RunAnalyzerActor.generateAnalysis` invalidates `DailyTrainingStateStore.shared` on `@MainActor` after saving a new `CoachingInsight` so dashboard/Shortcut caches refresh cleanly.
