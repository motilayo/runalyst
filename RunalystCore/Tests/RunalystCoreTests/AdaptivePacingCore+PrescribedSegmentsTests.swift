import Foundation
@testable import RunalystCore
import Testing

@Suite("Adaptive Pacing Core Prescribed Segments Tests")
struct AdaptivePacingPrescribedSegmentsTests {

    private let standardProfile = AthleteCalibrationProfile(
        maxHR: 192.0,
        restingHR: nil,
        powerToHRTopQuartile: 2.0,
        isFallback: false
    )

    private func makePairedPlan(
        profile: AthleteCalibrationProfile? = nil
    ) -> SessionPlan {
        let resolvedProfile = profile ?? standardProfile
        let plan = SessionPlanCore.makePlan(
            primer: PrimerPlanInput(
                title: "Cadence Pyramids",
                drillId: "cadencePyramids",
                durationMinutes: 10,
                targetCadenceSPM: 167,
                readinessState: "acuteFatigue"
            ),
            mainRun: MainRunPlanInput(
                title: "Zone 1 Recovery",
                durationMinutes: 20,
                intensityZone: .zone1Flush,
                targetCadenceSPM: 144,
                paceBandLowerSecPerKm: 390.0,
                paceBandUpperSecPerKm: 420.0
            ),
            profile: resolvedProfile,
            isPrimerCompleted: false
        )
        return plan ?? SessionPlan(segments: [])
    }

    private func makePairedIntent(plan: SessionPlan) -> PacingSessionIntent {
        PacingSessionIntent(
            targetPaceSecondsPerKm: 405,
            intent: .recovery,
            subjectiveDistress: false,
            validForDay: "2026-11-16",
            prescribedDrillTitle: "Cadence Pyramids",
            prescribedDrillId: "cadencePyramids",
            targetCadenceSPM: 167,
            prescribedDurationMinutes: 7,
            readinessHint: WatchReadinessHint(
                daysSinceLastRun: 4,
                recentWalkMeters48h: 9000.0,
                hadRecentCadenceFade: true,
                hadRecentBounce: false,
                calibratedCadenceFloorSPM: 150,
                isClearedForQuality: true
            ),
            sessionPlan: plan
        )
    }

