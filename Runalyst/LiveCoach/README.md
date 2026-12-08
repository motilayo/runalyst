# Runalyst/LiveCoach

`Runalyst/LiveCoach/` is the Foundry-side real-time audio metronome, haptic cueing, and `WorkoutKit` cadence translation bridge (`Layer 2B`). It adapts pure deterministic calculations from `RunalystCore` (`LiveMetronomeCore`) to Apple platform hardware (`AVFoundation`, `UIKit`/`WatchKit` haptics, and `WorkoutKit`), while explicitly **not** owning live Watch workout GPS/HR streaming or `AdaptivePacingCore` interval state machines (which run in `RunalystWatch/TelemetryEngine.swift` and `RunalystWatch/PacingViewModel.swift`).

## Architecture & Data Flow

```text
  RunalystCore (Layer 1 Pure Math)             Foundry Consumers (iOS & Watch)
  [../../RunalystCore/README.md]               [../README.md]
    - LiveMetronomeCore:                         - DrillInterstitialReadoutView
      * parsePrescription(_:targetSPM:)            (pre-run iOS cadence metronome preview)
      * beatIntervalSeconds(forTargetSPM:)       - RunalystTests: LiveCoachEngineTests,
      * shouldTriggerCorrectiveHaptic(...)         LiveCoachDTOCodableTests
      * shouldTriggerDutyCycledHaptic(...)
      * HapticFeedbackMode
                 |                                            |
                 +---------------------+----------------------+
                                       v
+------------------------------------------------------------------------------+
|                   Runalyst/LiveCoach/LiveCoachEngine.swift                   |
|                                                                              |
|  - @MainActor LiveCoachEngine (iOS 17.0+, watchOS 10.0+)                     |
|  - Audio: AVAudioSession (.playback, .mixWithOthers) + AVAudioEngine         |
|           + AVAudioPlayerNode playing synthesized 1050 Hz click PCM buffers  |
|  - Haptics: UIImpactFeedbackGenerator(.light) on iOS ticks;                  |
|             WKInterfaceDevice.current().play(.directionDown / .success)      |
|             on watchOS corrective cues and interval completion               |
|  - WorkoutKit: translate(prescription:targetSPM:) -> CustomWorkout?          |
+------------------------------------------------------------------------------+
```

- Layer 1 pure pacing and metronome math (`AdaptivePacingCore` / `LiveMetronomeCore`): [`../../RunalystCore/README.md`](../../RunalystCore/README.md)
- Parent iOS app Foundry overview: [`../README.md`](../README.md)

## Module / File Map

| File | Key Types & Entry Points | Responsibility |
| :--- | :--- | :--- |
| `LiveCoachEngine.swift` | `@available(iOS 17.0, watchOS 10.0, *) @MainActor public class LiveCoachEngine` (`toggleMetronome`, `startMetronome`, `stopMetronome`, `translate`, `shouldTriggerCorrectiveHaptic`, `shouldTriggerHaptic`, `triggerCues`, `intervalCompleted`) | Bridges `LiveMetronomeCore` cadence timing, prescription parsing, and duty-cycled haptic rules to `AVAudioEngine`, platform haptics, and `WorkoutKit.CustomWorkout`. |

## Key Invariants & Contracts

- **Pure Core Delegation**: All cadence math—beat interval derivation (`beatIntervalSeconds(forTargetSPM:)`), prescription string parsing (`parsePrescription(_:targetSPM:)`), corrective haptic thresholds (`shouldTriggerCorrectiveHaptic`), and duty-cycled gating (`shouldTriggerDutyCycledHaptic`)—is delegated directly to `RunalystCore.LiveMetronomeCore` with zero duplicated thresholds in `LiveCoachEngine`.
- **Silent Mode Precedence**: When `silentModeEnabled == true`, `startMetronome` is a no-op and `triggerCues` actively stops any running metronome while still evaluating and reporting corrective haptic triggers.
- **Test-Safe Audio Bypass**: `isRunningInTest` detects `XCTestCase` / `XCTestConfigurationFilePath` and skips `AVAudioSession` and `AVAudioEngine` hardware initialization so unit tests exercise state transitions (`isPlayingMetronome`, `triggerCues`) safely without simulator audio-session failures.
- **Audio Mixing**: `setupAudioIfNeeded()` configures `AVAudioSession` with category `.playback` and option `[.mixWithOthers]` so metronome clicks duck/mix cleanly alongside external music or podcasts.
- **Main-Actor Isolation & Nonisolated Haptic Query**: `LiveCoachEngine` is `@MainActor`-isolated for `AVAudioEngine` and `Timer` ownership, while `static func shouldTriggerHaptic(mode:currentSPM:targetSPM:intervalElapsedSeconds:)` is `nonisolated` so background pacing loops can query duty-cycled gating synchronously.
- **Adaptive Watch Pacing Boundary**: Live in-workout Watch cues (outdoor pace + cadence + HR vs. indoor cadence + HR) are driven by `AdaptivePacingCore` inside `RunalystWatch/`, whereas `LiveCoachEngine` handles click synthesis, preview metronome playback in `DrillInterstitialReadoutView`, and `LiveMetronomeCore` haptic/prescription bridging.

## Verification & Gotchas

Run the unit tests covering `LiveCoachEngine` and `LiveMetronomeCore`:

```bash
./assay.sh
xcodebuild test -project Runalyst.xcodeproj -scheme Runalyst -destination 'platform=iOS Simulator,name=iPhone 16' \
  -only-testing:RunalystTests/LiveCoachEngineTests \
  -only-testing:RunalystTests/LiveCoachDTOCodableTests
swiftlint --strict Runalyst/LiveCoach
```

Gotchas:
- **`WorkoutKit` Scheduling Removed**: `LiveCoachEngine.translate(prescription:targetSPM:)` constructs a `WorkoutKit.CustomWorkout` DTO, but the active Watch launch path uses `HKHealthStore.startWatchApp` + `WCSession` (`WatchCalibrationBridge`) into `RunalystWatch` rather than scheduling into Apple's native Workout app.
- **`AVAudioEngine` Input Format Coupling**: `generateClickBuffer` reads `audioEngine.outputNode.inputFormat(forBus: 0)` after `setupAudioIfNeeded()`; calling buffer generation before `audioEngine` is attached/configured in non-test environments can produce an invalid sample rate or channel count.
- **Platform Conditional Haptics**: `UIImpactFeedbackGenerator` fires on `#if os(iOS)` per metronome tick, whereas `WKInterfaceDevice.current().play(...)` is compiled only under `#if os(watchOS)`.
