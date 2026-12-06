import Foundation
@testable import RunalystCore
import Testing

@Suite("Adaptive Pacing Cadence Drift & Milestone Tests")
struct AdaptivePacingCadenceTests {

    private let standardProfile = AthleteCalibrationProfile(
        maxHR: 190.0,
        restingHR: 52.0,
        powerToHRTopQuartile: 2.50,
        isFallback: false
    )

    private let standardIntent = PacingSessionIntent(
        targetPaceSecondsPerKm: 300,
        intent: .steady,
        subjectiveDistress: false,
        validForDay: "2026-11-09"
    )

    // MARK: - Baseline Locking

    @Test("Cadence baseline locking: extracts and locks cadence baseline during calibration")
    func testCadenceBaselineLockingFromCalibration() {
        var core = AdaptivePacingCore(profile: standardProfile, intent: standardIntent, location: .outdoor)
        #expect(core.currentTargetCadenceSPM == nil)

        // Steady easy run has cadence 168.0 SPM
        let ticks = PacingSessionFixtures.makeSteadyEasyRun(durationSeconds: 605)
        for tick in ticks {
            _ = core.ingest(tick)
        }

        #expect(core.currentTargetCadenceSPM == 168)
    }

    @Test("Cadence baseline locking: explicit intent overrides extracted baseline")
    func testCadenceBaselineExplicitIntent() {
        let explicitIntent = PacingSessionIntent(
            targetPaceSecondsPerKm: 300,
            intent: .steady,
            subjectiveDistress: false,
            validForDay: "2026-11-09",
            targetCadenceSPM: 175
        )
        var core = AdaptivePacingCore(profile: standardProfile, intent: explicitIntent, location: .outdoor)
        #expect(core.currentTargetCadenceSPM == 175)

        let ticks = PacingSessionFixtures.makeSteadyEasyRun(durationSeconds: 605, cadence: 165.0)
        for tick in ticks {
            _ = core.ingest(tick)
        }

        #expect(core.currentTargetCadenceSPM == 175)
    }

    @Test("Cadence baseline locking: enforces 150 SPM cadence floor if baseline is low")
    func testCadenceBaselineFloorEnforcement() {
        var core = AdaptivePacingCore(profile: standardProfile, intent: standardIntent, location: .outdoor)
        let lowCadenceTicks = PacingSessionFixtures.makeSteadyEasyRun(durationSeconds: 605, cadence: 142.0)
        for tick in lowCadenceTicks {
            _ = core.ingest(tick)
        }

        #expect(core.currentTargetCadenceSPM == 150)
    }

    // MARK: - Cadence Drift Triggering & Cooldown

