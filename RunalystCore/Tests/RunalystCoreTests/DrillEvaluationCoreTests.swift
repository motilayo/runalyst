import Foundation
@testable import RunalystCore
import Testing

@Suite("Drill Evaluation Core Tests")
struct DrillEvaluationCoreTests {

    @Test("Evaluates continuous drill adherence correctly")
    func testContinuousDrillEvaluation() {
        let now = Date()
        let buckets = [
            TelemetryBucket(timestamp: now, durationSeconds: 60, distanceMeters: 180, paceSecondsPerKm: 333, cadenceSPM: 165, heartRateBPM: 140),
            TelemetryBucket(timestamp: now.addingTimeInterval(60), durationSeconds: 60, distanceMeters: 180, paceSecondsPerKm: 333, cadenceSPM: 167, heartRateBPM: 142)
        ]

        let context = DrillEvaluationContextCore(
            drillIdentifier: "zone2_run",
            effectiveTargetMin: 162,
            effectiveTargetMax: 170,
            baselineCadence: 160,
            oscDelta: -0.5,
            isAerobicContinuous: true
        )

        let summary = DrillEvaluationCore.evaluateContinuous(buckets: buckets, context: context)
        #expect(summary.intervalsMet == 1)
        #expect(summary.totalIntervals == 1)
        #expect(summary.workCadenceAvg == 166)
        #expect(summary.tier == .exceeded)
    }

    @Test("Serializes and deserializes framboise tags with rich reps")
    func testFramboiseTagsRoundTrip() {
        let rep1 = DrillIntervalRepCore(
            repIndex: 1,
            workCadence: 172,
            workHeartRate: 155,
            recoveryCadence: 135,
            recoveryHeartRate: 125,
            isMet: true,
            durationSeconds: 30.0,
            workPaceSecondsPerKm: 300.0,
            recoveryPaceSecondsPerKm: 450.0
        )
        let rep2 = DrillIntervalRepCore(
            repIndex: 2,
            workCadence: 175,
            workHeartRate: 160,
            recoveryCadence: 138,
            recoveryHeartRate: 128,
            isMet: true,
            durationSeconds: 30.0,
            workPaceSecondsPerKm: 295.0,
            recoveryPaceSecondsPerKm: 440.0
        )

        let summary = DrillIntervalSummaryCore(
            drillIdentifier: "cadence_pyramids",
            intervalsMet: 2,
            totalIntervals: 2,
            workCadenceAvg: 174,
            recoveryCadenceAvg: 137,
            reps: [rep1, rep2],
            tier: .met,
            verdict: "Great execution"
        )

        let tags = summary.framboiseTags
        #expect(tags.contains(where: { $0.hasPrefix("drillIntervals:2/2") }))

        let restored = DrillIntervalSummaryCore.from(tags: tags, drillIdentifier: "cadence_pyramids")
        #expect(restored != nil)
        #expect(restored?.intervalsMet == 2)
        #expect(restored?.totalIntervals == 2)
        #expect(restored?.reps.count == 2)
        #expect(restored?.reps[0].workCadence == 172)
        #expect(restored?.reps[0].recoveryHeartRateDrop == 30)
    }

    @Test("evaluateFromSchedule skips rampLeadInSeconds belt spin-up window when grading work reps")
    func testEvaluateFromScheduleSkipsRampLeadIn() {
        let schedule = DrillScheduleCore.schedule(
            for: "strides",
            durationMinutes: 5,
            readinessState: "productive",
            isIndoor: true
        )
        // 5m indoor strides: 60s warmup + 3 x (10s ramp + 20s work + 40s easy jog) + 30s cooldown = 300s
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        // Build 10s buckets across 300s: ramp buckets sit at low 145 SPM, work buckets at 182 SPM
        let buckets: [TelemetryBucket] = (0..<30).map { idx in
            let offset = Double(idx) * 10.0
            let isWorkWindow: Bool
            if offset >= 60.0 {
                let cyclePos = (offset - 60.0).truncatingRemainder(dividingBy: 70.0)
                let repIdx = Int((offset - 60.0) / 70.0)
                isWorkWindow = repIdx < 3 && cyclePos >= 10.0 && cyclePos < 30.0
            } else {
                isWorkWindow = false
            }
            return TelemetryBucket(
                timestamp: start.addingTimeInterval(offset),
                durationSeconds: 10.0,
                distanceMeters: isWorkWindow ? 50.0 : 28.0,
                paceSecondsPerKm: isWorkWindow ? 200.0 : 357.0,
                cadenceSPM: isWorkWindow ? 182.0 : 145.0,
                heartRateBPM: isWorkWindow ? 162.0 : 132.0
            )
        }

        let context = DrillEvaluationContextCore(
            drillIdentifier: "strides",
            effectiveTargetMin: 175,
            effectiveTargetMax: 185,
            baselineCadence: 155,
            oscDelta: 0.0,
            isAerobicContinuous: false
        )

        let summary = DrillEvaluationCore.evaluateFromSchedule(buckets: buckets, schedule: schedule, context: context)
        #expect(summary.totalIntervals == 3)
        #expect(summary.intervalsMet == 3)
        #expect(summary.workCadenceAvg == 182)
        #expect(summary.reps.allSatisfy { $0.workCadence == 182 && $0.isMet })
    }

