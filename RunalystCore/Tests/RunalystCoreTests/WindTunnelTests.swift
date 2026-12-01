import Foundation
import Testing
@testable import RunalystCore

@Suite("Wind Tunnel Physics, Scenarios & Oracle Tests")
struct WindTunnelTests {

    private let fixedAnchor = Date(timeIntervalSince1970: 1_795_400_000)

    @Test("Bit-for-bit identical deterministic generation for matching scenario and seed")
    func deterministicGeneration() {
        let scenario = WindTunnelScenarioCatalog.scenario(id: "treadmill_pk97")
        #expect(scenario != nil)
        guard let scenario else { return }

        let runA = WindTunnelPhysicsEngine.generate(scenario: scenario, startDate: fixedAnchor, seed: 42)
        let runB = WindTunnelPhysicsEngine.generate(scenario: scenario, startDate: fixedAnchor, seed: 42)
        let runC = WindTunnelPhysicsEngine.generate(scenario: scenario, startDate: fixedAnchor, seed: 99)

        #expect(runA == runB)
        #expect(runA.ticks != runC.ticks)
        #expect(runA.primerSegmentEndOffsetSeconds == 600.0)
        #expect(runA.primerDrillId == "cadence_pyramids")
        #expect(runA.primerTargetCadence == "152-158")
        #expect(!runA.seedHistory.isEmpty)
    }

    @Test("All four environment scenarios generate coherent biomechanics and adversarial traps")
    func fourEnvironmentsPhysicsInvariants() throws {
        // 1. Indoor Treadmill Incline Trap: flat belt speed + elevated grade during ramp [540s, 1440s)
        let trap = try #require(WindTunnelScenarioCatalog.scenario(id: "treadmill_incline_trap"))
        let trapRun = WindTunnelPhysicsEngine.generate(scenario: trap, startDate: fixedAnchor, seed: 7)
        #expect(trapRun.isIndoor == true)
        #expect(trapRun.hasFootpod == false)
        let earlyHR = trapRun.ticks[240..<360].compactMap(\.heartRateBPM).reduce(0.0, +) / 120.0
        let lateHR = trapRun.ticks[900..<1200].compactMap(\.heartRateBPM).reduce(0.0, +) / 300.0
        #expect(lateHR > earlyHR + 10.0)
        let rampGrades = trapRun.ticks[600..<1200].compactMap(\.gradeFraction)
        #expect(rampGrades.allSatisfy { $0 >= 0.05 })
        #expect(trapRun.ticks.allSatisfy { $0.verticalOscillationCm == nil && $0.groundContactTimeMs == nil })

        // 2. Indoor Wrist-Glance Cadence Dip keeps running belt speed >= 2.2 m/s
        let pk97 = try #require(WindTunnelScenarioCatalog.scenario(id: "treadmill_pk97"))
        let pk97Run = WindTunnelPhysicsEngine.generate(scenario: pk97, startDate: fixedAnchor, seed: 42)
        let dipSlice = pk97Run.ticks[1020..<1035]
        let dipCadAvg = dipSlice.compactMap(\.cadenceSPM).reduce(0.0, +) / Double(dipSlice.count)
        let dipSpeedAvg = dipSlice.compactMap(\.speedMetersPerSecond).reduce(0.0, +) / Double(dipSlice.count)
        #expect(dipCadAvg < 125.0)
        #expect(dipSpeedAvg >= 2.2)

        // 3. Outdoor Track 400m Intervals: crisp footpod telemetry and zero grade
        let track = try #require(WindTunnelScenarioCatalog.scenario(id: "track_400m_intervals"))
        let trackRun = WindTunnelPhysicsEngine.generate(scenario: track, startDate: fixedAnchor, seed: 12)
        #expect(trackRun.isIndoor == false)
        #expect(trackRun.hasFootpod == true)
        #expect(trackRun.ticks.allSatisfy { ($0.gradeFraction ?? 0.0) == 0.0 })
        #expect(trackRun.buckets.contains { ($0.verticalOscillationCm ?? 0.0) > 0.0 })

        // 4. Outdoor Road Urban Stops & GPS Multipath Spike
        let road = try #require(WindTunnelScenarioCatalog.scenario(id: "road_urban_stops"))
        let roadRun = WindTunnelPhysicsEngine.generate(scenario: road, startDate: fixedAnchor, seed: 55)
        let stopSlice = roadRun.ticks[420..<465]
        #expect(stopSlice.allSatisfy { ($0.speedMetersPerSecond ?? 1.0) <= 0.3 && ($0.cadenceSPM ?? 1.0) == 0.0 })
        let spikeSlice = roadRun.ticks[630..<632]
        #expect(spikeSlice.allSatisfy { ($0.speedMetersPerSecond ?? 0.0) >= 7.5 })

        // 5. Outdoor Trail Rolling Climbs: positive elevation gain buckets & uphill grade > 8%
        let trail = try #require(WindTunnelScenarioCatalog.scenario(id: "trail_rolling_climbs"))
        let trailRun = WindTunnelPhysicsEngine.generate(scenario: trail, startDate: fixedAnchor, seed: 88)
        let climbGrades = trailRun.ticks[200..<300].compactMap(\.gradeFraction)
        #expect(climbGrades.allSatisfy { $0 >= 0.08 })
        let totalElevGain = trailRun.buckets.compactMap(\.elevationGainMeters).reduce(0.0, +)
        #expect(totalElevGain > 50.0)
    }