    @Test("Cadence drift alert: 12s continuous debounce triggers alert and 240s checkpoint cooldown suppresses duplicates")
    func testCadenceDriftDebounceAndCooldown() {
        var core = AdaptivePacingCore(profile: standardProfile, intent: standardIntent, location: .outdoor)
        for tick in PacingSessionFixtures.makeSteadyEasyRun(durationSeconds: 600, cadence: 168.0) {
            _ = core.ingest(tick)
        }
        #expect(core.currentTargetCadenceSPM == 168)

        var driftEvents: [PacingEvent] = []
        var currentTick = 601

        // 1. Advance until short-window cadence drops below 162 SPM (168 - 6)
        while currentTick < 650 {
            let tick = TelemetryTick(
                elapsedSeconds: TimeInterval(currentTick),
                heartRateBPM: 145.0,
                speedMetersPerSecond: 3.33,
                cadenceSPM: 155.0
            )
            _ = core.ingest(tick)
            currentTick += 1
            if let shortCadence = core.ringBuffer.shortWindowStats(for: .cadence),
               Double(Int(shortCadence.mean.rounded())) < Double(168) - core.configuration.cadenceDriftThresholdSPM {
                break
            }
        }
        #expect(driftEvents.isEmpty, "First tick entering cadence drop must not emit alert")

        // 2. Next 10 ticks in drop (total 11 seconds in drop; 11s < 12s debounce)
        for _ in 1...10 {
            let tick = TelemetryTick(
                elapsedSeconds: TimeInterval(currentTick),
                heartRateBPM: 145.0,
                speedMetersPerSecond: 3.33,
                cadenceSPM: 155.0
            )
            let res = core.ingest(tick)
            currentTick += 1
            for event in res.events {
                if case .cadenceDrift = event {
                    driftEvents.append(event)
                }
            }
        }
        #expect(driftEvents.isEmpty, "Debounce is 12s; 11s must not trigger cadence drift alert")

        // 3. 12th second triggers alert
        let tick12 = TelemetryTick(
            elapsedSeconds: TimeInterval(currentTick),
            heartRateBPM: 145.0,
            speedMetersPerSecond: 3.33,
            cadenceSPM: 155.0
        )
        let res12 = core.ingest(tick12)
        currentTick += 1
        for event in res12.events {
            if case .cadenceDrift(let current, let target, let delta) = event {
                #expect(current <= 162)
                #expect(target == 168)
                #expect(delta >= 6)
                driftEvents.append(event)
            }
        }
        #expect(driftEvents.count == 1, "12th consecutive second must trigger exactly one cadence drift alert")

        // 4. Next 280 ticks continue at 155 SPM (45s burst + 235s cooldown) -> suppressed
        for _ in 1...280 {
            let tick = TelemetryTick(
                elapsedSeconds: TimeInterval(currentTick),
                heartRateBPM: 145.0,
                speedMetersPerSecond: 3.33,
                cadenceSPM: 155.0
            )
            let res = core.ingest(tick)
            currentTick += 1
            for event in res.events {
                if case .cadenceDrift = event {
                    driftEvents.append(event)
                }
            }
        }
        #expect(driftEvents.count == 1, "Cadence drift alert must be suppressed during 240s post-burst cooldown")

        // 5. Next 5 ticks complete the 240s cooldown, then tick 286 fires second alert
        for _ in 1...5 {
            let tick = TelemetryTick(
                elapsedSeconds: TimeInterval(currentTick),
                heartRateBPM: 145.0,
                speedMetersPerSecond: 3.33,
                cadenceSPM: 155.0
            )
            let res = core.ingest(tick)
            currentTick += 1
            for event in res.events {
                if case .cadenceDrift = event {
                    driftEvents.append(event)
                }
            }
        }
        #expect(driftEvents.count == 2, "After 240s cooldown, next tick fires second cadence drift alert")
    }

    @Test("Cadence drift alert: momentary drop resets debounce accumulator")
    func testCadenceDriftRecoveryResetsDebounce() {
        var core = AdaptivePacingCore(profile: standardProfile, intent: standardIntent, location: .outdoor)
        for tick in PacingSessionFixtures.makeSteadyEasyRun(durationSeconds: 600, cadence: 168.0) {
            _ = core.ingest(tick)
        }

        var currentTick = 601
        // Advance until short-window cadence drops below 162 SPM
        while currentTick < 650 {
            let tick = TelemetryTick(
                elapsedSeconds: TimeInterval(currentTick),
                heartRateBPM: 145.0,
                speedMetersPerSecond: 3.33,
                cadenceSPM: 155.0
            )
            _ = core.ingest(tick)
            currentTick += 1
            if let shortCadence = core.ringBuffer.shortWindowStats(for: .cadence),
               Double(Int(shortCadence.mean.rounded())) < Double(168) - core.configuration.cadenceDriftThresholdSPM {
                break
            }
        }

        // 5 seconds in drop
        for _ in 1...5 {
            let tick = TelemetryTick(
                elapsedSeconds: TimeInterval(currentTick),
                heartRateBPM: 145.0,
                speedMetersPerSecond: 3.33,
                cadenceSPM: 155.0
            )
            _ = core.ingest(tick)
            currentTick += 1
        }

        // Recover to 180 SPM (healthy) until short-window cadence is above 162
        while currentTick < 700 {
            let recoverTick = TelemetryTick(
                elapsedSeconds: TimeInterval(currentTick),
                heartRateBPM: 145.0,
                speedMetersPerSecond: 3.33,
                cadenceSPM: 180.0
            )
            _ = core.ingest(recoverTick)
            currentTick += 1
            if let shortCadence = core.ringBuffer.shortWindowStats(for: .cadence),
               Double(Int(shortCadence.mean.rounded())) >= Double(168) - core.configuration.cadenceDriftThresholdSPM {
                break
            }
        }

        // Drop again for 8 seconds: must NOT trigger because previous debounce was reset
        var driftEvents: [PacingEvent] = []
        for _ in 1...8 {
            let tick = TelemetryTick(
                elapsedSeconds: TimeInterval(currentTick),
                heartRateBPM: 145.0,
                speedMetersPerSecond: 3.33,
                cadenceSPM: 155.0
            )
            let res = core.ingest(tick)
            currentTick += 1
            for event in res.events {
                if case .cadenceDrift = event {
                    driftEvents.append(event)
                }
            }
        }
        #expect(driftEvents.isEmpty, "Reset accumulator prevents premature triggering")
    }

