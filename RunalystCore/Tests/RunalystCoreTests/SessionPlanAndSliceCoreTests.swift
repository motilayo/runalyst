import Foundation
@testable import RunalystCore
import Testing

@Suite("SessionPlanCore & TelemetrySliceCore Tests")
struct SessionPlanAndSliceCoreTests {

    private let anchorDate = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: - SessionPlanCore Tests

    @Test("Paired 7m Cadence Pyramids and 20m Zone 1 Recovery builds ordered segments and DrillScheduleCore steps")
    func testPairedCadencePyramidsAndZone1RecoveryPlan() throws {
        let profile = AthleteCalibrationProfile(maxHR: 192.0, restingHR: nil, isFallback: false)
        // 192 * 0.72 = 138.24 -> 138 BPM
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
                    targetCadenceSPM: 144,
                    paceBandLowerSecPerKm: 390.0,
                    paceBandUpperSecPerKm: 420.0
                ),
                profile: profile,
                isPrimerCompleted: false
            )
        )

        #expect(plan.segments.count == 2)
        #expect(plan.orderedSummaryText == "7m Cadence Pyramids → 20m Zone 1 Recovery")

        let primer = plan.segments[0]
        #expect(primer.role == .primer)
        #expect(primer.title == "Cadence Pyramids")
        #expect(primer.drillId == "cadencePyramids")
        #expect(primer.durationSeconds == 420)
        #expect(primer.targetCadenceSPM == 167)
        #expect(primer.hrCeilingBPM == nil)
        #expect(primer.steps.count == 6)
        #expect(primer.steps[0] == PrescribedStep(id: "warmup", label: "Warm-up", durationSeconds: 90, targetCadenceSPM: nil))
        #expect(primer.steps[1] == PrescribedStep(id: "work-0", label: "Work", durationSeconds: 30, targetCadenceSPM: 167))
        #expect(primer.steps[2] == PrescribedStep(id: "rec-0", label: "Walk", durationSeconds: 45, targetCadenceSPM: nil))
        #expect(primer.steps[3] == PrescribedStep(id: "work-1", label: "Work", durationSeconds: 30, targetCadenceSPM: 167))
        #expect(primer.steps[4] == PrescribedStep(id: "rec-1", label: "Walk", durationSeconds: 45, targetCadenceSPM: nil))
        #expect(primer.steps[5] == PrescribedStep(id: "cooldown", label: "Cool-down", durationSeconds: 180, targetCadenceSPM: nil))

        let mainRun = plan.segments[1]
        #expect(mainRun.role == .mainRun)
        #expect(mainRun.title == "Zone 1 Recovery")
        #expect(mainRun.durationSeconds == 1200)
        #expect(mainRun.steps.isEmpty)
        #expect(mainRun.targetCadenceSPM == 144)
        #expect(mainRun.paceBandLowerSecPerKm == 390.0)
        #expect(mainRun.paceBandUpperSecPerKm == 420.0)
        #expect(mainRun.hrCeilingBPM == 138)
        #expect(mainRun.zoneLabel == "Z1 <= 138")
    }

    @Test("Completed primer omits primer segment and returns only main run")
    func testPrimerAlreadyCompletedReturnsOnlyMainRun() throws {
        let profile = AthleteCalibrationProfile(maxHR: 192.0, restingHR: nil, isFallback: false)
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
                    targetCadenceSPM: 144
                ),
                profile: profile,
                isPrimerCompleted: true
            )
        )

        #expect(plan.segments.count == 1)
        #expect(plan.segments[0].role == .mainRun)
        #expect(plan.segments[0].durationSeconds == 1200)
        #expect(plan.segments[0].hrCeilingBPM == 138)
        #expect(plan.segments[0].zoneLabel == "Z1 <= 138")
        #expect(plan.orderedSummaryText == "20m Zone 1 Recovery")
    }

    @Test("Main run already done leaves only primer segment")
    func testMainRunCompletedLeavesOnlyPrimerSegment() throws {
        let plan = try #require(
            SessionPlanCore.makePlan(
                primer: PrimerPlanInput(
                    title: "Strides",
                    drillId: "strides",
                    durationMinutes: 15,
                    targetCadenceSPM: 178,
                    readinessState: "productive"
                ),
                mainRun: nil
            )
        )

        #expect(plan.segments.count == 1)
        #expect(plan.segments[0].role == .primer)
        #expect(plan.segments[0].durationSeconds == 900)
        #expect(plan.orderedSummaryText == "15m Strides")
    }

    @Test("AthleteCalibrationCore.makeIntent delegates sessionPlan construction and handles legacy Codable round-trip")
    func testMakeIntentSessionPlanAndCodableCompatibility() throws {
        let profile = AthleteCalibrationProfile(maxHR: 192.0, isFallback: false)
        let spec = PlannedSessionSpec(
            kind: "run",
            intent: .recoveryFlush,
            title: "Zone 1 Recovery",
            minutesLow: 20,
            minutesHigh: 20,
            paceBand: "6:30–7:00/km",
            hrCap: "HR: < 138 BPM",
            cadenceFloor: 150,
            primerTitle: "Cadence Pyramids",
            adjustmentTriggers: ["readiness_adjusted"]
        )

        let intent = AthleteCalibrationCore.makeIntent(
            spec: spec,
            subjectiveDistress: false,
            day: "2026-11-16",
            profile: profile
        )

        let plan = try #require(intent.sessionPlan)
        #expect(plan.segments.count == 2)
        #expect(plan.segments[0].role == .primer)
        #expect(plan.segments[0].durationSeconds == 420)
        #expect(plan.segments[1].role == .mainRun)
        #expect(plan.segments[1].durationSeconds == 1200)
        #expect(plan.segments[1].paceBandLowerSecPerKm == 390.0)
        #expect(plan.segments[1].paceBandUpperSecPerKm == 420.0)
        #expect(plan.segments[1].hrCeilingBPM == 138)
        #expect(plan.segments[1].zoneLabel == "Z1 <= 138")
        #expect(plan.orderedSummaryText == "7m Cadence Pyramids → 20m Zone 1 Recovery")

        // Round-trip through WatchPacingContext
        let context = WatchPacingContext(profile: profile, intent: intent, isIndoorPreferred: false)
        let data = try JSONEncoder().encode(context)
        let decoded = try JSONDecoder().decode(WatchPacingContext.self, from: data)
        #expect(decoded == context)
        #expect(decoded.intent.sessionPlan == plan)

        // Legacy PacingSessionIntent JSON without sessionPlan decodes cleanly with nil
        let legacyJSON = """
        {
            "targetPaceSecondsPerKm": 330,
            "intent": "easyAerobic",
            "subjectiveDistress": false,
            "validForDay": "2026-11-16"
        }
        """
        let legacyIntent = try JSONDecoder().decode(PacingSessionIntent.self, from: Data(legacyJSON.utf8))
        #expect(legacyIntent.sessionPlan == nil)

        // resolveWatchSession preserves sessionPlan on fresh context and omits pace picker
        let resolved = AthleteCalibrationCore.resolveWatchSession(cachedContext: context, currentDayString: "2026-11-16")
        #expect(resolved.intent.sessionPlan == plan)
        #expect(resolved.requiresTargetPacePicker == false)
    }

    @Test("SessionPlanCore.parsePaceBand handles en-dash and imperial min/mi conversion")
    func testParsePaceBandMetricAndImperial() throws {
        let metricBand = SessionPlanCore.parsePaceBand(from: "5:30–5:50/km")
        #expect(metricBand.lowerSecPerKm == 330.0)
        #expect(metricBand.upperSecPerKm == 350.0)

        let imperialBand = SessionPlanCore.parsePaceBand(from: "8:03–8:35/mi")
        let lower = try #require(imperialBand.lowerSecPerKm)
        let upper = try #require(imperialBand.upperSecPerKm)
        #expect(abs(lower - 300.0) < 1.0)
        #expect(abs(upper - 320.0) < 1.0)
    }

    // MARK: - TelemetrySliceCore Tests

    @Test("TelemetrySliceCore splits 27-minute combined buckets cleanly at 420s boundary")
    func testTelemetrySliceBucketsSplitAt420Seconds() {
        // 108 x 15s buckets = 1620s (27 min)
        let buckets: [TelemetryBucket] = (0..<108).map { index in
            let start = anchorDate.addingTimeInterval(Double(index) * 15.0)
            let isPrimerWindow = index < 28 // 28 * 15s = 420s
            return TelemetryBucket(
                timestamp: start,
                durationSeconds: 15.0,
                distanceMeters: isPrimerWindow ? 45.0 : 50.0,
                paceSecondsPerKm: isPrimerWindow ? 333.3 : 300.0,
                cadenceSPM: isPrimerWindow ? 172.0 : 152.0,
                heartRateBPM: isPrimerWindow ? 148.0 : 134.0
            )
        }

        let (primer, mainRun) = TelemetrySliceCore.splitBuckets(buckets, atOffsetSeconds: 420.0, workoutStart: anchorDate)
        #expect(primer.count == 28)
        #expect(mainRun.count == 80)
        #expect(primer.allSatisfy { $0.cadenceSPM == 172.0 })
        #expect(mainRun.allSatisfy { $0.cadenceSPM == 152.0 })

        let explicitSlice = TelemetrySliceCore.sliceBuckets(buckets, startSeconds: 0.0, endSeconds: 420.0)
        #expect(explicitSlice == primer)

        let mainSlice = TelemetrySliceCore.sliceBuckets(buckets, startSeconds: 420.0, endSeconds: nil)
        #expect(mainSlice == mainRun)
    }

    @Test("TelemetrySliceCore generic offset slice and IntervalPhaseSegment clamping handle edge cases")
    func testGenericOffsetSliceAndPhaseSegmentClamping() {
        let points: [(offset: Double, value: Int)] = [
            (0.0, 1),
            (200.0, 2),
            (420.0, 3),
            (900.0, 4)
        ]

        let halfOpen = TelemetrySliceCore.slice(points, startSeconds: 0.0, endSeconds: 420.0, offsetSeconds: \.offset)
        #expect(halfOpen.map(\.value) == [1, 2])

        let closed = TelemetrySliceCore.slice(
            points,
            startSeconds: 0.0,
            endSeconds: 420.0,
            includeUpperBound: true,
            offsetSeconds: \.offset
        )
        #expect(closed.map(\.value) == [1, 2, 3])

        let segments = [
            IntervalPhaseSegment(startSeconds: 0, endSeconds: 300, kind: .work, avgPaceSecondsPerKm: 300, avgCadenceSPM: 170, avgHeartRateBPM: 150),
            IntervalPhaseSegment(startSeconds: 300, endSeconds: 500, kind: .steady, avgPaceSecondsPerKm: 360, avgCadenceSPM: 152, avgHeartRateBPM: 135),
            IntervalPhaseSegment(startSeconds: 500, endSeconds: 1620, kind: .steady, avgPaceSecondsPerKm: 360, avgCadenceSPM: 150, avgHeartRateBPM: 134)
        ]

        let primerSegs = TelemetrySliceCore.slicePhaseSegments(segments, startSeconds: 0, endSeconds: 420)
        #expect(primerSegs.count == 2)
        #expect(primerSegs[1].startSeconds == 300)
        #expect(primerSegs[1].endSeconds == 420)

        let mainSegs = TelemetrySliceCore.slicePhaseSegments(segments, startSeconds: 420, endSeconds: nil, shiftToZero: true)
        #expect(mainSegs.count == 2)
        #expect(mainSegs[0].startSeconds == 0)
        #expect(mainSegs[0].endSeconds == 80)
        #expect(mainSegs[1].startSeconds == 80)
        #expect(mainSegs[1].endSeconds == 1200)
    }

    @Test("TelemetrySliceCore handles empty inputs, zero-width bounds, and straddling duration midpoints")
    func testTelemetrySliceEmptyAndBoundaryMidpoints() {
        let emptyPoints: [(offset: Double, value: Int)] = []
        #expect(TelemetrySliceCore.slice(emptyPoints, startSeconds: 0, endSeconds: 100, offsetSeconds: \.offset).isEmpty)
        let emptyPartition = TelemetrySliceCore.partition(emptyPoints, atOffsetSeconds: 50, offsetSeconds: \.offset)
        #expect(emptyPartition.before.isEmpty)
        #expect(emptyPartition.after.isEmpty)

        let emptyBuckets: [TelemetryBucket] = []
        #expect(TelemetrySliceCore.sliceBuckets(emptyBuckets, startSeconds: 0, endSeconds: 420).isEmpty)
        let emptySplit = TelemetrySliceCore.splitBuckets(emptyBuckets, atOffsetSeconds: 420)
        #expect(emptySplit.primer.isEmpty)
        #expect(emptySplit.mainRun.isEmpty)

        let emptySegments: [IntervalPhaseSegment] = []
        #expect(TelemetrySliceCore.slicePhaseSegments(emptySegments, startSeconds: 0, endSeconds: 420).isEmpty)

        // Inverted or zero-width bounds
        let points: [(offset: Double, value: Int)] = [(10.0, 1), (20.0, 2)]
        #expect(TelemetrySliceCore.slice(points, startSeconds: 20, endSeconds: 10, offsetSeconds: \.offset).isEmpty)
        #expect(TelemetrySliceCore.slice(points, startSeconds: 10, endSeconds: 10, includeUpperBound: false, offsetSeconds: \.offset).isEmpty)
        #expect(TelemetrySliceCore.slice(points, startSeconds: 10, endSeconds: 10, includeUpperBound: true, offsetSeconds: \.offset).map(\.value) == [1])

        // Bucket midpoint straddling split boundary (410s..430s -> midpoint 420s -> mainRun)
        let straddleBuckets = [
            TelemetryBucket(timestamp: anchorDate.addingTimeInterval(395), durationSeconds: 20, distanceMeters: 50, paceSecondsPerKm: 330, cadenceSPM: 170, heartRateBPM: 145),
            TelemetryBucket(timestamp: anchorDate.addingTimeInterval(410), durationSeconds: 20, distanceMeters: 50, paceSecondsPerKm: 360, cadenceSPM: 152, heartRateBPM: 134)
        ]
        let (primer, mainRun) = TelemetrySliceCore.splitBuckets(straddleBuckets, atOffsetSeconds: 420, workoutStart: anchorDate)
        #expect(primer.count == 1)
        #expect(mainRun.count == 1)
        #expect(primer[0].cadenceSPM == 170)
        #expect(mainRun[0].cadenceSPM == 152)

        // Non-positive split offset puts all buckets in mainRun
        let zeroSplit = TelemetrySliceCore.splitBuckets(straddleBuckets, atOffsetSeconds: 0, workoutStart: anchorDate)
        #expect(zeroSplit.primer.isEmpty)
        #expect(zeroSplit.mainRun.count == 2)
    }

    @Test("SessionPlanCore.makePlan with location .indoor emits Ramp Up steps while preserving outdoor plan")
    func testIndoorSessionPlanEmitsRampUpSteps() throws {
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
                location: .indoor
            )
        )

        let primer = indoorPlan.segments[0]
        #expect(primer.durationSeconds == 600)
        // 1 warmup + 4 * (ramp + sprint + easy jog) + 1 cooldown = 14 steps
        #expect(primer.steps.count == 14)
        #expect(primer.steps[1] == PrescribedStep(id: "ramp_0", label: "Ramp Up", durationSeconds: 12, targetCadenceSPM: nil))
        #expect(primer.steps[2] == PrescribedStep(id: "work-0", label: "Sprint", durationSeconds: 25, targetCadenceSPM: 180))
        #expect(primer.steps[3] == PrescribedStep(id: "rec-0", label: "Easy Jog Recovery", durationSeconds: 55, targetCadenceSPM: nil))

        let outdoorSyncedPlan = try #require(
            SessionPlanCore.makePlan(
                primer: PrimerPlanInput(
                    title: "Tempo Surges",
                    drillId: "tempo_surges",
                    durationMinutes: 10,
                    targetCadenceSPM: 170,
                    readinessState: "productive"
                ),
                mainRun: MainRunPlanInput(
                    title: "Zone 2 Base",
                    durationMinutes: 20,
                    intensityZone: .zone2Base,
                    targetCadenceSPM: 156
                ),
                location: .outdoor
            )
        )
        #expect(!outdoorSyncedPlan.segments[0].steps.contains { $0.label == "Ramp Up" })
        #expect(outdoorSyncedPlan.segments[0].steps.contains { $0.label == "Walk" })

        let watchAdaptedIndoor = SessionPlanCore.adaptingLocation(outdoorSyncedPlan, to: .indoor)
        #expect(watchAdaptedIndoor.segments.count == 2)
        #expect(watchAdaptedIndoor.segments[0].steps.contains { $0.label == "Ramp Up" && $0.durationSeconds == 10 })
        #expect(watchAdaptedIndoor.segments[0].steps.contains { $0.label == "Easy Jog Recovery" })
        #expect(!watchAdaptedIndoor.segments[0].steps.contains { $0.label == "Walk" })
        #expect(watchAdaptedIndoor.segments[0].targetCadenceSPM == 170)
        #expect(watchAdaptedIndoor.segments[1] == outdoorSyncedPlan.segments[1])

        let adaptedBackOutdoor = SessionPlanCore.adaptingLocation(watchAdaptedIndoor, to: .outdoor)
        #expect(!adaptedBackOutdoor.segments[0].steps.contains { $0.label == "Ramp Up" })
        #expect(adaptedBackOutdoor.segments[0].steps.contains { $0.label == "Walk" })

        let outdoorPlan = try #require(
            SessionPlanCore.makePlan(
                primer: PrimerPlanInput(
                    title: "Cadence Pyramids",
                    drillId: "cadencePyramids",
                    durationMinutes: 10,
                    targetCadenceSPM: 167,
                    readinessState: "acuteFatigue"
                ),
                mainRun: nil,
                location: .outdoor
            )
        )
        #expect(outdoorPlan.segments[0].steps.count == 6)
    }

    @Test("SessionPlanCore.buildMainRunSteps exports structured 10K Threshold Surges and 5K Rhythm Intervals steps while continuous runs stay empty")
    func testStructuredMainRunStepsAndPaceDriftRelaxation() throws {
        let spec = PlannedSessionSpec(
            kind: "run",
            intent: .train,
            title: "10K Threshold Surges",
            minutesLow: 35,
            minutesHigh: 35,
            paceBand: "6:15–6:30/km",
            hrCap: "HR: < 165 BPM",
            cadenceFloor: 155,
            primerTitle: "Cadence Pyramids"
        )
        let plan = try #require(
            SessionPlanCore.makePlan(
                spec: spec,
                profile: AthleteCalibrationProfile(maxHR: 188, restingHR: 54),
                primerDurationMinutes: 10,
                mainRunDurationMinutes: 35,
                location: .outdoor
            )
        )
        #expect(plan.segments.count == 2)
        let main = plan.segments[1]
        #expect(main.role == .mainRun)
        #expect(main.durationSeconds == 2100)
        // 1 warmup (240s) + 4 x (180s work + 180s recovery) + 1 cooldown (420s) = 10 steps
        #expect(main.steps.count == 10)
        #expect(main.steps[0].label == "Warm-up")
        #expect(main.steps[0].durationSeconds == 240)
        #expect(main.steps[1].label == "Threshold Surge 1/4")
        #expect(main.steps[1].durationSeconds == 180)
        #expect(main.steps[1].targetCadenceSPM == 155)
        #expect(main.steps[2].label == "Recovery Jog 1/4")
        #expect(main.steps[2].durationSeconds == 180)
        #expect(main.steps[2].targetCadenceSPM == nil)
        #expect(main.steps[9].label == "Cool-down")
        #expect(main.steps[9].durationSeconds == 420)
        #expect(main.steps.reduce(0) { $0 + $1.durationSeconds } == 2100)

        let rhythmSteps = SessionPlanCore.buildMainRunSteps(
            for: MainRunPlanInput(title: "5K Rhythm Intervals", durationMinutes: 30, intensityZone: .zone5Interval, targetCadenceSPM: 168)
        )
        #expect(rhythmSteps.count == 14) // 1 warmup + 6x2 + 1 cooldown
        #expect(rhythmSteps.reduce(0) { $0 + $1.durationSeconds } == 1800)

        let steadySteps = SessionPlanCore.buildMainRunSteps(
            for: MainRunPlanInput(title: "Zone 2 Easy Aerobic Base", durationMinutes: 30, intensityZone: .zone2Base)
        )
        #expect(steadySteps.isEmpty)

        // Verify AdaptivePacingCore suppresses .paceDrift alerts during Warm-up step outdoors
        let mainOnlyPlan = SessionPlan(segments: [main])
        let mainIntent = PacingSessionIntent(targetPaceSecondsPerKm: 375, intent: .tempo, validForDay: "2026-11-23", sessionPlan: mainOnlyPlan)
        var core = AdaptivePacingCore(
            profile: AthleteCalibrationProfile(maxHR: 188, restingHR: 54),
            intent: mainIntent,
            location: .outdoor
        )
        var warmupDriftCount = 0
        for sec in 1...40 {
            let tick = TelemetryTick(elapsedSeconds: TimeInterval(sec), heartRateBPM: 132, speedMetersPerSecond: 1.85, cadenceSPM: 145)
            let res = core.ingest(tick)
            if sec == 20 {
                #expect(res.display.deviationTitle == "")
            }
            for ev in res.events {
                if case .paceDrift = ev { warmupDriftCount += 1 }
            }
        }
        #expect(warmupDriftCount == 0)
    }
}