    @Test("WindTunnelEvaluator correctly grades passing and failing oracle assertions")
    func oracleEvaluationPassAndFail() {
        let oracle = WindTunnelOracle(
            expectedClassifications: ["Tempo Run", "Steady Effort"],
            minWorkingDurationSeconds: 1800,
            expectedMinPhaseEndOffsetSeconds: 2300,
            expectedInclineReviewFlag: false,
            expectedTargetCadenceTag: "drillTarget:152-158",
            expectedHeaderTitleDuringMain: "10K Threshold Surges",
            forbiddenLiveDeviationTitles: ["Too Slow", "Too Fast"],
            expectedTodayDowngraded: true,
            prohibitedPromptSubstrings: ["prolonged ground contact"],
            expectedMinLiveSnapshots: 4
        )

        let passingObserved = WindTunnelObservedRun(
            scenarioId: "treadmill_pk97",
            detectedType: "Tempo Run",
            workingDurationSeconds: 2100,
            workingDistanceMeters: 5200,
            totalDurationSeconds: 2700,
            totalDistanceMeters: 5750,
            lastPhaseEndOffsetSeconds: 2430,
            needsInclineReview: false,
            framboiseTags: ["drillTarget:152-158"],
            primerRepCount: 4,
            liveSnapshotCount: 12,
            observedHeaderTitlesDuringMain: ["10K Threshold Surges"],
            observedDeviationTitles: ["On Target"],
            todayPrescribedSessionTitle: "Zone 2 Easy Aerobic Maintenance",
            todayDowngradedForStrain: true,
            promptCadenceContext: "Cadence rose +3 SPM over baseline."
        )

        let passReport = WindTunnelEvaluator.evaluate(
            observed: passingObserved,
            oracle: oracle,
            scenarioId: "treadmill_pk97",
            seed: 42,
            timeScale: 20.0,
            wallClockSeconds: 135.0,
            generatedAtISO8601: "2026-11-23T17:00:00Z"
        )
        #expect(passReport.passed == true)
        #expect(passReport.assertions.allSatisfy { $0.passed })

        let failingObserved = WindTunnelObservedRun(
            scenarioId: "treadmill_pk97",
            detectedType: "Intervals",
            workingDurationSeconds: 1470,
            workingDistanceMeters: 4102,
            totalDurationSeconds: 2700,
            totalDistanceMeters: 5750,
            lastPhaseEndOffsetSeconds: 2040,
            needsInclineReview: false,
            framboiseTags: [],
            primerRepCount: 4,
            liveSnapshotCount: 10,
            observedHeaderTitlesDuringMain: ["Cadence Pyramids"],
            observedDeviationTitles: ["Too Slow"],
            todayPrescribedSessionTitle: "10K Threshold Surges",
            todayDowngradedForStrain: false,
            promptCadenceContext: "Turnover is slow with prolonged ground contact."
        )

        let failReport = WindTunnelEvaluator.evaluate(
            observed: failingObserved,
            oracle: oracle,
            scenarioId: "treadmill_pk97",
            seed: 42,
            timeScale: 20.0,
            wallClockSeconds: 135.0,
            generatedAtISO8601: "2026-11-23T17:00:00Z"
        )
        #expect(failReport.passed == false)
        #expect(failReport.assertions.filter { !$0.passed }.count >= 7)
    }

    @Test("All catalog scenarios execute end-to-end through AdaptivePacingCore cleanly")
    func fullCatalogHeadlessSimulation() {
        for scenario in WindTunnelScenarioCatalog.allScenarios {
            let run = WindTunnelPhysicsEngine.generate(scenario: scenario, startDate: fixedAnchor, seed: 42)
            #expect(!run.ticks.isEmpty)
            #expect(!run.buckets.isEmpty)

            let profile = AthleteCalibrationProfile(
                maxHR: scenario.runnerProfile.maxHR,
                restingHR: scenario.runnerProfile.restingHR,
                powerToHRTopQuartile: 1.85,
                isFallback: false
            )
            let intent = PacingSessionIntent(
                targetPaceSecondsPerKm: Int(scenario.runnerProfile.thresholdPaceSecPerKm.rounded()),
                intent: .steady,
                validForDay: "2026-11-23"
            )
            var core = AdaptivePacingCore(
                profile: profile,
                intent: intent,
                location: scenario.environment.pacingLocation
            )
            for tick in run.ticks {
                _ = core.ingest(tick, totalDistanceMeters: tick.totalDistanceMeters)
            }
            let debrief = core.buildRunDebrief(
                elapsedSeconds: run.totalDurationSeconds,
                totalDistanceMeters: run.totalDistanceMeters,
                useMetricSystem: true
            )
            #expect(!debrief.distanceFormatted.isEmpty)
        }
    }
}
