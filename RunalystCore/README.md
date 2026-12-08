# RunalystCore

`RunalystCore` is Layer 1 (the Reference Core) of Runalyst: a standalone, `Foundation`-only Swift Package (`swift-tools-version: 6.0`) that serves as the single source of mathematical truth for sports science, biomechanics, readiness, training-zone synthesis, adaptive Watch pacing, structured AI tool projections, and Wind Tunnel physics simulation. It explicitly does **not** own Apple HealthKit ingestion, SwiftData persistence, WatchConnectivity transport, SwiftUI rendering, WidgetKit presentation, or `FoundationModels` LLM execution (all owned by the upstream Foundry layers).

## Architecture & Data Flow

```text
+------------------------------------------------------------------------------+
|                       Upstream Foundry Consumers                             |
|                                                                              |
|  Runalyst/ (iOS App)             Runalyst/CoachingEngine/                    |
|  - HealthKitManager, Framboise-  - RunAnalyzerActor, CoachingEngine,         |
|    Engine, SessionSynthesis-       PhysiologicalDiagnosisEngine,             |
|    Engine, WatchCalibration-       TrainingZoneEngine, RunGrade,             |
|    Bridge, LiveActivityManager     AnalystChatTools                          |
|                                                                              |
|  RunalystWatch/ (watchOS)        RunalystWidgets/ (Live Activity)            |
|  - TelemetryEngine, PacingView-  - RunalystTrackLiveActivity,                |
|    Model, WorkoutManager,          LiveActivityTrackViews,                   |
|    MotionStreamService             RunnerTrackAvatarView                     |
+--------------------------------------+---------------------------------------+
                                       |
                   import RunalystCore | (Sendable value types & pure math)
                                       v
+------------------------------------------------------------------------------+
|                  RunalystCore Package (Layer 1 Reference Core)               |
|                                                                              |
|  Package.swift (Swift 6.0, ApproachableConcurrency; iOS 17 / macOS 14 /      |
|                 watchOS 10)                                                  |
|                                                                              |
|  [Sources/RunalystCore/]  --->  52 files across 10 domain subsystems         |
|    Telemetry -> Segmentation/Classification -> Diagnostics & Grading         |
|    Baselines/Readiness -> Training Zones/Synthesis/Horizon -> SessionPlan    |
|    Adaptive Pacing & Watch Sync | Orthogonal AI Tools | Wind Tunnel Oracle   |
|                                      ^                                       |
|                                      | @testable import RunalystCore         |
|  [Tests/RunalystCoreTests/] ---> 35 files (34 @Suite, 353 @Test, Swift Testing)
+------------------------------------------------------------------------------+
```

- Package manifest: [`Package.swift`](Package.swift)
- Pure domain library (52 files / 10 subsystems): [`Sources/RunalystCore/README.md`](Sources/RunalystCore/README.md)
- Swift Testing Crucible suite (35 files / 34 `@Suite` / 353 `@Test`): [`Tests/RunalystCoreTests/README.md`](Tests/RunalystCoreTests/README.md)
- Repository verification gate: [`../assay.sh`](../assay.sh)

## Module / File Map

| Path / Target | Kind | Scope & Contents | Link |
| :--- | :--- | :--- | :--- |
| `Package.swift` | Manifest | Declares `RunalystCore` library and `RunalystCoreTests` test target (`swift-tools-version: 6.0`, platforms `.iOS(.v17)`, `.macOS(.v14)`, `.watchOS(.v10)`, `ApproachableConcurrency`). | [`Package.swift`](Package.swift) |
| `Sources/RunalystCore/` | Library target (`RunalystCore`) | 52 Swift files across 10 subsystems: Domain Primitives, Telemetry & Working Stats, Classification & Segmentation, Baselines & Macro Analytics, Training Zones & Horizon, Drills & Adherence, Physiological Diagnostics & Grading, Adaptive Pacing & Watch Sync, Orthogonal AI Tools, and Wind Tunnel & Oracle. | [`Sources/RunalystCore/README.md`](Sources/RunalystCore/README.md) |
| `Tests/RunalystCoreTests/` | Test target (`RunalystCoreTests`) | 35 Swift files: 4 fixture/noise utilities (`GoldenTelemetryFixtures`, `GoldenTemporalFixtures`, `PacingSessionFixtures`, `TelemetryNoiseInjector`) + 31 Swift Testing (`import Testing`) suite files declaring 34 `@Suite` structs and 353 `@Test` cases (`0` `XCTest` cases). | [`Tests/RunalystCoreTests/README.md`](Tests/RunalystCoreTests/README.md) |

