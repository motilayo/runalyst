# docs

`docs/` is Runalyst's architectural knowledge base owning the product manifesto, system architecture overviews, AI/CoreML pipeline specs, SwiftData caching/migration guidance, `RunalystCore` development workflow, and immutable Architecture Decision Records (`docs/adr/`). It explicitly does **not** own executable source code (`../RunalystCore/README.md`, `../Runalyst/README.md`, `../RunalystWatch/README.md`) or automated verification scripts (`../assay.sh`, `../scripts/README.md`).

## Architecture & Data Flow

```text
BLUEPRINT.md (Product & UCD Manifesto)
  |
  +---> ARCHITECTURE.md (Forward/Reverse Air-Gap & Layer Boundaries)
  |       |---> CORE_DEVELOPMENT_GUIDE.md (TheMold -> Core -> Crucible -> Foundry)
  |       |---> AI_PIPELINE.md (CoreML 11-class + Directive Context + OrthogonalToolsCore)
  |       +---> DATA_SCHEMA.md (HealthKit Truth + SwiftData Cache Strategy)
  |
  +---> adr/README.md (Historical & Active ADRs 0001–0010 + template.md)
```

- Repository overview: [`../README.md`](../README.md)
- ADR index: [`adr/README.md`](adr/README.md)
- Code layers documented here: [`../RunalystCore/README.md`](../RunalystCore/README.md) · [`../Runalyst/README.md`](../Runalyst/README.md) · [`../RunalystWatch/README.md`](../RunalystWatch/README.md) · [`../scripts/README.md`](../scripts/README.md)

## Module / File Map

### Core Guides & Specifications (`docs/`)

| File | Topic | Responsibility |
| :--- | :--- | :--- |
| [`BLUEPRINT.md`](BLUEPRINT.md) | Product & UX Manifesto | Defines the Translation/Protection/Progression mandates, "Thick Client, Thin AI", "Sweaty Hands" UCD, accessibility, and iPhone vs. iPad proportionality. |
| [`ARCHITECTURE.md`](ARCHITECTURE.md) | System Architecture | Documents the Forward Air-Gap (`RunalystCore`), Reverse Air-Gap (Hollow Views/Adapters), and data flow from HealthKit/Watch through CoreML/FoundationModels. |
| [`AI_PIPELINE.md`](AI_PIPELINE.md) | CoreML & LLM Pipeline | Specifies the 11-feature / 11-class `RunalystClassifier`, synthetic retraining flow (`scripts/`), deterministic directive pattern, and `OrthogonalToolsCore` endpoints. |
| [`CORE_DEVELOPMENT_GUIDE.md`](CORE_DEVELOPMENT_GUIDE.md) | Core Authoring Workflow | Establishes the 4-step pipeline (`TheMold.swift` -> `[FeatureName]Core.swift` -> `RunalystCoreTests` -> Foundry adapter), `<Module>+Extension.swift` splitting, and module template. |
| [`DATA_SCHEMA.md`](DATA_SCHEMA.md) | Persistence & Migrations | Documents HealthKit-as-source-of-truth, raw vs. working metrics, disposable SwiftData cache recovery, and Optional-field lightweight migration rules. |

### Architecture Decision Records (`docs/adr/`)