    @Test("Cadence drift alert: absolute floor of 150 SPM triggers even with low target")
    func testCadenceDriftAbsoluteFloor() {
        let lowTargetIntent = PacingSessionIntent(
            targetPaceSecondsPerKm: 300,
            intent: .steady,
            subjectiveDistress: false,
            validForDay: "2026-11-09",
            targetCadenceSPM: 152
        )
        var core = AdaptivePacingCore(profile: standardProfile, intent: lowTargetIntent, location: .outdoor)
        for tick in PacingSessionFixtures.makeSteadyEasyRun(durationSeconds: 600, cadence: 152.0) {
            _ = core.ingest(tick)
        }

        // Running at 145 SPM (below 150 SPM absolute floor)
        var currentTick = 601
        while currentTick < 650 {
            let tick = TelemetryTick(
                elapsedSeconds: TimeInterval(currentTick),
                heartRateBPM: 145.0,
                speedMetersPerSecond: 3.33,
                cadenceSPM: 145.0
            )
            _ = core.ingest(tick)
            currentTick += 1
            if let shortCadence = core.ringBuffer.shortWindowStats(for: .cadence),
               Int(shortCadence.mean.rounded()) < core.configuration.cadenceFloorSPM {
                break
            }
        }

        // 11 more seconds (total 12 seconds in floor violation)
        var driftEvents: [PacingEvent] = []
        for _ in 1...11 {
            let tick = TelemetryTick(
                elapsedSeconds: TimeInterval(currentTick),
                heartRateBPM: 145.0,
                speedMetersPerSecond: 3.33,
                cadenceSPM: 145.0
            )
            let res = core.ingest(tick)
            currentTick += 1
            for event in res.events {
                if case .cadenceDrift = event {
                    driftEvents.append(event)
                }
            }
        }
        #expect(driftEvents.count == 1, "Dropping below 150 SPM floor triggers cadence drift alert")
    }

    // MARK: - Presentation & Feedback Specs

    @Test("Feedback specifications for cadenceDrift and splitMilestone")
    func testFeedbackSpecifications() {
        let cadenceEvent = PacingEvent.cadenceDrift(currentCadenceSPM: 158, targetCadenceSPM: 168, deltaSPM: 10)
        let cadenceSpec = cadenceEvent.feedbackSpec
        #expect(cadenceSpec.haptic == .retry)
        #expect(cadenceSpec.voiceCueText == nil)
        #expect(cadenceSpec.accentToken == .vibrantGreen)

        let splitEvent = PacingEvent.splitMilestone(splitIndex: 5, splitPaceSecondsPerKm: 285)
        let splitSpec = splitEvent.feedbackSpec
        #expect(splitSpec.haptic == .success)
        #expect(splitSpec.voiceCueText == "Kilometer 5, 4 minutes 45.")
        #expect(splitSpec.accentToken == .electricBlue)

        let exactEightMinSplit = PacingEvent.splitMilestone(splitIndex: 1, splitPaceSecondsPerKm: 480)
        #expect(exactEightMinSplit.feedbackSpec.voiceCueText == "Kilometer 1, 8 minutes.")
        let imperialExactSplit = exactEightMinSplit.feedbackSpec(useMetricSystem: false)
        #expect(imperialExactSplit.voiceCueText == "Mile 1, 8 minutes.")
        #expect(AdaptivePacingCore.formatSpokenDuration(61) == "1 minute 1")
        #expect(AdaptivePacingCore.formatSpokenDuration(45) == "45 seconds")
    }

    @Test("PacingDisplayState exposes formatted and numerical cadence")
    func testDisplayStateCadenceExposure() {
        let display = PacingDisplayState.initial(
            targetPaceSecondsPerKm: 300,
            adjustmentsEnabled: true,
            targetCadenceSPM: 170
        )
        #expect(display.targetCadenceSPM == 170)
        #expect(display.targetCadenceFormatted == "170 SPM")
        #expect(display.filteredCadenceSPM == nil)
        #expect(display.filteredCadenceFormatted == "--")

        var core = AdaptivePacingCore(profile: standardProfile, intent: standardIntent, location: .outdoor)
        let ticks = PacingSessionFixtures.makeSteadyEasyRun(durationSeconds: 610, cadence: 168.0)
        var lastDisplay: PacingDisplayState?
        for tick in ticks {
            let res = core.ingest(tick)
            lastDisplay = res.display
        }

        #expect(lastDisplay?.targetCadenceSPM == 168)
        #expect(lastDisplay?.targetCadenceFormatted == "168 SPM")
        #expect(lastDisplay?.filteredCadenceSPM == 168)
        #expect(lastDisplay?.filteredCadenceFormatted == "168 SPM")
    }

