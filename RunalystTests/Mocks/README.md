# RunalystTests/Mocks

`RunalystTests/Mocks/` owns reusable protocol-conforming test doubles for Apple system frameworks used by `RunalystTests` (`XCTest`). It explicitly does **not** own production HealthKit queries (`../../Runalyst/Managers/README.md`), test fixture timelines (`../Engine/README.md`), or `RunalystCore` deterministic RNG/wind-tunnel doubles (`../../RunalystCore/Tests/RunalystCoreTests/README.md`).

## Architecture & Data Flow

```text
MockHealthStore (@unchecked Sendable, HKHealthStoreProtocol)
  |-- stubs: authorizationStatusToReturn, statusForAuthorizationRequestToReturn,
  |          requestAuthorizationError, enableBackgroundDeliveryError
  |-- records: requestAuthorizationCalled, requestedTypesToShare/Read,
  |            authorizationStatusCalled, enableBackgroundDeliveryCalled, executeQueryCalled
  v
HealthKitManager(healthStore: mockStore, isHealthDataAvailable: ...)
  v
RunalystTests/Managers/HealthKitManagerTests.swift (15 XCTest cases)
```

- Parent test suite overview: [`../README.md`](../README.md)
- Primary consumer suite: [`../Managers/README.md`](../Managers/README.md)
- Foundry target under test: [`../../Runalyst/Managers/README.md`](../../Runalyst/Managers/README.md)
- App Foundry overview: [`../../Runalyst/README.md`](../../Runalyst/README.md)
- Layer 1 Core Crucible tests: [`../../RunalystCore/Tests/RunalystCoreTests/README.md`](../../RunalystCore/Tests/RunalystCoreTests/README.md)

## Module / File Map

| File | Key Types & Entry Points | Tested Foundry Module(s) | Framework | Responsibility |
| :--- | :--- | :--- | :--- | :--- |
| [`MockHealthStore.swift`](MockHealthStore.swift) | `MockHealthStore` (`HKHealthStoreProtocol`, `@unchecked Sendable`) | `Runalyst/Managers/HealthKitManager.swift` (`HKHealthStoreProtocol`) | Test Double (Helper) | Captures HealthKit authorization, background-delivery, and `execute(_:)` calls and injects configurable status or error stubs without touching live HealthKit. |

## Key Invariants & Contracts

- **Protocol-Injected Isolation**: `MockHealthStore` implements `HKHealthStoreProtocol` (`requestAuthorization`, `authorizationStatus`, `statusForAuthorizationRequest`, `enableBackgroundDelivery`, `execute`) so `HealthKitManager` can be tested deterministically on simulator/CI without HealthKit entitlements or prompts.
- **No-Op Query Execution**: `execute(_ query: HKQuery)` only sets `executeQueryCalled = true` and does **not** invoke query result handlers; tests exercising `HKWorkout` or sample extraction inject closures (`workoutFetcher`, `runRecordExtractor`, `walkingWorkoutsFetcher`) directly on `HealthKitManager`.
- **Single-Run Stub State**: Stub flags and error properties are mutable instance fields; `XCTestCase` classes must instantiate a fresh `MockHealthStore()` per test in `setUp()`.

## Verification & Gotchas

Run the consumer tests in `RunalystTests/Managers/HealthKitManagerTests.swift` (and lint):

```bash
DEVICE_NAME=$(xcrun simctl list devices available | grep -m 1 "iPhone" | sed -E 's/^[[:space:]]+//; s/ \([A-F0-9-]+\).*//')
xcodebuild -project Runalyst.xcodeproj -scheme Runalyst -destination "platform=iOS Simulator,name=$DEVICE_NAME" CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO -only-testing:RunalystTests/HealthKitManagerTests test
swiftlint --strict RunalystTests/Mocks
```

- **Gotcha — `@unchecked Sendable`**: `MockHealthStore` uses `@unchecked Sendable` over unsynchronized mutable vars; keep callers `@MainActor`-isolated (as in `HealthKitManagerTests`) or do not mutate properties concurrently across tasks.
- **Gotcha — Inline Private Mocks Elsewhere**: Audio/speech mocks (`MockAudioSession`, `MockSpeechSynthesizer`) live privately inside [`../Managers/CompanionVoiceRelayTests.swift`](../Managers/CompanionVoiceRelayTests.swift) rather than in `RunalystTests/Mocks/`.