| File | Status (per file) | Date | Responsibility |
| :--- | :--- | :--- | :--- |
| [`adr/README.md`](adr/README.md) | Index | 2026-10-11 | Master index table for ADRs `0001`–`0010` and 4-step authoring guidelines. |
| [`adr/template.md`](adr/template.md) | Template | — | Standard Markdown ADR template (Context, Decision Drivers, Options, Consequences, Links). |
| [`adr/0001-record-architecture-decisions.md`](adr/0001-record-architecture-decisions.md) | Accepted | 2026-09-18 | Establishes lightweight ADRs in `docs/adr/` for Runalyst architectural choices. |
| [`adr/0002-structural-sequence-parsing-for-interval-workouts.md`](adr/0002-structural-sequence-parsing-for-interval-workouts.md) | Accepted | 2026-09-18 | Work-only interval adherence and 1-to-1 sequence parsing for structured interval drills. |
| [`adr/0003-topological-signature-classification-for-run-types.md`](adr/0003-topological-signature-classification-for-run-types.md) | Accepted | 2026-09-24 | Replaces aggregate scalar thresholds with topological pacing/arc signatures to stop steady-run Fartlek misclassifications. |
| [`adr/0004-stride-length-biomechanical-analysis.md`](adr/0004-stride-length-biomechanical-analysis.md) | Accepted | 2026-09-24 | Integrates HealthKit `.runningStrideLength` into overstride/biomechanical coaching analysis. |
| [`adr/0005-dual-scope-refresh-and-healthkit-sync-lifecycle.md`](adr/0005-dual-scope-refresh-and-healthkit-sync-lifecycle.md) | Accepted | 2026-09-24 | Separates macro (`DashboardView`) sync from micro (`RunDetailView`) `refreshWorkoutMetrics` preserving manual overrides. |
| [`adr/0006-multi-signal-topological-interval-segmentation-and-progression-guardrails.md`](adr/0006-multi-signal-topological-interval-segmentation-and-progression-guardrails.md) | Accepted | 2026-09-28 | Centered 20-bucket local baseline, multi-signal cycle corroboration, and strict progression variance guardrails. |
| [`adr/0007-golden-telemetry-fixtures-and-biomechanical-test-veracity.md`](adr/0007-golden-telemetry-fixtures-and-biomechanical-test-veracity.md) | Accepted | 2026-09-28 | Introduces `GoldenTelemetryFixtures` and `TelemetryNoiseInjector` for realistic continuous sensor test coverage. |
| [`adr/0008-feature-vector-extraction-and-taxonomic-classification-engine.md`](adr/0008-feature-vector-extraction-and-taxonomic-classification-engine.md) | Proposed | 2026-10-02 | Defines 11-feature extraction and unified taxonomic classification across Swift and CoreML (`v6` training pipeline). |
| [`adr/0009-acute-readiness-modifier-and-acwr-drill-adaptation.md`](adr/0009-acute-readiness-modifier-and-acwr-drill-adaptation.md) | Accepted | 2026-10-04 | Applies Banister/ACWR acute readiness modifiers to adapt drill volume and target cadence safely. |
| [`adr/0010-indoor-treadmill-intelligence-and-rag-analyst-chat.md`](adr/0010-indoor-treadmill-intelligence-and-rag-analyst-chat.md) | Accepted | 2026-10-08 | Adds treadmill outlier filtering, incline-strain inference (`needsInclineReview`), and RAG analyst tool calling. |

## Key Invariants & Contracts

- **Product & Air-Gap Alignment**: All guides enforce "Thick Client, Thin AI", Forward/Reverse Air-Gap separation, and "Sweaty Hands" UCD (`44x44pt` hit targets, `.monospacedDigit()`, semantic color tokens).
- **ADR Lifecycle Hygiene**: New ADRs copy `docs/adr/template.md` to `docs/adr/NNNN-[short-title].md` with sequential 4-digit IDs and update `docs/adr/README.md`.
- **Historical Context vs. Current Code**: Code and layer READMEs (`../RunalystCore/README.md`, `../Runalyst/README.md`, `../RunalystWatch/README.md`) are authoritative when architecture evolves faster than point-in-time docs.

## Verification & Gotchas

Check Markdown links and ADR numbering consistency:

```bash
ls -1 docs/*.md docs/adr/*.md
```

Gotchas (observed drift between docs and current codebase):
- **Core summary scope in `ARCHITECTURE.md`**: `ARCHITECTURE.md` and `CORE_DEVELOPMENT_GUIDE.md` now reflect the 52-file `RunalystCore` package and the `~500 LOC` advisory soft modularity guideline (`GEMINI.md`, `assay.sh`); the module table in `ARCHITECTURE.md` remains a concise category summary rather than an exhaustive file list (see `../RunalystCore/Sources/RunalystCore/README.md` for all 52 files).
- **SwiftData schema versioning**: `DATA_SCHEMA.md` describes an earlier unversioned wipe-on-mismatch strategy, whereas `Runalyst/` now uses `RunalystSchemaV1` and `RunalystMigrationPlan` (see `../Runalyst/README.md` and `../Runalyst/Models/`).
- **WorkoutKit terminology in older docs**: `BLUEPRINT.md` and ADRs `0001`–`0009` predate the removal of WorkoutKit scheduling in favor of `RunalystWatch` (`SessionPlan` + `WCSession` + `HKHealthStore.startWatchApp`); `ARCHITECTURE.md` reflects the updated `RunalystWatch` path.
- **ADR status alignment**: ADR `0006` header and `docs/adr/README.md` are aligned as `Accepted` (matching its implementation in `IntervalSegmenterCore.swift` and `RunClassifierCore.swift`), whereas ADR `0008` remains `Proposed`.