    @Test("Full paired session executes steps, segment transition, banner TTL, and open-ended plan completion")
    func testPairedPlanStepSegmentAndCompletionLifecycle() {
        let plan = makePairedPlan()
        #expect(plan.segments.count == 2)
        var core = AdaptivePacingCore(
            profile: standardProfile,
            intent: makePairedIntent(plan: plan),
            location: .outdoor
        )

        // From second 0: not calibrating, segment 0 metadata populated
        let initialDisplay = core.currentDisplayState()
        #expect(initialDisplay.isCalibrating == false)
        #expect(initialDisplay.segmentTitle == "Cadence Pyramids")
        #expect(initialDisplay.segmentRemainingFormatted == "7:00")
        #expect(initialDisplay.segmentIndexLabel == "1/2")
        #expect(initialDisplay.nextSegmentLabel == "Next: Zone 1 Recovery · 20m")
        #expect(initialDisplay.targetCadenceSPM == nil)
        #expect(initialDisplay.targetPaceSecondsPerKm == nil)

        var stepEvents: [PacingEvent] = []
        var segmentEvents: [PacingEvent] = []
        var completeEvents: [PacingEvent] = []

        // Run through 7m primer (420s): Warm-up(90), Work(30), Walk(45), Work(30), Walk(45), Cool-down(180)
        for sec in 1...420 {
            let cadence: Double = ((91...120).contains(sec) || (166...195).contains(sec)) ? 167.0 : 120.0
            let result = core.ingest(
                TelemetryTick(
                    elapsedSeconds: TimeInterval(sec),
                    heartRateBPM: 132.0,
                    speedMetersPerSecond: 2.5,
                    cadenceSPM: cadence,
                    totalDistanceMeters: Double(sec) * 2.5
                )
            )
            for event in result.events {
                switch event {
                case .stepTransition:
                    stepEvents.append(event)
                case .segmentTransition:
                    segmentEvents.append(event)
                case .sessionPlanComplete:
                    completeEvents.append(event)
                default:
                    break
                }
            }

            if sec == 90 {
                // Transitioned from Warm-up (90s) to Work (target 167)
                #expect(core.currentTargetCadenceSPM == 167)
                #expect(result.display.activeTactileCue?.mode == .cadenceMetronome)
                #expect(result.display.bannerText == "Work · 167 SPM")
            }
            if (91...93).contains(sec) {
                // Banner remains visible through ticks 91, 92, 93 before clearing at 94
                #expect(result.display.bannerText == "Work · 167 SPM")
            }
            if sec == 94 {
                // 4s banner TTL expired (90, 91, 92, 93 shown -> cleared at 94)
                #expect(result.display.bannerText == nil)
            }
            if sec == 120 {
                // Transitioned from Work (30s) to Walk (target nil)
                #expect(core.currentTargetCadenceSPM == nil)
                #expect(result.display.activeTactileCue == nil)
                #expect(result.display.bannerText == "Walk")
            }
            if sec == 420 {
                // Segment 0 -> Segment 1 transition
                #expect(core.sessionPlanCursor?.segmentIndex == 1)
                #expect(core.sessionPlanCursor?.segmentActiveElapsedSeconds == 0)
                #expect(core.currentTargetCadenceSPM == 144)
                #expect(core.currentTargetPaceSecondsPerKm == 405)
                #expect(core.targetHRZoneCeilingBPM == 138)
                #expect(result.display.segmentTitle == "Zone 1 Recovery")
                #expect(result.display.segmentRemainingFormatted == "20:00")
                #expect(result.display.segmentIndexLabel == "2/2")
                #expect(result.display.nextSegmentLabel == nil)
                #expect(result.display.hrZoneSubtitle == "Z1 <= 138")
                #expect(result.display.bannerText == "Zone 1 Recovery · 20:00 · HR <= 138")
            }
        }

        // 5 transitions inside 6-step primer (steps 1..5)
        #expect(stepEvents == [
            .stepTransition(title: "Work", targetCadenceSPM: 167),
            .stepTransition(title: "Walk", targetCadenceSPM: nil),
            .stepTransition(title: "Work", targetCadenceSPM: 167),
            .stepTransition(title: "Walk", targetCadenceSPM: nil),
            .stepTransition(title: "Cool-down", targetCadenceSPM: nil)
        ])
        #expect(segmentEvents == [
            .segmentTransition(
                fromTitle: "Cadence Pyramids",
                toTitle: "Zone 1 Recovery",
                toDurationMinutes: 20,
                hrCeilingBPM: 138
            )
        ])
        #expect(completeEvents.isEmpty)

        // Complete 20m main run (421...1620)
        for sec in 421...1620 {
            let result = core.ingest(
                TelemetryTick(
                    elapsedSeconds: TimeInterval(sec),
                    heartRateBPM: 130.0,
                    speedMetersPerSecond: 1000.0 / 405.0,
                    cadenceSPM: 146.0,
                    totalDistanceMeters: 1050.0 + Double(sec - 420) * 2.47
                )
            )
            for event in result.events {
                if case .sessionPlanComplete = event {
                    completeEvents.append(event)
                }
            }
            if sec == 424 {
                #expect(result.display.bannerText == nil)
            }
        }

        #expect(core.isPlanComplete == true)
        #expect(core.sessionPlanCursor?.isComplete == true)
        #expect(completeEvents == [.sessionPlanComplete(title: "Zone 1 Recovery")])

        // Open-ended recording continues cleanly after plan completion
        for sec in 1621...1630 {
            let result = core.ingest(
                TelemetryTick(
                    elapsedSeconds: TimeInterval(sec),
                    heartRateBPM: 128.0,
                    speedMetersPerSecond: 2.47,
                    cadenceSPM: 146.0
                )
            )
            #expect(!result.events.contains {
                if case .sessionPlanComplete = $0 { return true }
                return false
            })
            #expect(core.isPlanComplete == true)
        }
    }

    @Test("Pause freezes segment and step countdowns and banner TTL")
    func testPauseFreezesCountdowns() {
        let plan = makePairedPlan()
        var core = AdaptivePacingCore(
            profile: standardProfile,
            intent: makePairedIntent(plan: plan),
            location: .outdoor
        )

        // Advance 30 active seconds
        for sec in 1...30 {
            _ = core.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 125, speedMetersPerSecond: 2.5, cadenceSPM: 150))
        }
        #expect(core.sessionPlanCursor?.segmentActiveElapsedSeconds == 30)
        #expect(core.sessionPlanCursor?.stepActiveElapsedSeconds == 30)
        #expect(core.currentDisplayState().segmentRemainingFormatted == "6:30")

        // Pause for 60 ticks
        for sec in 31...90 {
            let res = core.ingest(
                TelemetryTick(
                    elapsedSeconds: TimeInterval(sec),
                    heartRateBPM: 110,
                    speedMetersPerSecond: 0.0,
                    cadenceSPM: 0.0,
                    isPaused: true
                )
            )
            #expect(res.events.isEmpty)
            #expect(res.display.segmentRemainingFormatted == "6:30")
        }

        #expect(core.sessionPlanCursor?.segmentActiveElapsedSeconds == 30)
        #expect(core.sessionPlanCursor?.stepActiveElapsedSeconds == 30)

        // Resume at 91 -> cursor ticks to 31
        let resumed = core.ingest(
            TelemetryTick(elapsedSeconds: 91, heartRateBPM: 128, speedMetersPerSecond: 2.5, cadenceSPM: 152, isPaused: false)
        )
        #expect(core.sessionPlanCursor?.segmentActiveElapsedSeconds == 31)
        #expect(resumed.display.segmentRemainingFormatted == "6:29")

        // Advance to step transition at active sec 90 (elapsed 150) -> banner appears, pause freezes TTL
        for sec in 92...150 {
            _ = core.ingest(
                TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 132, speedMetersPerSecond: 2.5, cadenceSPM: 167)
            )
        }
        #expect(core.currentDisplayState().bannerText == "Work · 167 SPM")

        for sec in 151...160 {
            let paused = core.ingest(
                TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 118, speedMetersPerSecond: 0, cadenceSPM: 0, isPaused: true)
            )
            #expect(paused.display.bannerText == "Work · 167 SPM")
        }
        // Active ticks resume: 3 remaining ticks stay visible, 4th clears banner
        for sec in 161...163 {
            let active = core.ingest(
                TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 132, speedMetersPerSecond: 2.5, cadenceSPM: 167)
            )
            #expect(active.display.bannerText == "Work · 167 SPM")
        }
        let cleared = core.ingest(
            TelemetryTick(elapsedSeconds: 164, heartRateBPM: 132, speedMetersPerSecond: 2.5, cadenceSPM: 167)
        )
        #expect(cleared.display.bannerText == nil)
    }

    @Test("skipToNextSegment advances immediately from primer to main run and is no-op on final segment")
    func testSkipToNextSegment() {
        let plan = makePairedPlan()
        var core = AdaptivePacingCore(
            profile: standardProfile,
            intent: makePairedIntent(plan: plan),
            location: .outdoor
        )

        for sec in 1...240 {
            _ = core.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 132, speedMetersPerSecond: 2.5, cadenceSPM: 160))
        }

        let skipEvents = core.skipToNextSegment()
        #expect(skipEvents == [
            .segmentTransition(
                fromTitle: "Cadence Pyramids",
                toTitle: "Zone 1 Recovery",
                toDurationMinutes: 20,
                hrCeilingBPM: 138
            )
        ])
        #expect(core.sessionPlanCursor?.segmentIndex == 1)
        #expect(core.sessionPlanCursor?.segmentActiveElapsedSeconds == 0)
        #expect(core.currentTargetCadenceSPM == 144)
        #expect(core.targetHRZoneCeilingBPM == 138)

        let displayAfterSkip = core.currentDisplayState()
        #expect(displayAfterSkip.segmentTitle == "Zone 1 Recovery")
        #expect(displayAfterSkip.segmentRemainingFormatted == "20:00")
        #expect(displayAfterSkip.segmentIndexLabel == "2/2")
        #expect(displayAfterSkip.nextSegmentLabel == nil)
        #expect(displayAfterSkip.hrZoneSubtitle == "Z1 <= 138")
        #expect(displayAfterSkip.bannerText == "Zone 1 Recovery · 20:00 · HR <= 138")

        // Skipping again on final segment is a no-op
        let secondSkip = core.skipToNextSegment()
        #expect(secondSkip.isEmpty)
        #expect(core.sessionPlanCursor?.segmentIndex == 1)
    }

    @Test("attachSessionPlan accepts late plan before settle window, preserves baseline/elapsed, and rejects after 15s or segment 1")
    func testAttachSessionPlanWindowAndPreservation() {
        let legacyIntent = PacingSessionIntent(
            targetPaceSecondsPerKm: 330,
            intent: .easyAerobic,
            subjectiveDistress: false,
            validForDay: "2026-11-16",
            sessionPlan: nil
        )
        var core = AdaptivePacingCore(profile: standardProfile, intent: legacyIntent, location: .outdoor)
        #expect(core.isCalibrating == true)
        #expect(core.sessionPlanCursor == nil)

        for sec in 1...5 {
            _ = core.ingest(
                TelemetryTick(
                    elapsedSeconds: TimeInterval(sec),
                    heartRateBPM: 130.0,
                    speedMetersPerSecond: 3.0,
                    cadenceSPM: 162.0,
                    totalDistanceMeters: Double(sec) * 3.0
                )
            )
        }
        #expect(core.ringBuffer.count == 5)

        let plan = makePairedPlan()
        _ = core.attachSessionPlan(plan)
        #expect(core.sessionPlanCursor?.segmentIndex == 0)
        #expect(core.isCalibrating == false)
        #expect(core.ringBuffer.count == 5)
        #expect(core.ringBuffer.latestTick?.elapsedSeconds == 5.0)
        #expect(core.latestTotalDistanceMeters == 15.0)

        // Replacement within 15s settle window (< 15 active ticks) is accepted
        for sec in 6...15 {
            _ = core.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 132, speedMetersPerSecond: 3.0, cadenceSPM: 164))
        }
        #expect(core.sessionPlanCursor?.segmentActiveElapsedSeconds == 10)
        let altPlan = SessionPlanCore.makePlan(
            primer: nil,
            mainRun: MainRunPlanInput(title: "Zone 2 Base", durationMinutes: 30, intensityZone: .zone2Base, targetCadenceSPM: 166),
            profile: standardProfile
        )
        if let altPlan {
            _ = core.attachSessionPlan(altPlan)
            #expect(core.activeSessionPlan == altPlan)
            #expect(core.sessionPlanCursor?.segmentActiveElapsedSeconds == 0)
        }

        // Advance past 15s settle -> new attachSessionPlan is rejected
        for sec in 16...30 {
            _ = core.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 134, speedMetersPerSecond: 3.0, cadenceSPM: 166))
        }
        #expect(core.sessionPlanCursor?.segmentActiveElapsedSeconds == 15)
        _ = core.attachSessionPlan(plan)
        #expect(core.activeSessionPlan == altPlan)

        // Also verifies calibration baseline preservation if attached after normal calibration completes
        let shortConfig = AdaptivePacingConfiguration(warmupDurationSeconds: 10, baselineDurationSeconds: 10)
        var calibratedCore = AdaptivePacingCore(
            profile: standardProfile,
            intent: legacyIntent,
            location: .outdoor,
            configuration: shortConfig
        )
        for sec in 1...25 {
            _ = calibratedCore.ingest(
                TelemetryTick(
                    elapsedSeconds: TimeInterval(sec),
                    heartRateBPM: 136.0,
                    speedMetersPerSecond: 3.1,
                    powerWatts: 220.0,
                    cadenceSPM: 166.0,
                    groundContactTimeMs: 245.0
                )
            )
        }
        let lockedEF0 = calibratedCore.efficiencyTracker.ef0
        let lockedGCT0 = calibratedCore.bdiTracker.gct0
        #expect(lockedEF0 != nil)
        #expect(lockedGCT0 != nil)

        _ = calibratedCore.attachSessionPlan(plan)
        #expect(calibratedCore.sessionPlanCursor != nil)
        #expect(calibratedCore.efficiencyTracker.ef0 == lockedEF0)
        #expect(calibratedCore.bdiTracker.gct0 == lockedGCT0)

        // Rejected once in segment 1 even when segmentActiveElapsedSeconds == 0
        _ = calibratedCore.skipToNextSegment()
        #expect(calibratedCore.sessionPlanCursor?.segmentIndex == 1)
        if let altPlan {
            let rejectedEvents = calibratedCore.attachSessionPlan(altPlan)
            #expect(rejectedEvents.isEmpty)
            #expect(calibratedCore.activeSessionPlan == plan)
            #expect(calibratedCore.sessionPlanCursor?.segmentIndex == 1)
        }
    }

    @Test("Precedence: upward adaptive blocks never open when plan attached, and effortEase is blocked during primer")
    func testPrecedenceBlocksUpwardMicroBlocksAndPrimerEffortEase() {
        let plan = SessionPlanCore.makePlan(
            primer: PrimerPlanInput(
                title: "Cadence Pyramids",
                drillId: "cadencePyramids",
                durationMinutes: 10,
                targetCadenceSPM: 167,
                readinessState: "acuteFatigue"
            ),
            mainRun: MainRunPlanInput(
                title: "Zone 2 Tempo",
                durationMinutes: 20,
                intensityZone: .zone2Base,
                targetCadenceSPM: 166,
                paceBandLowerSecPerKm: 280.0,
                paceBandUpperSecPerKm: 300.0,
                hrCeilingBPM: 145
            ),
            profile: standardProfile
        )
        let tempoIntent = PacingSessionIntent(
            targetPaceSecondsPerKm: 290,
            intent: .tempo,
            subjectiveDistress: false,
            validForDay: "2026-11-16",
            readinessHint: WatchReadinessHint(
                daysSinceLastRun: 4,
                recentWalkMeters48h: 6000.0,
                hadRecentCadenceFade: true,
                hadRecentBounce: false,
                calibratedCadenceFloorSPM: 170,
                isClearedForQuality: true
            ),
            sessionPlan: plan
        )
        var core = AdaptivePacingCore(
            profile: standardProfile,
            intent: tempoIntent,
            location: .outdoor,
            configuration: .forWatchCompanion(intent: .pushPerformance)
        )

        // Even with high HR during primer, effortEase, cadenceReset, and thresholdSurge must NOT open
        for sec in 1...400 {
            let res = core.ingest(
                TelemetryTick(
                    elapsedSeconds: TimeInterval(sec),
                    heartRateBPM: 170.0,
                    speedMetersPerSecond: 3.5,
                    powerWatts: 360.0,
                    cadenceSPM: 148.0
                )
            )
            for event in res.events {
                if case .adaptiveBlockChanged(let block) = event {
                    #expect(block.kind == .none, "No adaptive block may open during primer")
                }
            }
        }
        #expect(core.cadenceResetCount == 0)
        #expect(core.thresholdBlockCount == 0)
        #expect(core.effortEaseCount == 0)

        // Transition into .mainRun: upward blocks remain suppressed under healthy/fast telemetry,
        // while downward effortEase CAN open once past 90s cardiac-lag grace when HR > ceiling.
        _ = core.skipToNextSegment()
        #expect(core.sessionPlanCursor?.segmentIndex == 1)

        // 150s of low cadence + high power at safe HR (130 < 145) must NOT open cadenceReset or thresholdSurge
        for sec in 401...550 {
            let res = core.ingest(
                TelemetryTick(
                    elapsedSeconds: TimeInterval(sec),
                    heartRateBPM: 130.0,
                    speedMetersPerSecond: 3.45,
                    powerWatts: 360.0,
                    cadenceSPM: 148.0
                )
            )
            for event in res.events {
                if case .adaptiveBlockChanged(let block) = event {
                    #expect(block.kind != .cadenceReset && block.kind != .thresholdSurge)
                }
            }
        }
        #expect(core.cadenceResetCount == 0)
        #expect(core.thresholdBlockCount == 0)

        // Now exceed 145 BPM ceiling in .mainRun (already past 90s grace) -> downward effortEase opens
        var openedEffortEase = false
        for sec in 551...590 {
            let res = core.ingest(
                TelemetryTick(
                    elapsedSeconds: TimeInterval(sec),
                    heartRateBPM: 162.0,
                    speedMetersPerSecond: 3.45,
                    powerWatts: 360.0,
                    cadenceSPM: 166.0
                )
            )
            if res.events.contains(where: {
                if case .adaptiveBlockChanged(let block) = $0, block.kind == .effortEase { return true }
                return false
            }) {
                openedEffortEase = true
            }
        }
        #expect(openedEffortEase == true)
        #expect(core.effortEaseCount >= 1)
    }

    @Test("Lag-aware gating: cadence drift fires after 15s settle in Minute 1; HR ceiling waits for 90s grace")
    func testLagAwareCadenceSettleAndHRGrace() throws {
        let plan = try #require(
            SessionPlanCore.makePlan(
                primer: PrimerPlanInput(
                    title: "Cadence Pyramids",
                    drillId: "cadencePyramids",
                    durationMinutes: 10,
                    targetCadenceSPM: 167,
                    readinessState: "acuteFatigue"
                ),
                mainRun: MainRunPlanInput(
                    title: "Zone 1 Recovery",
                    durationMinutes: 20,
                    intensityZone: .zone1Flush,
                    targetCadenceSPM: 155,
                    paceBandLowerSecPerKm: 390.0,
                    paceBandUpperSecPerKm: 420.0
                ),
                profile: standardProfile
            )
        )

        // 1. Test Minute-1 cadence cue on a segment starting with target cadence
        let singleSegmentPlan = SessionPlan(segments: [plan.segments[1]])
        var cadenceCore = AdaptivePacingCore(
            profile: standardProfile,
            intent: makePairedIntent(plan: singleSegmentPlan),
            location: .outdoor
        )

        var firstCadenceDriftSecond: Int?
        var firstCadenceDriftBanner: String?
        for sec in 1...60 {
            // Low cadence 142 vs target 155 (delta = 13 >= 6)
            let res = cadenceCore.ingest(
                TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 128, speedMetersPerSecond: 2.5, cadenceSPM: 142)
            )
            if firstCadenceDriftSecond == nil,
               res.events.contains(where: { if case .cadenceDrift = $0 { return true }; return false }) {
                firstCadenceDriftSecond = sec
                firstCadenceDriftBanner = res.display.bannerText
            }
        }
        // Suppressed for 15s settle (1..14), then 12s debounce -> fires at sec 26 inside Minute 1
        let firedSec = try #require(firstCadenceDriftSecond)
        #expect(firedSec >= 26 && firedSec <= 60)
        #expect(firstCadenceDriftBanner == "Cadence 142 → 155 SPM")

        // 2. Test 90s cardiac-lag grace after primer transition into Zone 1 Recovery (ceiling 138 BPM)
        var hrCore = AdaptivePacingCore(
            profile: standardProfile,
            intent: makePairedIntent(plan: plan),
            location: .outdoor,
            configuration: .forWatchCompanion(intent: .recovery)
        )
        _ = hrCore.skipToNextSegment()

        var hrRecoveryEventSecond: Int?
        for sec in 1...140 {
            let res = hrCore.ingest(
                TelemetryTick(
                    elapsedSeconds: TimeInterval(sec),
                    heartRateBPM: 152.0, // > 138 ceiling from second 1 of Zone 1 Recovery
                    speedMetersPerSecond: 1000.0 / 405.0,
                    cadenceSPM: 155.0
                )
            )
            for event in res.events {
                switch event {
                case .recover(_, _, .heartRateCeiling):
                    if hrRecoveryEventSecond == nil { hrRecoveryEventSecond = sec }
                case .adaptiveBlockChanged(let block) where block.kind == .effortEase:
                    if hrRecoveryEventSecond == nil { hrRecoveryEventSecond = sec }
                default:
                    break
                }
            }
        }
        let hrFiredSec = try #require(hrRecoveryEventSecond)
        #expect(hrFiredSec > 90, "No HR-ceiling cue may fire during the 90s cardiac-lag grace window")
    }

    @Test("Indoor pace suppression does not suppress HR-ceiling or cadence cues")
    func testIndoorHRCeilingAndCadenceCuesPreserved() throws {
        let plan = try #require(
            SessionPlanCore.makePlan(
                primer: nil,
                mainRun: MainRunPlanInput(
                    title: "Zone 1 Recovery",
                    durationMinutes: 20,
                    intensityZone: .zone1Flush,
                    targetCadenceSPM: 158,
                    paceBandLowerSecPerKm: 390.0,
                    paceBandUpperSecPerKm: 420.0
                ),
                profile: standardProfile
            )
        )
        var indoorCore = AdaptivePacingCore(
            profile: standardProfile,
            intent: makePairedIntent(plan: plan),
            location: .indoor,
            configuration: .forWatchCompanion(intent: .recovery)
        )

        // Phase A: Healthy HR (128 < 138) & healthy cadence (160) -> indoor pace drift suppressed even at slow speed
        var sawPaceDrift = false
        for sec in 1...60 {
            let res = indoorCore.ingest(
                TelemetryTick(
                    elapsedSeconds: TimeInterval(sec),
                    heartRateBPM: 128.0,
                    speedMetersPerSecond: 1.9, // ~8:46/km vs 6:45/km target
                    cadenceSPM: 160.0
                )
            )
            if res.events.contains(where: { if case .paceDrift = $0 { return true }; return false }) {
                sawPaceDrift = true
            }
        }
        #expect(sawPaceDrift == false)

        // Phase B: Cadence drops to 145 (< 158 - 6) indoors -> cadence cue MUST still fire
        var sawCadenceDrift = false
        for sec in 61...90 {
            let res = indoorCore.ingest(
                TelemetryTick(
                    elapsedSeconds: TimeInterval(sec),
                    heartRateBPM: 128.0,
                    speedMetersPerSecond: 2.5,
                    cadenceSPM: 145.0
                )
            )
            if res.events.contains(where: { if case .cadenceDrift = $0 { return true }; return false }) {
                sawCadenceDrift = true
            }
        }
        #expect(sawCadenceDrift == true)

        // Phase C: HR climbs to 150 (> 138 ceiling) past 90s grace indoors -> recovery cue MUST fire
        var sawRecoveryCue = false
        for sec in 91...140 {
            let res = indoorCore.ingest(
                TelemetryTick(
                    elapsedSeconds: TimeInterval(sec),
                    heartRateBPM: 150.0,
                    speedMetersPerSecond: 2.5,
                    cadenceSPM: 160.0
                )
            )
            for event in res.events {
                switch event {
                case .recover(_, _, .heartRateCeiling):
                    sawRecoveryCue = true
                case .adaptiveBlockChanged(let block) where block.kind == .effortEase:
                    sawRecoveryCue = true
                default:
                    break
                }
            }
        }
        #expect(sawRecoveryCue == true)
    }

    @Test("feedbackSpec maps stepTransition, segmentTransition, and sessionPlanComplete cleanly")
    func testNewEventFeedbackSpecs() {
        let workStep = PacingEvent.stepTransition(title: "Work", targetCadenceSPM: 167)
        #expect(workStep.feedbackSpec.haptic == .ascendingDoublePulse)
        #expect(workStep.feedbackSpec.accentToken == .vibrantGreen)
        #expect(workStep.feedbackSpec.voiceCueText == "Work, 167 cadence.")

        let walkStep = PacingEvent.stepTransition(title: "Walk", targetCadenceSPM: nil)
        #expect(walkStep.feedbackSpec.haptic == .subtleConfirmation)
        #expect(walkStep.feedbackSpec.accentToken == .neutral)
        #expect(walkStep.feedbackSpec.voiceCueText == "Walk.")

        let seg = PacingEvent.segmentTransition(
            fromTitle: "Cadence Pyramids",
            toTitle: "Zone 1 Recovery",
            toDurationMinutes: 20,
            hrCeilingBPM: 138
        )
        #expect(seg.feedbackSpec.haptic == .success)
        #expect(seg.feedbackSpec.accentToken == .electricBlue)
        #expect(seg.feedbackSpec.voiceCueText == "Zone 1 Recovery, 20 minutes, heart rate under 138.")

        let complete = PacingEvent.sessionPlanComplete(title: "Zone 1 Recovery")
        #expect(complete.feedbackSpec.haptic == .success)
        #expect(complete.feedbackSpec.accentToken == .electricBlue)
        #expect(complete.feedbackSpec.voiceCueText == "Zone 1 Recovery complete.")
    }

    @Test("SessionPlan mode honors calibratedCadenceFloorSPM (154) during mainRun without scolding nil-cadence primer steps")
    func testSessionPlanHonorsCalibratedCadenceFloorDuringMainRun() throws {
        let plan = try #require(
            SessionPlanCore.makePlan(
                primer: PrimerPlanInput(
                    title: "Strides",
                    drillId: "strides",
                    durationMinutes: 10,
                    targetCadenceSPM: 180,
                    readinessState: "productive"
                ),
                mainRun: MainRunPlanInput(
                    title: "Zone 2 Base",
                    durationMinutes: 20,
                    intensityZone: .zone2Base,
                    targetCadenceSPM: nil
                ),
                profile: standardProfile,
                location: .indoor
            )
        )
        let intent = PacingSessionIntent(
            targetPaceSecondsPerKm: 330,
            intent: .easyAerobic,
            subjectiveDistress: false,
            validForDay: "2026-11-19",
            targetCadenceSPM: 180,
            readinessHint: WatchReadinessHint(daysSinceLastRun: 2, calibratedCadenceFloorSPM: 154, isClearedForQuality: true),
            sessionPlan: plan
        )
        var core = AdaptivePacingCore(
            profile: standardProfile,
            intent: intent,
            location: .indoor,
            configuration: .forWatchCompanion(intent: .adaptiveBase)
        )
        #expect(core.configuration.cadenceFloorSPM == 154)

        // Verify clamping bounds 140...185 in SessionPlan mode
        let lowClampIntent = PacingSessionIntent(
            targetPaceSecondsPerKm: 330,
            intent: .easyAerobic,
            validForDay: "2026-11-19",
            readinessHint: WatchReadinessHint(calibratedCadenceFloorSPM: 120),
            sessionPlan: plan
        )
        #expect(AdaptivePacingCore(profile: standardProfile, intent: lowClampIntent, location: .indoor).configuration.cadenceFloorSPM == 140)

        let highClampIntent = PacingSessionIntent(
            targetPaceSecondsPerKm: 330,
            intent: .easyAerobic,
            validForDay: "2026-11-19",
            readinessHint: WatchReadinessHint(calibratedCadenceFloorSPM: 205),
            sessionPlan: plan
        )
        #expect(AdaptivePacingCore(profile: standardProfile, intent: highClampIntent, location: .indoor).configuration.cadenceFloorSPM == 185)

        // During .primer Warm-up and Ramp Up (targetCadenceSPM == nil), slow 125 SPM must NOT trigger cadenceDrift
        for sec in 1...129 {
            let res = core.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 122.0, speedMetersPerSecond: 2.2, cadenceSPM: 125.0))
            #expect(!res.events.contains(where: { if case .cadenceDrift = $0 { return true }; return false }))
        }

        // Skip into .mainRun (where segment.targetCadenceSPM == nil, resolved to calibrated floor 154)
        _ = core.skipToNextSegment()
        #expect(core.currentTargetCadenceSPM == 154)
        #expect(core.metronomeRamp.activeCue?.mode == .cadenceMetronome)

        // Running at 150 SPM (< 154 floor, though within 6 SPM threshold) fires cadenceDrift after segment-entry burst cooldown
        var mainRunDrift: PacingEvent?
        for sec in 130...400 {
            let res = core.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 138.0, speedMetersPerSecond: 3.0, cadenceSPM: 150.0))
            if let found = res.events.first(where: { if case .cadenceDrift = $0 { return true }; return false }) {
                mainRunDrift = found
                break
            }
        }
        #expect(mainRunDrift == .cadenceDrift(currentCadenceSPM: 150, targetCadenceSPM: 154, deltaSPM: 4))

        // Also verify standalone mainRun plan (primer: nil) with targetCadenceSPM: nil fires in Minute 1
        let mainOnlyPlan = try #require(
            SessionPlanCore.makePlan(
                primer: nil,
                mainRun: MainRunPlanInput(
                    title: "Zone 2 Base",
                    durationMinutes: 20,
                    intensityZone: .zone2Base,
                    targetCadenceSPM: nil
                ),
                profile: standardProfile,
                location: .indoor
            )
        )
        let mainOnlyIntent = PacingSessionIntent(
            targetPaceSecondsPerKm: 330,
            intent: .easyAerobic,
            validForDay: "2026-11-19",
            readinessHint: WatchReadinessHint(daysSinceLastRun: 2, calibratedCadenceFloorSPM: 154, isClearedForQuality: true),
            sessionPlan: mainOnlyPlan
        )
        var mainOnlyCore = AdaptivePacingCore(
            profile: standardProfile,
            intent: mainOnlyIntent,
            location: .indoor,
            configuration: .forWatchCompanion(intent: .adaptiveBase)
        )
        #expect(mainOnlyCore.configuration.cadenceFloorSPM == 154)
        #expect(mainOnlyCore.currentTargetCadenceSPM == 154)
        var minuteOneDrift: PacingEvent?
        for sec in 1...40 {
            let res = mainOnlyCore.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 138.0, speedMetersPerSecond: 3.0, cadenceSPM: 150.0))
            if let found = res.events.first(where: { if case .cadenceDrift = $0 { return true }; return false }) {
                minuteOneDrift = found
                break
            }
        }
        #expect(minuteOneDrift == .cadenceDrift(currentCadenceSPM: 150, targetCadenceSPM: 154, deltaSPM: 4))
    }

    @Test("Active step HUD properties and Ramp Up cue expose exact countdowns, targets, and clears in mainRun")
    func testActiveStepHUDPropertiesAndRampUpCue() throws {
        let indoorPlan = try #require(
            SessionPlanCore.makePlan(
                primer: PrimerPlanInput(
                    title: "Strides",
                    drillId: "strides",
                    durationMinutes: 10,
                    targetCadenceSPM: 180,
                    readinessState: "productive"
                ),
                mainRun: MainRunPlanInput(
                    title: "Zone 2 Base",
                    durationMinutes: 20,
                    intensityZone: .zone2Base,
                    targetCadenceSPM: 154
                ),
                profile: standardProfile,
                location: .indoor
            )
        )

        // Initial display state reflects Step 0 (Warm-up, 2:00)
        let initial = PacingDisplayState.initial(sessionPlan: indoorPlan)
        #expect(initial.activeStepLabel == "Warm-up")
        #expect(initial.activeStepRemainingSeconds == 120)
        #expect(initial.activeStepRemainingFormatted == "2:00")
        #expect(initial.activeTargetCadenceSPM == nil)

        var core = AdaptivePacingCore(
            profile: standardProfile,
            intent: PacingSessionIntent(
                targetPaceSecondsPerKm: 330,
                intent: .steady,
                validForDay: "2026-11-19",
                sessionPlan: indoorPlan
            ),
            location: .indoor
        )

        var rampEvent: PacingEvent?
        var sprintEvent: PacingEvent?

        for sec in 1...132 {
            let res = core.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 130.0, speedMetersPerSecond: 2.8, cadenceSPM: 165.0))
            for event in res.events {
                if case .stepTransition(let title, _) = event {
                    if title == "Ramp Up" { rampEvent = event }
                    if title == "Sprint" { sprintEvent = event }
                }
            }
            if sec == 120 {
                #expect(res.display.activeStepLabel == "Ramp Up")
                #expect(res.display.activeStepRemainingSeconds == 12)
                #expect(res.display.activeStepRemainingFormatted == "0:12")
                #expect(res.display.activeTargetCadenceSPM == nil)
            }
            if sec == 122 {
                #expect(res.display.activeStepLabel == "Ramp Up")
                #expect(res.display.activeStepRemainingSeconds == 10)
                #expect(res.display.activeStepRemainingFormatted == "0:10")
                #expect(res.display.activeTargetCadenceSPM == nil)
            }
            if sec == 132 {
                #expect(res.display.activeStepLabel == "Sprint")
                #expect(res.display.activeStepRemainingSeconds == 25)
                #expect(res.display.activeStepRemainingFormatted == "0:25")
                #expect(res.display.activeTargetCadenceSPM == 180)
            }
        }

        let rampTransition = try #require(rampEvent)
        #expect(rampTransition.feedbackSpec.voiceCueText == "Speed up the belt.")
        #expect(rampTransition.feedbackSpec.haptic == .directionUp)
        #expect(rampTransition.feedbackSpec.accentToken == .recoverAmber)

        let sprintTransition = try #require(sprintEvent)
        #expect(sprintTransition.feedbackSpec.voiceCueText == "Sprint, 180 cadence.")
        #expect(sprintTransition.feedbackSpec.haptic == .ascendingDoublePulse)

        // Transition to continuous .mainRun clears finite step HUD fields
        _ = core.skipToNextSegment()
        let mainDisplay = core.currentDisplayState()
        #expect(mainDisplay.activeStepLabel == nil)
        #expect(mainDisplay.activeStepRemainingSeconds == nil)
        #expect(mainDisplay.activeStepRemainingFormatted == nil)
        #expect(mainDisplay.activeTargetCadenceSPM == 154)
    }

    @Test("Indoor sprint emits 5s spin-down warning before recovery while outdoor run suppresses it")
    func testIndoorSlowDownWarningAndOutdoorSuppression() throws {
        let indoorPlan = try #require(
            SessionPlanCore.makePlan(
                primer: PrimerPlanInput(
                    title: "Strides",
                    drillId: "strides",
                    durationMinutes: 10,
                    targetCadenceSPM: 180,
                    readinessState: "productive"
                ),
                mainRun: nil,
                profile: standardProfile,
                location: .indoor
            )
        )

        var indoorCore = AdaptivePacingCore(
            profile: standardProfile,
            intent: PacingSessionIntent(
                targetPaceSecondsPerKm: 330,
                intent: .steady,
                validForDay: "2026-12-01",
                sessionPlan: indoorPlan
            ),
            location: .indoor
        )

        // Warm-up (120s) + Ramp Up (12s) + 20s into 25s Sprint = 152s (5s remaining in Sprint)
        var slowDownEvent: PacingEvent?
        var slowDownTickSecond: Int?
        var slowDownBanner: String?
        for sec in 1...157 {
            let res = indoorCore.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 145.0, speedMetersPerSecond: 4.0, cadenceSPM: 178.0))
            for event in res.events {
                if case .stepSlowDownWarning = event {
                    slowDownEvent = event
                    slowDownTickSecond = sec
                    slowDownBanner = res.display.bannerText
                }
            }
        }

        let capturedWarning = try #require(slowDownEvent)
        #expect(capturedWarning == .stepSlowDownWarning(secondsRemaining: 5))
        #expect(slowDownTickSecond == 152)
        #expect(slowDownBanner == "Slow Belt in 5s")
        #expect(capturedWarning.feedbackSpec.haptic == .directionDown)
        #expect(capturedWarning.feedbackSpec.voiceCueText == "Slow the belt in 5.")
        #expect(capturedWarning.feedbackSpec.accentToken == .recoverAmber)

        // Outdoor workout must NOT emit indoor slow-belt warning
        let outdoorPlan = try #require(
            SessionPlanCore.makePlan(
                primer: PrimerPlanInput(
                    title: "Strides",
                    drillId: "strides",
                    durationMinutes: 10,
                    targetCadenceSPM: 180,
                    readinessState: "productive"
                ),
                mainRun: nil,
                profile: standardProfile,
                location: .outdoor
            )
        )
        var outdoorCore = AdaptivePacingCore(
            profile: standardProfile,
            intent: PacingSessionIntent(
                targetPaceSecondsPerKm: 330,
                intent: .steady,
                validForDay: "2026-12-01",
                sessionPlan: outdoorPlan
            ),
            location: .outdoor
        )
        var sawOutdoorWarning = false
        var readyWarningEvent: PacingEvent?
        var readyWarningTickSecond: Int?
        var readyWarningBanner: String?
        for sec in 1...145 {
            let res = outdoorCore.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 145.0, speedMetersPerSecond: 4.0, cadenceSPM: 178.0))
            for event in res.events {
                if case .stepSlowDownWarning = event {
                    sawOutdoorWarning = true
                }
                if case .stepReadyWarning = event, readyWarningEvent == nil {
                    readyWarningEvent = event
                    readyWarningTickSecond = sec
                    readyWarningBanner = res.display.bannerText
                }
            }
        }
        #expect(sawOutdoorWarning == false)

        let capturedReady = try #require(readyWarningEvent)
        #expect(capturedReady == .stepReadyWarning(nextTitle: "Sprint", secondsRemaining: 5))
        // Outdoor 10m strides starts with 120s warm-up -> 5s heads-up fires at sec 115
        #expect(readyWarningTickSecond == 115)
        #expect(readyWarningBanner == "Sprint in 5s")
        #expect(capturedReady.feedbackSpec.haptic == .subtleConfirmation)
        #expect(capturedReady.feedbackSpec.voiceCueText == "Sprint in 5.")
        #expect(capturedReady.feedbackSpec.accentToken == .electricBlue)

        // Indoor workout must NOT emit outdoor stepReadyWarning (uses Ramp Up instead)
        var sawIndoorReadyWarning = false
        var indoorCheckCore = AdaptivePacingCore(
            profile: standardProfile,
            intent: PacingSessionIntent(
                targetPaceSecondsPerKm: 330,
                intent: .steady,
                validForDay: "2026-12-01",
                sessionPlan: indoorPlan
            ),
            location: .indoor
        )
        for sec in 1...157 {
            let res = indoorCheckCore.ingest(TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 145.0, speedMetersPerSecond: 4.0, cadenceSPM: 178.0))
            if res.events.contains(where: { if case .stepReadyWarning = $0 { return true } else { return false } }) {
                sawIndoorReadyWarning = true
            }
        }
        #expect(sawIndoorReadyWarning == false)
    }

    @Test("Indoor pace drift is suppressed even when cadence is below target while cadence cue still fires")
    func testIndoorLowCadenceSuppressesPaceDrift() throws {
        let plan = try #require(
            SessionPlanCore.makePlan(
                primer: nil,
                mainRun: MainRunPlanInput(
                    title: "Zone 1 Active Recovery Flush",
                    durationMinutes: 20,
                    intensityZone: .zone1Flush,
                    targetCadenceSPM: 148,
                    paceBandLowerSecPerKm: 420.0,
                    paceBandUpperSecPerKm: 460.0,
                    hrCeilingBPM: 145
                ),
                profile: standardProfile
            )
        )
        var core = AdaptivePacingCore(
            profile: standardProfile,
            intent: makePairedIntent(plan: plan),
            location: .indoor,
            configuration: .forWatchCompanion(intent: .recovery, cadenceFloorSPM: 148)
        )

        var sawPaceDrift = false
        var sawCadenceDrift = false
        for sec in 1...60 {
            let res = core.ingest(
                TelemetryTick(
                    elapsedSeconds: TimeInterval(sec),
                    heartRateBPM: 132.0,
                    speedMetersPerSecond: 1.74, // ~9:35/km vs 7:20/km target
                    cadenceSPM: 142.0 // Below 148 SPM target
                )
            )
            for event in res.events {
                if case .paceDrift = event { sawPaceDrift = true }
                if case .cadenceDrift = event { sawCadenceDrift = true }
            }
        }

        #expect(sawPaceDrift == false, "Indoor mode must never emit Lift Pace even when cadence is below target")
        #expect(sawCadenceDrift == true, "Cadence cues must remain active indoors when cadence drops below target")
    }

    @Test("Outdoor Zone 1 Active Recovery Flush mainRun segment suppresses paceDrift even without sub-steps")
    func testOutdoorRecoveryFlushSegmentSuppressesPaceDrift() throws {
        let plan = try #require(
            SessionPlanCore.makePlan(
                primer: nil,
                mainRun: MainRunPlanInput(
                    title: "Zone 1 Active Recovery Flush",
                    durationMinutes: 20,
                    intensityZone: .zone1Flush,
                    targetCadenceSPM: 148,
                    paceBandLowerSecPerKm: 400.0,
                    paceBandUpperSecPerKm: 440.0,
                    hrCeilingBPM: 145
                ),
                profile: standardProfile
            )
        )
        let recoveryIntent = PacingSessionIntent(
            targetPaceSecondsPerKm: 420,
            intent: .recovery,
            subjectiveDistress: false,
            validForDay: "2026-11-26",
            sessionPlan: plan
        )
        var core = AdaptivePacingCore(
            profile: standardProfile,
            intent: recoveryIntent,
            location: .outdoor,
            configuration: .forWatchCompanion(intent: .recovery, cadenceFloorSPM: 148)
        )

        var sawPaceDrift = false
        for sec in 1...60 {
            let res = core.ingest(
                TelemetryTick(
                    elapsedSeconds: TimeInterval(sec),
                    heartRateBPM: 132.0,
                    speedMetersPerSecond: 1.74,
                    cadenceSPM: 148.0
                )
            )
            if res.events.contains(where: { if case .paceDrift = $0 { return true }; return false }) {
                sawPaceDrift = true
            }
        }

        #expect(sawPaceDrift == false, "Recovery main-run segments without sub-steps must suppress Lift Pace")
    }
}
