# RunalystTests/Models

`RunalystTests/Models/` owns unit and persistence-migration tests for SwiftData `@Model` entities, `RunalystSchemaV1` / `RunalystMigrationPlan`, drill templates, and LiveCoach DTO serialization. It explicitly does **not** own `DrillReadout` phase/card formatting tests ([`../Workouts/README.md`](../Workouts/README.md)) or pure `RunalystCore` `Codable` / `SessionPlanCore` contracts ([`../../RunalystCore/Tests/RunalystCoreTests/README.md`](../../RunalystCore/Tests/RunalystCoreTests/README.md)).

## Architecture & Data Flow

```text
SwiftData SchemaV1 (RunRecord, CoachingInsight, DrillRecommendation, TrainingCorrection)
  |-- On-disk SQLite reopen test via RunalystMigrationPlan (temp store URL)
  |-- Classification normalization, tag hygiene, and verticalRatio bounds
  v
DrillTemplate & PreRunDrill + LiveCoachEngine + DrillPrescriptionDTO
  |-- 30-day cadence target math & cue interpolation
  |-- JSON Codable round-trips & haptic trigger rules
  v
RunalystTests/Models (4 XCTestCase classes, 17 tests)
```

- Parent test suite overview: [`../README.md`](../README.md)
- Foundry targets under test: [`../../Runalyst/Models/README.md`](../../Runalyst/Models/README.md), [`../../Runalyst/Engine/README.md`](../../Runalyst/Engine/README.md), [`../../Runalyst/LiveCoach/README.md`](../../Runalyst/LiveCoach/README.md)
- App Foundry overview: [`../../Runalyst/README.md`](../../Runalyst/README.md)
- Layer 1 Core Crucible tests: [`../../RunalystCore/Tests/RunalystCoreTests/README.md`](../../RunalystCore/Tests/RunalystCoreTests/README.md)

## Module / File Map

| File | Tested Foundry Module(s) | Framework | Key Test Scenarios |
| :--- | :--- | :--- | :--- |
| [`DrillTemplateTests.swift`](DrillTemplateTests.swift) | `Runalyst/Models/DrillTemplate.swift` (`DrillTemplate`) | `XCTest` (`DrillTemplateTests`, 1 test) | Verifies 30-day baseline cadence target range calculation (`151 -> "155-161"`) and cue interpolation without echoing the raw baseline SPM. |
| [`LiveCoachDTOCodableTests.swift`](LiveCoachDTOCodableTests.swift) | `Runalyst/Models/PreRunDrillId.swift` (`DrillPrescriptionDTO`), `Runalyst/Engine/PreRunDrill.swift`, `Runalyst/Models/DrillTemplate.swift`, `Runalyst/LiveCoach/LiveCoachEngine.swift` | `XCTest` (`LiveCoachDTOCodableTests`, 5 tests) | Tests `DrillPrescriptionDTO` `Codable` round-trip, 10m/15m/30m drill duration scaling, `LiveCoachEngine.shouldTriggerHaptic` modes, 7d/5-run preload eligibility, and >7d recommendation eligibility. |
| [`RunRecordModelAndSchemaTests.swift`](RunRecordModelAndSchemaTests.swift) | `Runalyst/Models/RunRecord.swift`, `CoachingInsight.swift`, `DrillRecommendation.swift`, `RunalystMigrationPlan.swift`, `Runalyst/Views/OnboardingView.swift`, `AboutRunalystView.swift` | `XCTest` (`RunRecordModelAndSchemaTests`, 10 tests) | Tests `effectiveWorking*` fallbacks, insight/drill relationships, `RunalystSchemaV1` & `RunalystMigrationPlan` multi-launch SQLite reopen, `normalizedClassification`, `prescribedDrillName` tag & continuous-drill exclusions, `matchesFilter`, dashboard filter hygiene, onboarding callbacks, and `verticalRatio` stride guards (`>= 0.3m`). |
| [`TrainingCorrectionModelTests.swift`](TrainingCorrectionModelTests.swift) | `Runalyst/Models/TrainingCorrection.swift` (`TrainingCorrection`) | `XCTest` (`TrainingCorrectionModelTests`, 1 test) | Verifies `TrainingCorrection` initialization, label pair, 3-element `featureVector`, and `isProcessed == false` default. |

## Key Invariants & Contracts

- **Historical Drill Non-Relabeling Guard**: `RunRecordModelAndSchemaTests.testRunRecordPrescribedDrillNameAndExclusionOfTelemetry` proves that marking `DrillRecommendation.isCompleted = true` on a historical run's `insight` never retroactively relabels `RunRecord.prescribedDrillName`, and continuous aerobic workouts (`Zone 2 Run`, `Aerobic Flush`, `Recovery Jog`) or long runs without `userLinkedDrill` return `nil`.
- **Dashboard Filter Token Hygiene**: Canonical filter chips never expose raw diagnostic `framboiseTags` (`drill:*`, `drillIntervals:*`, `deadStopsTrimmed:*`, `prescribedDrill`) or legacy lowercase `"steady"`.
- **Schema Persistence Across Launches**: `testPersistentStoreReopenWithMigrationPlan` writes to a temporary file-backed `ModelContainer` with `RunalystMigrationPlan` and reopens it to catch breaking `RunalystSchemaV1` changes.

## Verification & Gotchas

```bash
DEVICE_NAME=$(xcrun simctl list devices available | grep -m 1 "iPhone" | sed -E 's/^[[:space:]]+//; s/ \([A-F0-9-]+\).*//')
xcodebuild -project Runalyst.xcodeproj -scheme Runalyst -destination "platform=iOS Simulator,name=$DEVICE_NAME" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO -only-testing:RunalystTests/RunRecordModelAndSchemaTests -only-testing:RunalystTests/DrillTemplateTests -only-testing:RunalystTests/LiveCoachDTOCodableTests -only-testing:RunalystTests/TrainingCorrectionModelTests test
swiftlint --strict RunalystTests/Models
```

- **Gotcha — View Coverage Inside Models**: `RunRecordModelAndSchemaTests` also constructs `OnboardingView` and `AboutRunalystView` to verify callback wiring; `RunalystTests` has no separate `Views/` directory.