    @Test("Cadence drift alert: brief 1-3s nil pedometer gaps preserve drift accumulator and >3s gaps reset")
    func testCadenceNilGapSmoothingPreservesDebounceAndTriggersMetronome() throws {
        let plan = try #require(
            SessionPlanCore.makePlan(
                primer: nil,
                mainRun: MainRunPlanInput(
                    title: "Zone 2 Base",
                    durationMinutes: 20,
                    intensityZone: .zone2Base,
                    targetCadenceSPM: 154
                ),
                profile: standardProfile
            )
        )
        let indoorIntent = PacingSessionIntent(
            targetPaceSecondsPerKm: 330,
            intent: .easyAerobic,
            subjectiveDistress: false,
            validForDay: "2026-11-19",
            readinessHint: WatchReadinessHint(daysSinceLastRun: 2, calibratedCadenceFloorSPM: 154, isClearedForQuality: true),
            sessionPlan: plan
        )
        var core = AdaptivePacingCore(
            profile: standardProfile,
            intent: indoorIntent,
            location: .indoor,
            configuration: .forWatchCompanion(intent: .adaptiveBase)
        )

        // Settle 1..15 with nil pedometer samples for ticks 1..10 so 30s coverage stays < 0.80 when nil gap hits
        for sec in 1...15 {
            let cad: Double? = (sec <= 10) ? nil : 156.0
            _ = core.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 138.0, speedMetersPerSecond: 3.0, cadenceSPM: cad))
        }

        // Accumulate 8s of lagging indoor cadence (146 SPM vs 154 floor)
        for sec in 16...23 {
            let res = core.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 138.0, speedMetersPerSecond: 3.0, cadenceSPM: 146.0))
            #expect(!res.events.contains(where: { if case .cadenceDrift = $0 { return true }; return false }))
        }
        #expect(core.cadenceDriftContinuousSeconds == 8.0)

        // Inject 3-second nil pedometer dropout (24..26): cadenceDriftContinuousSeconds MUST hold at 8.0
        for sec in 24...26 {
            _ = core.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 138.0, speedMetersPerSecond: 3.0, cadenceSPM: nil))
        }
        #expect(core.cadenceNilGapSeconds == 3.0)
        #expect(core.cadenceDriftContinuousSeconds == 8.0)

        // Resume lagging cadence 146 SPM (27..30 -> 4 more ticks = 12s total) -> triggers .cadenceDrift + metronome burst
        var driftEvent: PacingEvent?
        for sec in 27...30 {
            let res = core.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 138.0, speedMetersPerSecond: 3.0, cadenceSPM: 146.0))
            if let found = res.events.first(where: { if case .cadenceDrift = $0 { return true }; return false }) {
                driftEvent = found
            }
        }
        #expect(core.cadenceNilGapSeconds == 0.0)
        #expect(driftEvent == .cadenceDrift(currentCadenceSPM: 146, targetCadenceSPM: 154, deltaSPM: 8))
        #expect(core.metronomeRamp.activeCue?.mode == .cadenceMetronome)

        // Also verify >3s dropout (4 consecutive nil resolved ticks) resets cadenceDriftContinuousSeconds to 0
        var resetCore = AdaptivePacingCore(
            profile: standardProfile,
            intent: indoorIntent,
            location: .indoor,
            configuration: .forWatchCompanion(intent: .adaptiveBase)
        )
        for sec in 1...15 {
            let cad: Double? = (sec <= 10) ? nil : 156.0
            _ = resetCore.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 138.0, speedMetersPerSecond: 3.0, cadenceSPM: cad))
        }
        for sec in 16...23 {
            _ = resetCore.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 138.0, speedMetersPerSecond: 3.0, cadenceSPM: 146.0))
        }
        #expect(resetCore.cadenceDriftContinuousSeconds == 8.0)
        for sec in 24...27 {
            _ = resetCore.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 138.0, speedMetersPerSecond: 3.0, cadenceSPM: nil))
        }
        #expect(resetCore.cadenceNilGapSeconds == 4.0)
        #expect(resetCore.cadenceDriftContinuousSeconds == 0.0)
    }
}