    @Test("PK=97 Tier 3 evaluateFromWaveform populates per-rep pace/duration and grades 152-158 SPM accurately (2/4 vs 3/4)")
    func testPK97Tier3WaveformPerRepPaceDurationAndGrading() throws {
        let fixture = GoldenTelemetryFixtures.treadmillPK97CombinedBuckets()
        let context = DrillEvaluationContextCore(
            drillIdentifier: "cadence_pyramids",
            effectiveTargetMin: 152,
            effectiveTargetMax: 158,
            baselineCadence: 149,
            oscDelta: 0.0,
            isAerobicContinuous: false
        )

        let summary = try #require(
            DrillEvaluationCore.evaluateFromWaveform(
                buckets: fixture.primerBuckets,
                context: context
            )
        )
        #expect(summary.totalIntervals == 4)
        // Reps 147 (miss), 154 (hit), 151 (miss against 152-158), 155 (hit) -> 2/4
        #expect(summary.intervalsMet == 2)
        #expect(summary.reps.map(\.isMet) == [false, true, false, true])
        for rep in summary.reps {
            #expect(rep.durationSeconds != nil)
            #expect((rep.durationSeconds ?? 0) > 0)
            #expect(rep.workPaceSecondsPerKm != nil)
            #expect(rep.recoveryPaceSecondsPerKm != nil)
        }
        // Assert drillRepDetails does NOT emit trailing ":::" empty pace/duration tuples
        #expect(!summary.framboiseTags.contains(where: { $0.hasPrefix("drillRepDetails:") && $0.contains(":::") }))

        // Fallback when target range is omitted (nil -> evaluates against 150 SPM fallback) yields 3/4
        let fallbackContext = DrillEvaluationContextCore(
            drillIdentifier: "cadence_pyramids",
            effectiveTargetMin: nil,
            effectiveTargetMax: nil,
            baselineCadence: 150,
            oscDelta: 0.0,
            isAerobicContinuous: false
        )
        let fallbackSummary = try #require(
            DrillEvaluationCore.evaluateFromWaveform(
                buckets: fixture.primerBuckets,
                context: fallbackContext
            )
        )
        #expect(fallbackSummary.intervalsMet == 3)
    }

    @Test("evaluationSchedule resolves 7-minute (420s) acuteFatigue primer to 2 reps instead of 4")
    func testEvaluationScheduleSevenMinutePrimer() {
        let sevenMinSchedule = DrillScheduleCore.evaluationSchedule(
            for: "cadence_pyramids",
            effectiveDurationSeconds: 420.5,
            isIndoor: true
        )
        #expect(sevenMinSchedule.iterations == 2)
        #expect(sevenMinSchedule.warmupSeconds == 90.0)
        #expect(sevenMinSchedule.cooldownSeconds == 180.0)
        #expect(sevenMinSchedule.totalDurationSeconds == 420)

        let tenMinSchedule = DrillScheduleCore.evaluationSchedule(
            for: "cadence_pyramids",
            effectiveDurationSeconds: 600.0,
            isIndoor: true
        )
        #expect(tenMinSchedule.iterations == 4)
        #expect(tenMinSchedule.totalDurationSeconds == 600)
    }
}