## Key Invariants & Contracts

- **Assay-Driven Air-Gap Constitution**: `Sources/RunalystCore/` may only `import Foundation`. Importing `HealthKit`, `SwiftData`, `CoreML`, `SwiftUI`, `FoundationModels`, or `OSLog` is forbidden (enforced by `./assay.sh` Gate 1).
- **Zero Wall-Clock Time**: `Date()` and `Calendar.current` are strictly forbidden inside `Sources/RunalystCore/` (enforced by `./assay.sh` Gate 1b). Time-dependent APIs require explicit `now: Date`, `DateInterval`, and `calendar: Calendar` parameters.
- **Swift 6 `ApproachableConcurrency`**: Both `RunalystCore` and `RunalystCoreTests` compile under `swift-tools-version: 6.0` with `.enableUpcomingFeature("ApproachableConcurrency")`. Core types are pure `Sendable` value types (`struct` / stateless `enum` namespaces) with zero `actor` or `@MainActor` declarations.
- **Reverse Air-Gap & Thin AI**: Upstream views, models, and `CoachingEngine` consume pre-computed `RunalystCore` verdicts, display snapshots, and prose-free `OrthogonalToolsCore` projections—never duplicating physiological thresholds (`./assay.sh` Gate 1c) or emitting scripted cliché prose (`./assay.sh` Gate 4).
- **The 5 Assay Quality Gates (`./assay.sh`)**:
  - **Gate 1 / 1b / 1c**: Framework Air-Gap, Zero Wall-Clock Determinism, and Reverse Air-Gap across `Runalyst/Views`, `Runalyst/Models`, and `RunalystWatch/Views`.
  - **Gate 2**: `swiftlint --strict` across `RunalystCore/Sources` and `RunalystWatch` (0 violations required).
  - **Gate 3**: Advisory `~500 LOC` modularity check per Core file (`>500 (OK)` is informational only and never fails the build; correctness and edge-case guards always take priority).
  - **Gate 4**: Grounded Voice Doctrine lexicon audit across `Runalyst/` and `RunalystCore/`.
  - **Gate 5**: Crucible execution via `swift test --package-path RunalystCore --quiet`.

## Verification & Gotchas

Run the full Assay (Gates 1–5) from the repository root:

```bash
./assay.sh
```

Run targeted Core checks directly:

```bash
swift test --package-path RunalystCore --quiet
swiftlint --strict RunalystCore/Sources
```

Gotchas:
- **Gate 1b literal token grep**: `./assay.sh` Gate 1b greps `RunalystCore/Sources` literally for `Date()` and `Calendar.current`; even mentioning those exact tokens in comments inside `Sources/` will fail Gate 1b.
- **Advisory >500 LOC status**: 15 source files exceed 500 LOC (up to 970 LOC in `AdaptivePacingCore+Presentation.swift`). Do not compress or artificially split files just for line count—Gate 3 is advisory (`>500 (OK)`).
- **Test lint coverage**: `./assay.sh` Gate 2 lints `RunalystCore/Sources` and `RunalystWatch`, not `RunalystCore/Tests`. Run `swiftlint --strict RunalystCore/Tests` explicitly when editing tests.
- **Test runner output**: `swift test` prints an empty `XCTest` `Executed 0 tests` line right before reporting the Swift Testing Crucible pass (`353 tests in 34 suites`).
