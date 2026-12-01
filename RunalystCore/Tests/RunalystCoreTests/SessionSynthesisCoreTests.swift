import Testing
import Foundation
@testable import RunalystCore

@Suite("SessionSynthesisCore & Horizon Tests")
struct SessionSynthesisCoreTests {

    @Test("Cadence Floor adjusts with runner height")
    func testHeightAdjustedCadenceFloor() {
        let tall = SessionSynthesisCore.heightAdjustedCadenceFloor(heightCm: 190.0)
        let standard = SessionSynthesisCore.heightAdjustedCadenceFloor(heightCm: 175.0)
        let short = SessionSynthesisCore.heightAdjustedCadenceFloor(heightCm: 160.0)

        #expect(standard == 150)
        #expect(tall < 150)
        #expect(short > 150)
    }

    @Test("Weighted Baseline computes duration and classification weighting")
    func testWeightedBaselineCalculation() {
        let now = Date(timeIntervalSince1970: 1700000000)
        let run1 = SynthesisRunSample(
            date: now.addingTimeInterval(-86400 * 2),
            durationSeconds: 3600,
            distanceMeters: 10000,
            workingAvgPaceSecPerKm: 360,
            workingAvgCadenceSPM: 160,
            workingAvgHeartRateBPM: 145,
            percentZone4: 0.1,
            detectedType: "Easy Run"
        )
        let run2 = SynthesisRunSample(
            date: now.addingTimeInterval(-86400 * 4),
            durationSeconds: 1800,
            distanceMeters: 6000,
            workingAvgPaceSecPerKm: 300,
            workingAvgCadenceSPM: 170,
            workingAvgHeartRateBPM: 165,
            percentZone4: 0.5,
            detectedType: "Intervals"
        )

        let baseline = SessionSynthesisCore.computeWeightedBaseline(from: [run1, run2], priorTo: now)
        #expect(baseline.cadence >= 155 && baseline.cadence <= 170)
        #expect(baseline.pace >= 300 && baseline.pace <= 360)
    }

    @Test("Day completion rule requires 20 min main run or 30 min cumulative")
    func testDayCompletionRule() {
        let now = Date(timeIntervalSince1970: 1700000000)
        let shortPrimer = SynthesisRunSample(
            date: now,
            durationSeconds: 600,
            distanceMeters: 1500,
            workingAvgPaceSecPerKm: 360,
            workingAvgCadenceSPM: 165,
            workingAvgHeartRateBPM: 140,
            percentZone4: 0.1,
            detectedType: "Cadence Pyramids",
            isPrimer: true
        )
        #expect(!SessionSynthesisCore.isWorkoutDayComplete(runs: [shortPrimer]))

        let mainRun = SynthesisRunSample(
            date: now.addingTimeInterval(600),
            durationSeconds: 1500,
            distanceMeters: 4000,
            workingAvgPaceSecPerKm: 375,
            workingAvgCadenceSPM: 158,
            workingAvgHeartRateBPM: 142,
            percentZone4: 0.05,
            detectedType: "Easy Run",
            isPrimer: false
        )
        #expect(SessionSynthesisCore.isWorkoutDayComplete(runs: [shortPrimer, mainRun]))
    }

    @Test("5th day horizon long run pairs title, duration, and intensity zone")
    func testHorizonLongRunCoupling() {
        // Thursday 2023-11-16: Days +1 (Fri), +2 (Sat), +3 (Sun), +4 (Mon), +5 (Tue)
        // With weekday templates: Fri (6 km), Sat (Long Run 10 km on Sat)
        // Let's test from Sunday so Friday is offset 5 without Saturday having occurred yet:
        // Sunday 2023-11-12: +1 (Mon), +2 (Tue), +3 (Wed), +4 (Thu), +5 (Fri) -> No Long Run in Mon-Fri!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        var comps = DateComponents()
        comps.year = 2023
        comps.month = 11
        comps.day = 12 // Sunday
        comps.hour = 12
        let sunday = cal.date(from: comps) ?? Date()

        let context = AthleteSynthesisContext(
            activeGoal: "10K Progression",
            experienceLevel: "Intermediate",
            useMetric: true,
            userHeightCm: 175.0,
            now: sunday,
            calendar: cal
        )

        let horizon = SessionHorizonCore.synthesizeHorizon(
            startDate: cal.date(byAdding: .day, value: 1, to: sunday) ?? sunday,
            daysCount: 5,
            runs: [],
            context: context
        )

        #expect(horizon.count == 5)
        let fifthDay = horizon[4]
        #expect(fifthDay.sessionTitle.contains("Long Run 10 km"))
        #expect(fifthDay.spec.minutesLow == 50)
        #expect(fifthDay.spec.minutesHigh == 65)
        #expect(fifthDay.spec.paceBand != nil)
    }

    @Test("Quality workouts receive Zone 4/5 pace bands instead of Zone 2 or literal string")
    func testQualityWorkoutPaceBands() {
        let specMon = SessionHorizonCore.templateSpecForWeekday(
            weekday: 2, // Monday 10K
            activeGoal: "10K Progression",
            experienceLevel: "Intermediate",
            useMetric: true
        )
        #expect(specMon.intensityZone == .zone4Tempo)

        let specThu = SessionHorizonCore.templateSpecForWeekday(
            weekday: 5, // Thursday 5K
            activeGoal: "5K Rhythm",
            experienceLevel: "Intermediate",
            useMetric: true
        )
        #expect(specThu.intensityZone == .zone5Interval)
    }

    @Test("MacroVolumeCore 30-Day 4-week buckets sum strictly to 30-day total and match 7-Day total")
    func testMacroVolumeCoreExactPartitioning() {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "en_US_POSIX")
        let now = Date(timeIntervalSince1970: 1_793_050_000)

        // Include runs across the entire 30-day window (including days 24..29 ago which old Sunday-to-Sunday weeks dropped!)
        let dayOffsets: [(daysAgo: Int, meters: Double)] = [
            (29, 9500),
            (26, 9500),
            (20, 12700),
            (18, 12700),
            (13, 6650),
            (10, 6650),
            (8, 23000),
            (2, 6400)
        ]

        let samples = dayOffsets.enumerated().map { idx, item in
            let date = cal.date(byAdding: .day, value: -item.daysAgo, to: now) ?? now
            return VolumeRunSample(
                id: UUID(),
                date: date,
                totalDistanceMeters: item.meters,
                durationSeconds: item.meters * 0.36,
                workingAvgPace: 360,
                workingAvgHeartRate: 148,
                workingAvgCadence: 158,
                classification: idx % 2 == 0 ? "Easy Run" : "Steady Effort"
            )
        }

        let summary30d = MacroVolumeCore.evaluateVolumeSummary(
            allRuns: samples,
            timeRange: "30 Days",
            now: now,
            calendar: cal
        )
        let summary7d = MacroVolumeCore.evaluateVolumeSummary(
            allRuns: samples,
            timeRange: "7 Days",
            now: now,
            calendar: cal
        )

        #expect(abs(summary30d.totalDistanceMeters - 87_100.0) < 0.01)

        let snapshot = TemporalSnapshotCore.evaluateSnapshot(runs: samples, now: now, calendar: cal)
        let thisWeekMeters = summary30d.trailing4Weeks.last?.distanceMeters ?? 0.0
        #expect(abs(thisWeekMeters - snapshot.thisWeek.totalDistanceMeters) < 0.01)

        let sum7Days = summary7d.trailing7Days.map(\.distanceMeters).reduce(0.0, +)
        #expect(abs(sum7Days - summary7d.totalDistanceMeters) < 0.01)
    }

    @Test("DashboardTrajectorySynthesis reconciles stale On Track headline when Building Base")
    func testDashboardTrajectoryReconcileHeadline() {
        let assessment = TrajectoryAssessment(
            verdict: .onTrack,
            efDelta: 0.05,
            hrDelta: -2.0,
            oscDelta: -0.2,
            vrDelta: -0.1,
            avgRecentEF: 1.15,
            avgRecentOsc: 8.8,
            avgRecentVR: 8.2
        )
        let benchmark = GoalBenchmarkCore.evaluate(
            goal: "10K Race",
            currentWeeklyKm: 20.3,
            longestRunKm: 10.6,
            userHeightCm: 175.0,
            experienceLevel: "Intermediate / Enthusiast"
        )
        let synthesis = MacroVolumeCore.evaluateDashboardTrajectory(
            assessment: assessment,
            benchmark: benchmark,
            trainingGoal: "10K Race",
            paceContext: "6:00 /km"
        )

        #expect(synthesis.directiveCode == "TRAJECTORY_BUILDING_BASE")
        #expect(synthesis.badgeLabel == "Building Base")
        #expect(synthesis.canonicalHeadline == "Building Aerobic Base")
        #expect(synthesis.reconcileHeadline("On Track For Goal") == "Building Aerobic Base")
        #expect(synthesis.reconcileHeadline("") == "Building Aerobic Base")
        #expect(synthesis.reconcileHeadline("Steady Base Momentum") == "Steady Base Momentum")
    }

    @Test("SteadyStateSplitDrift returns nil on intervals/tempo even with large HR spikes")
    func testSteadyStateSplitDriftExcludesIntervalsAndTempo() {
        // Warmup 110 BPM -> Surge 165 BPM (+55 BPM surge) on interval/tempo run
        let intervalSplits: [(pace: Double, hr: Int)] = [
            (pace: 360.0, hr: 110),
            (pace: 290.0, hr: 155),
            (pace: 280.0, hr: 165)
        ]
        let drift = SessionHorizonCore.evaluateSteadyStateSplitDrift(
            splits: intervalSplits,
            isIntervalOrTempo: true
        )
        #expect(drift == nil)
    }

    @Test("SteadyStateSplitDrift returns nil on normal aerobic warmup lag (5-8 BPM rise)")
    func testSteadyStateSplitDriftIgnoresNormalWarmupLag() {
        // Continuous aerobic run with subtle 6 BPM warmup rise between steady split 1 and split 2
        let aerobicSplits: [(pace: Double, hr: Int)] = [
            (pace: 360.0, hr: 135),
            (pace: 360.0, hr: 140),
            (pace: 360.0, hr: 146)
        ]
        let drift = SessionHorizonCore.evaluateSteadyStateSplitDrift(
            splits: aerobicSplits,
            isIntervalOrTempo: false
        )
        #expect(drift == nil)
    }

    @Test("SteadyStateSplitDrift returns actual heart rate rise (e.g. 14 BPM, not inflated to 18) when rise >= 12 BPM")
    func testSteadyStateSplitDriftReturnsActualUninflatedRise() {
        // Continuous run: split 0 cold start (132), split 1 baseline (140), split 2 drifted (154) -> hrRise = 14
        let driftedSplits: [(pace: Double, hr: Int)] = [
            (pace: 360.0, hr: 132),
            (pace: 360.0, hr: 140),
            (pace: 365.0, hr: 154)
        ]
        let drift = SessionHorizonCore.evaluateSteadyStateSplitDrift(
            splits: driftedSplits,
            isIntervalOrTempo: false
        )
        #expect(drift == 14)
    }

    @Test("Dynamic Max Heart Rate returns athlete-specific zone ceilings")
    func testDynamicMaxHeartRateCeilings() {
        let z1 = SessionHorizonCore.resolveDynamicMaxHeartRate(
            zone: .zone1Flush,
            zone1Ceiling: 134,
            zone2Ceiling: 144,
            zone4TempoCeiling: 154,
            zone5IntervalCeiling: 164
        )
        #expect(z1 == "< 134 BPM")

        let z2 = SessionHorizonCore.resolveDynamicMaxHeartRate(
            zone: .zone2Base,
            zone1Ceiling: 134,
            zone2Ceiling: 144,
            zone4TempoCeiling: 154,
            zone5IntervalCeiling: 164
        )
        #expect(z2 == "< 144 BPM")

        let z3 = SessionHorizonCore.resolveDynamicMaxHeartRate(
            zone: .zone3Steady,
            zone1Ceiling: 134,
            zone2Ceiling: 144,
            zone4TempoCeiling: 154,
            zone5IntervalCeiling: 164
        )
        #expect(z3 == "< 144 BPM")

        let z4 = SessionHorizonCore.resolveDynamicMaxHeartRate(
            zone: .zone4Tempo,
            zone1Ceiling: 134,
            zone2Ceiling: 144,
            zone4TempoCeiling: 154,
            zone5IntervalCeiling: 164
        )
        #expect(z4 == "< 154 BPM")

        let z5 = SessionHorizonCore.resolveDynamicMaxHeartRate(
            zone: .zone5Interval,
            zone1Ceiling: 134,
            zone2Ceiling: 144,
            zone4TempoCeiling: 154,
            zone5IntervalCeiling: 164
        )
        #expect(z5 == "< 164 BPM")

        let rest = SessionHorizonCore.resolveDynamicMaxHeartRate(
            zone: .rest
        )
        #expect(rest == "Rest")
    }

    @Test("AthleteSynthesisContext supports defaulted optional periodization properties")
    func testAthleteSynthesisContextDefaults() {
        let now = Date(timeIntervalSince1970: 1700000000)
        let ctx = AthleteSynthesisContext(now: now)

        #expect(ctx.targetDate == nil)
        #expect(ctx.targetDistanceKm == nil)
        #expect(ctx.targetPaceSecPerKm == nil)
        #expect(ctx.targetDaysPerWeek == nil)
        #expect(ctx.preferredLongRunWeekday == nil)
        #expect(!ctx.subjectiveDistress)

        let raceDate = now.addingTimeInterval(86400 * 42)
        var custom = AthleteSynthesisContext(
            activeGoal: "Marathon",
            experienceLevel: "Advanced",
            useMetric: true,
            userHeightCm: 180.0,
            now: now,
            targetDate: raceDate,
            targetDistanceKm: 42.195,
            targetPaceSecPerKm: 270.0,
            targetDaysPerWeek: 5,
            preferredLongRunWeekday: 1,
            subjectiveDistress: true
        )
        #expect(custom.targetDate == raceDate)
        #expect(custom.targetDistanceKm == 42.195)
        #expect(custom.targetPaceSecPerKm == 270.0)
        #expect(custom.targetDaysPerWeek == 5)
        #expect(custom.preferredLongRunWeekday == 1)
        #expect(custom.subjectiveDistress)

        custom.subjectiveDistress = false
        #expect(!custom.subjectiveDistress)
    }

    @Test("TrainingPhase resolution handles goal, timeline, and layoff states")
    func testTrainingPhaseResolution() {
        let cal = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 1700000000)

        // 1. Recovery or Injury goal overrides timeline
        let recPhase = SessionSynthesisCore.resolveTrainingPhase(
            activeGoal: "Injury Recovery",
            targetDate: now.addingTimeInterval(86400 * 10),
            now: now,
            runs: [],
            calendar: cal
        )
        #expect(recPhase == .recovery)

        // Helper to generate consistent runs
        func makeRuns(count: Int, spacingDays: Int = 3) -> [SynthesisRunSample] {
            (0..<count).map { idx in
                SynthesisRunSample(
                    date: now.addingTimeInterval(-Double(idx * spacingDays * 86400)),
                    durationSeconds: 2400,
                    distanceMeters: 7000,
                    workingAvgPaceSecPerKm: 340,
                    workingAvgCadenceSPM: 160,
                    workingAvgHeartRateBPM: 145,
                    percentZone4: 0.1,
                    detectedType: "Easy Run"
                )
            }
        }

        let consistentRuns = makeRuns(count: 8, spacingDays: 3)

        // 2. Target date within 0...14 days -> .taper
        let taperPhase = SessionSynthesisCore.resolveTrainingPhase(
            activeGoal: "Marathon",
            targetDate: now.addingTimeInterval(86400 * 10),
            now: now,
            runs: consistentRuns,
            calendar: cal
        )
        #expect(taperPhase == .taper)

        // 3. Target date within 15...35 days -> .peak
        let peakPhase = SessionSynthesisCore.resolveTrainingPhase(
            activeGoal: "Marathon",
            targetDate: now.addingTimeInterval(86400 * 25),
            now: now,
            runs: consistentRuns,
            calendar: cal
        )
        #expect(peakPhase == .peak)

        // 4. Target date > 35 days with consistent runs -> .build
        let buildPhaseWithTarget = SessionSynthesisCore.resolveTrainingPhase(
            activeGoal: "Marathon",
            targetDate: now.addingTimeInterval(86400 * 50),
            now: now,
            runs: consistentRuns,
            calendar: cal
        )
        #expect(buildPhaseWithTarget == .build)

        // 5. Target date nil with consistent runs -> .build
        let buildPhaseNilTarget = SessionSynthesisCore.resolveTrainingPhase(
            activeGoal: "Half Marathon",
            targetDate: nil,
            now: now,
            runs: consistentRuns,
            calendar: cal
        )
        #expect(buildPhaseNilTarget == .build)

        // 6. Low volume (0-5 runs) -> .base
        let lowVolumeRuns = makeRuns(count: 3, spacingDays: 5)
        let basePhaseLowVolume = SessionSynthesisCore.resolveTrainingPhase(
            activeGoal: "Half Marathon",
            targetDate: now.addingTimeInterval(86400 * 60),
            now: now,
            runs: lowVolumeRuns,
            calendar: cal
        )
        #expect(basePhaseLowVolume == .base)

        // 7. Returning from > 14-day layoff -> .base
        // 6 runs completed 20-30 days ago, zero runs in last 16 days
        let layoffRuns = (0..<6).map { idx in
            SynthesisRunSample(
                date: now.addingTimeInterval(-Double((16 + idx * 2) * 86400)),
                durationSeconds: 2400,
                distanceMeters: 7000,
                workingAvgPaceSecPerKm: 340,
                workingAvgCadenceSPM: 160,
                workingAvgHeartRateBPM: 145,
                percentZone4: 0.1,
                detectedType: "Easy Run"
            )
        }
        let basePhaseLayoff = SessionSynthesisCore.resolveTrainingPhase(
            activeGoal: "Marathon",
            targetDate: now.addingTimeInterval(86400 * 60),
            now: now,
            runs: layoffRuns,
            calendar: cal
        )
        #expect(basePhaseLayoff == .base)
    }

    @Test("evaluate30DayTrajectory returns .insufficientData on sparse data or layoff")
    func testTrajectoryInsufficientData() {
        let cal = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 1700000000)

        // 0 runs -> .insufficientData
        let assessmentZero = SessionSynthesisCore.evaluate30DayTrajectory(from: [], now: now, calendar: cal)
        #expect(assessmentZero.verdict == .insufficientData)

        // Stale runs > 30 days ago -> .insufficientData
        let staleRun = SynthesisRunSample(
            date: now.addingTimeInterval(-86400 * 35),
            durationSeconds: 3000,
            distanceMeters: 8000,
            workingAvgPaceSecPerKm: 350,
            workingAvgCadenceSPM: 160,
            workingAvgHeartRateBPM: 145,
            percentZone4: 0.1,
            detectedType: "Easy Run"
        )
        let assessmentStale = SessionSynthesisCore.evaluate30DayTrajectory(from: [staleRun], now: now, calendar: cal)
        #expect(assessmentStale.verdict == .insufficientData)

        // Only 1 recent run (< 2 in recent) -> .insufficientData
        let oneRecent = SynthesisRunSample(
            date: now.addingTimeInterval(-86400 * 3),
            durationSeconds: 3000,
            distanceMeters: 8000,
            workingAvgPaceSecPerKm: 350,
            workingAvgCadenceSPM: 160,
            workingAvgHeartRateBPM: 145,
            percentZone4: 0.1,
            detectedType: "Easy Run"
        )
        let assessmentOne = SessionSynthesisCore.evaluate30DayTrajectory(from: [oneRecent], now: now, calendar: cal)
        #expect(assessmentOne.verdict == .insufficientData)

        // Runs with missing heart rate (workingAvgHeartRateBPM == 0) -> filtered out -> .insufficientData
        let zeroHRRuns = (0..<6).map { idx in
            SynthesisRunSample(
                date: now.addingTimeInterval(-Double(idx * 3 * 86400)),
                durationSeconds: 3000,
                distanceMeters: 8000,
                workingAvgPaceSecPerKm: 350,
                workingAvgCadenceSPM: 160,
                workingAvgHeartRateBPM: 0,
                percentZone4: 0.1,
                detectedType: "Easy Run"
            )
        }
        let assessmentZeroHR = SessionSynthesisCore.evaluate30DayTrajectory(from: zeroHRRuns, now: now, calendar: cal)
        #expect(assessmentZeroHR.verdict == .insufficientData)
    }

    @Test("SessionSynthesisCore+Load helper functions calculate load, volume, and drift boundaries")
    func testLoadHelpers() {
        let cal = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 1700000000)

        // 1. hasRecentQualityStimulus
        let qualityIntervals = SynthesisRunSample(
            date: now.addingTimeInterval(-3600 * 24), // 24h ago
            durationSeconds: 1800,
            distanceMeters: 5000,
            workingAvgPaceSecPerKm: 300,
            workingAvgCadenceSPM: 170,
            workingAvgHeartRateBPM: 165,
            percentZone4: 0.35,
            detectedType: "Intervals"
        )
        #expect(SessionSynthesisCore.hasRecentQualityStimulus(runs: [qualityIntervals], withinHours: 48, of: now))

        let staleQuality = SynthesisRunSample(
            date: now.addingTimeInterval(-3600 * 50), // 50h ago
            durationSeconds: 1800,
            distanceMeters: 5000,
            workingAvgPaceSecPerKm: 300,
            workingAvgCadenceSPM: 170,
            workingAvgHeartRateBPM: 165,
            percentZone4: 0.35,
            detectedType: "Intervals"
        )
        #expect(!SessionSynthesisCore.hasRecentQualityStimulus(runs: [staleQuality], withinHours: 48, of: now))

        // 2. weeklyRunCountAndMinutes over trailing 7 days
        let runInWeek1 = SynthesisRunSample(
            date: now.addingTimeInterval(-86400 * 2),
            durationSeconds: 3600,
            distanceMeters: 10000,
            workingAvgPaceSecPerKm: 360,
            workingAvgCadenceSPM: 160,
            workingAvgHeartRateBPM: 145,
            percentZone4: 0.1,
            detectedType: "Easy Run"
        )
        let runInWeek2 = SynthesisRunSample(
            date: now.addingTimeInterval(-86400 * 5),
            durationSeconds: 1800,
            distanceMeters: 5000,
            workingAvgPaceSecPerKm: 360,
            workingAvgCadenceSPM: 160,
            workingAvgHeartRateBPM: 145,
            percentZone4: 0.1,
            detectedType: "Easy Run"
        )
        let runOutsideWeek = SynthesisRunSample(
            date: now.addingTimeInterval(-86400 * 9),
            durationSeconds: 3600,
            distanceMeters: 10000,
            workingAvgPaceSecPerKm: 360,
            workingAvgCadenceSPM: 160,
            workingAvgHeartRateBPM: 145,
            percentZone4: 0.1,
            detectedType: "Easy Run"
        )
        let weekly = SessionSynthesisCore.weeklyRunCountAndMinutes(
            runs: [runInWeek1, runInWeek2, runOutsideWeek],
            priorTo: now,
            calendar: cal
        )
        #expect(weekly.count == 2)
        #expect(weekly.minutes == 90.0)

        // 3. cumulativeDailyLoad
        let morningRun = SynthesisRunSample(
            date: now.addingTimeInterval(-3600 * 8),
            durationSeconds: 1500, // 25 min
            distanceMeters: 4500,
            workingAvgPaceSecPerKm: 330,
            workingAvgCadenceSPM: 162,
            workingAvgHeartRateBPM: 142,
            percentZone4: 0.10,
            detectedType: "Easy Run"
        )
        let eveningRun = SynthesisRunSample(
            date: now.addingTimeInterval(-3600 * 2),
            durationSeconds: 1500, // 25 min (total 50 min = 3000s)
            distanceMeters: 4500,
            workingAvgPaceSecPerKm: 330,
            workingAvgCadenceSPM: 162,
            workingAvgHeartRateBPM: 144,
            percentZone4: 0.15,
            detectedType: "Easy Run"
        )
        let doubleLoad = SessionSynthesisCore.cumulativeDailyLoad(runsOnDay: [morningRun, eveningRun])
        #expect(doubleLoad.runCount == 2)
        #expect(doubleLoad.totalDurationSeconds == 3000.0)
        #expect(doubleLoad.maxPercentZone4 == 0.15)
        #expect(doubleLoad.hasHighIntensityOrLongDuration)

        // 4. recentBoundedDriftRun
        let driftCandidate = SynthesisRunSample(
            date: now.addingTimeInterval(-3600 * 12),
            durationSeconds: 3000,
            distanceMeters: 8000,
            workingAvgPaceSecPerKm: 350,
            workingAvgCadenceSPM: 158,
            workingAvgHeartRateBPM: 150,
            percentZone4: 0.1,
            detectedType: "Steady Effort",
            hadCardiacDrift: true,
            driftBPM: 14
        )
        let foundDrift = SessionSynthesisCore.recentBoundedDriftRun(runs: [driftCandidate], withinHours: 48, of: now)
        #expect(foundDrift?.id == driftCandidate.id)

        let staleDrift = SynthesisRunSample(
            date: now.addingTimeInterval(-3600 * 72), // 3 days ago
            durationSeconds: 3000,
            distanceMeters: 8000,
            workingAvgPaceSecPerKm: 350,
            workingAvgCadenceSPM: 158,
            workingAvgHeartRateBPM: 150,
            percentZone4: 0.1,
            detectedType: "Steady Effort",
            hadCardiacDrift: true,
            driftBPM: 18
        )
        let notFoundStale = SessionSynthesisCore.recentBoundedDriftRun(runs: [staleDrift], withinHours: 48, of: now)
        #expect(notFoundStale == nil)
    }

    @Test("Progressive long run scales by phase and clamps per goal safely")
    func testProgressiveLongRunKm() {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "en_US_POSIX")
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        // Cold start (0 runs) returns conservative entry
        let coldMarathon = SessionHorizonCore.progressiveLongRunKm(
            activeGoal: "Marathon",
            phase: .build,
            runs: [],
            now: now,
            calendar: cal
        )
        #expect(coldMarathon == 14.0)

        let coldHalf = SessionHorizonCore.progressiveLongRunKm(
            activeGoal: "Half Marathon",
            phase: .base,
            runs: [],
            now: now,
            calendar: cal
        )
        #expect(coldHalf == 12.0)

        let cold10K = SessionHorizonCore.progressiveLongRunKm(
            activeGoal: "10K Progression",
            phase: .base,
            runs: [],
            now: now,
            calendar: cal
        )
        #expect(cold10K == 10.0)

        let cold5K = SessionHorizonCore.progressiveLongRunKm(
            activeGoal: "5K Speed",
            phase: .base,
            runs: [],
            now: now,
            calendar: cal
        )
        #expect(cold5K == 7.0)

        // Marathon: 20 km longest run in 30d -> +10% = 22.0 km
        let sample20k = SynthesisRunSample(
            date: now.addingTimeInterval(-86400 * 5),
            durationSeconds: 6600,
            distanceMeters: 20_000,
            workingAvgPaceSecPerKm: 330,
            workingAvgCadenceSPM: 165,
            workingAvgHeartRateBPM: 152,
            percentZone4: 0.1,
            detectedType: "Long Run"
        )
        let marathonProg = SessionHorizonCore.progressiveLongRunKm(
            activeGoal: "Marathon",
            phase: .build,
            runs: [sample20k],
            now: now,
            calendar: cal
        )
        #expect(marathonProg == 22.0)

        // Half Marathon: 16 km longest run -> +10% = 17.6 km
        let sample16k = SynthesisRunSample(
            date: now.addingTimeInterval(-86400 * 4),
            durationSeconds: 5200,
            distanceMeters: 16_000,
            workingAvgPaceSecPerKm: 325,
            workingAvgCadenceSPM: 168,
            workingAvgHeartRateBPM: 155,
            percentZone4: 0.1,
            detectedType: "Long Run"
        )
        let halfProg = SessionHorizonCore.progressiveLongRunKm(
            activeGoal: "Half Marathon",
            phase: .build,
            runs: [sample16k],
            now: now,
            calendar: cal
        )
        #expect(halfProg == 17.6)

        // Taper: 20 km * 0.65 = 13.0 km (clamped to [12.0, 21.0] for Half)
        let halfTaper = SessionHorizonCore.progressiveLongRunKm(
            activeGoal: "Half Marathon",
            phase: .taper,
            runs: [sample20k],
            now: now,
            calendar: cal
        )
        #expect(halfTaper == 13.0)

        // Layoff (> 14 days) clamps back to default
        let oldRun = SynthesisRunSample(
            date: now.addingTimeInterval(-86400 * 20),
            durationSeconds: 7200,
            distanceMeters: 24_000,
            workingAvgPaceSecPerKm: 300,
            workingAvgCadenceSPM: 170,
            workingAvgHeartRateBPM: 158,
            percentZone4: 0.1,
            detectedType: "Long Run"
        )
        let layoffMarathon = SessionHorizonCore.progressiveLongRunKm(
            activeGoal: "Marathon",
            phase: .build,
            runs: [oldRun],
            now: now,
            calendar: cal
        )
        #expect(layoffMarathon == 14.0)
    }

    @Test("Effective weekly run days clamps target and trailing days to [3, 6]")
    func testEffectiveWeeklyRunDaysClamping() {
        #expect(SessionHorizonCore.effectiveWeeklyRunDays(targetDaysPerWeek: 3, trailingActiveDays: nil) == 3)
        #expect(SessionHorizonCore.effectiveWeeklyRunDays(targetDaysPerWeek: 7, trailingActiveDays: nil) == 6)
        #expect(SessionHorizonCore.effectiveWeeklyRunDays(targetDaysPerWeek: 2, trailingActiveDays: nil) == 3)
        #expect(SessionHorizonCore.effectiveWeeklyRunDays(targetDaysPerWeek: nil, trailingActiveDays: 4) == 4)
        #expect(SessionHorizonCore.effectiveWeeklyRunDays(targetDaysPerWeek: nil, trailingActiveDays: 2) == 3)
        #expect(SessionHorizonCore.effectiveWeeklyRunDays(targetDaysPerWeek: nil, trailingActiveDays: nil) == 6)
    }

    @Test("Steady-state split drift excludes severe walking deceleration (> 25 s/km)")
    func testSteadyStateSplitDriftExcludesSevereWalkingDeceleration() {
        // Severe walking deceleration: pace slows by 60 s/km (360 -> 420), hr rises 16 BPM -> returns nil
        let walkSplits: [(pace: Double, hr: Int)] = [
            (pace: 360.0, hr: 135),
            (pace: 360.0, hr: 140),
            (pace: 420.0, hr: 156)
        ]
        let walkDrift = SessionHorizonCore.evaluateSteadyStateSplitDrift(
            splits: walkSplits,
            isIntervalOrTempo: false
        )
        #expect(walkDrift == nil)

        // Moderate fatigue deceleration: pace slows by 15 s/km (360 -> 375), hr rises 14 BPM -> returns 14
        let fatigueSplits: [(pace: Double, hr: Int)] = [
            (pace: 360.0, hr: 135),
            (pace: 360.0, hr: 140),
            (pace: 375.0, hr: 154)
        ]
        let fatigueDrift = SessionHorizonCore.evaluateSteadyStateSplitDrift(
            splits: fatigueSplits,
            isIntervalOrTempo: false
        )
        #expect(fatigueDrift == 14)
    }

    @Test("SynthesizeHorizon adapts 3-day frequency into 3 runs and 4 rest days")
    func testSynthesizeHorizonThreeDayFrequency() {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "en_US_POSIX")
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 4
        comps.day = 5 // Sunday (weekday 1)
        comps.hour = 8
        let sunday = cal.date(from: comps) ?? Date()

        let context = AthleteSynthesisContext(
            activeGoal: "10K Progression",
            experienceLevel: "Intermediate",
            useMetric: true,
            userHeightCm: 175.0,
            now: sunday,
            calendar: cal,
            targetDaysPerWeek: 3
        )

        let horizon = SessionHorizonCore.synthesizeHorizon(
            startDate: sunday,
            daysCount: 7,
            runs: [],
            context: context
        )

        #expect(horizon.count == 7)
        let restDays = horizon.filter(\.isRestDay)
        let runDays = horizon.filter { !$0.isRestDay }

        #expect(restDays.count == 4)
        #expect(runDays.count == 3)

        // Exactly 1 quality day (Zone 4 Tempo), 1 aerobic base day (Zone 2), and 1 long run
        let qualityDays = runDays.filter { $0.spec.intent == .train && ($0.spec.title.contains("Threshold") || $0.spec.title.contains("Intervals") || $0.spec.title.contains("Tempo")) }
        let longRunDays = runDays.filter { $0.spec.title.lowercased().contains("long run") }

        #expect(qualityDays.count >= 1)
        #expect(longRunDays.count == 1)
    }

    @Test("SynthesizeHorizon downgrades high intensity to Zone 2 when deload is active")
    func testSynthesizeHorizonDeloadDowngrade() {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "en_US_POSIX")
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 4
        comps.day = 5 // Sunday
        comps.hour = 8
        let sunday = cal.date(from: comps) ?? Date()

        let context = AthleteSynthesisContext(
            activeGoal: "10K Progression",
            experienceLevel: "Intermediate",
            useMetric: true,
            userHeightCm: 175.0,
            now: sunday,
            calendar: cal
        )

        let horizon = SessionHorizonCore.synthesizeHorizon(
            startDate: sunday,
            daysCount: 5,
            runs: [],
            context: context,
            isDeloadActive: true
        )

        // None of the days should remain Zone 4 Tempo or Zone 5 Interval
        for day in horizon where !day.isRestDay {
            #expect(!day.sessionTitle.contains("Threshold Intervals"))
            #expect(!day.sessionTitle.contains("Tempo Progression"))
        }
    }

    @Test("SynthesizeHorizon attaches limiter primer when latest run exhibited cadence fade")
    func testSynthesizeHorizonLimiterAttachment() {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "en_US_POSIX")
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        let runWithFade = SynthesisRunSample(
            date: now.addingTimeInterval(-3600 * 6),
            durationSeconds: 2400,
            distanceMeters: 6000,
            workingAvgPaceSecPerKm: 340,
            workingAvgCadenceSPM: 156,
            workingAvgHeartRateBPM: 148,
            percentZone4: 0.05,
            detectedType: "Easy Run",
            hadCadenceFade: true
        )

        let context = AthleteSynthesisContext(
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            userHeightCm: 175.0,
            now: now,
            calendar: cal
        )

        let horizon = SessionHorizonCore.synthesizeHorizon(
            startDate: now,
            daysCount: 5,
            runs: [runWithFade],
            context: context
        )

        // At least one non-rest day should have "Rhythm Intervals" primer attached
        let primers = horizon.compactMap { $0.spec.primerTitle }
        #expect(primers.contains("Rhythm Intervals"))
    }

    @Test("Detect recent limiters catches excessive bounce and cadence fade")
    func testDetectRecentLimiters() {
        // 1. Excessive bounce from high vertical ratio (> 9.0)
        let highVR = SessionSynthesisCore.detectRecentLimiters(
            verticalRatio: 9.6,
            verticalOscillationCm: 8.5,
            cadenceSPM: 162,
            cadenceFloor: 150,
            hasCadenceFadeTag: false,
            cadenceSlope: nil,
            splitCadences: []
        )
        #expect(highVR.hadExcessiveBounce)
        #expect(!highVR.hadCadenceFade)

        // 2. Excessive bounce from high vertical oscillation (> 10.0 cm)
        let highOsc = SessionSynthesisCore.detectRecentLimiters(
            verticalRatio: 7.8,
            verticalOscillationCm: 10.8,
            cadenceSPM: 160,
            cadenceFloor: 150,
            hasCadenceFadeTag: false,
            cadenceSlope: nil,
            splitCadences: []
        )
        #expect(highOsc.hadExcessiveBounce)
        #expect(!highOsc.hadCadenceFade)

        // 3. Excessive bounce from sub-floor cadence
        let subFloor = SessionSynthesisCore.detectRecentLimiters(
            verticalRatio: 8.0,
            verticalOscillationCm: 8.2,
            cadenceSPM: 144,
            cadenceFloor: 150,
            hasCadenceFadeTag: false,
            cadenceSlope: nil,
            splitCadences: []
        )
        #expect(subFloor.hadExcessiveBounce)
        #expect(!subFloor.hadCadenceFade)

        // 4. Cadence fade from tag
        let tagFade = SessionSynthesisCore.detectRecentLimiters(
            verticalRatio: 7.5,
            verticalOscillationCm: 8.0,
            cadenceSPM: 162,
            cadenceFloor: 150,
            hasCadenceFadeTag: true,
            cadenceSlope: nil,
            splitCadences: []
        )
        #expect(!tagFade.hadExcessiveBounce)
        #expect(tagFade.hadCadenceFade)

        // 5. Cadence fade from negative cadence slope (< -0.15)
        let slopeFade = SessionSynthesisCore.detectRecentLimiters(
            verticalRatio: 7.5,
            verticalOscillationCm: 8.0,
            cadenceSPM: 162,
            cadenceFloor: 150,
            hasCadenceFadeTag: false,
            cadenceSlope: -0.22,
            splitCadences: []
        )
        #expect(slopeFade.hadCadenceFade)

        let gentleSlope = SessionSynthesisCore.detectRecentLimiters(
            verticalRatio: 7.5,
            verticalOscillationCm: 8.0,
            cadenceSPM: 162,
            cadenceFloor: 150,
            hasCadenceFadeTag: false,
            cadenceSlope: -0.05,
            splitCadences: []
        )
        #expect(!gentleSlope.hadCadenceFade)

        // 6. Cadence fade from split cadences (early - late >= 5.0 SPM across 3+ splits)
        let splitFade = SessionSynthesisCore.detectRecentLimiters(
            verticalRatio: 7.5,
            verticalOscillationCm: 8.0,
            cadenceSPM: 162,
            cadenceFloor: 150,
            hasCadenceFadeTag: false,
            cadenceSlope: nil,
            splitCadences: [166.0, 164.0, 156.0]
        )
        #expect(splitFade.hadCadenceFade)

        let steadySplits = SessionSynthesisCore.detectRecentLimiters(
            verticalRatio: 7.5,
            verticalOscillationCm: 8.0,
            cadenceSPM: 162,
            cadenceFloor: 150,
            hasCadenceFadeTag: false,
            cadenceSlope: nil,
            splitCadences: [162.0, 161.0, 162.0]
        )
        #expect(!steadySplits.hadCadenceFade)
        #expect(!steadySplits.hadExcessiveBounce)
    }

    @Test("evaluate30DayTrajectory correctly resolves easeUp and onTrack verdicts")
    func testEvaluate30DayTrajectoryVerdicts() {
        let cal = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        // 1. Sparse older runs (< 2 older runs in days 15..30) returns .insufficientData
        let sparseOlder = [
            SynthesisRunSample(
                date: now.addingTimeInterval(-86400 * 2),
                durationSeconds: 3000,
                distanceMeters: 8000,
                workingAvgPaceSecPerKm: 350,
                workingAvgCadenceSPM: 160,
                workingAvgHeartRateBPM: 145,
                percentZone4: 0.1,
                detectedType: "Easy Run"
            ),
            SynthesisRunSample(
                date: now.addingTimeInterval(-86400 * 5),
                durationSeconds: 3000,
                distanceMeters: 8000,
                workingAvgPaceSecPerKm: 350,
                workingAvgCadenceSPM: 160,
                workingAvgHeartRateBPM: 145,
                percentZone4: 0.1,
                detectedType: "Easy Run"
            ),
            SynthesisRunSample(
                date: now.addingTimeInterval(-86400 * 20),
                durationSeconds: 3000,
                distanceMeters: 8000,
                workingAvgPaceSecPerKm: 350,
                workingAvgCadenceSPM: 160,
                workingAvgHeartRateBPM: 145,
                percentZone4: 0.1,
                detectedType: "Easy Run"
            )
        ]
        let assessmentSparse = SessionSynthesisCore.evaluate30DayTrajectory(from: sparseOlder, now: now, calendar: cal)
        #expect(assessmentSparse.verdict == .insufficientData)

        // 2. Declining efficiency factor (efDelta <= -0.02) triggers .easeUp
        let easeUpRunsEF = [
            SynthesisRunSample(
                date: now.addingTimeInterval(-86400 * 2),
                durationSeconds: 3000,
                distanceMeters: 8000,
                workingAvgPaceSecPerKm: 360,
                workingAvgCadenceSPM: 160,
                workingAvgHeartRateBPM: 155,
                percentZone4: 0.1,
                detectedType: "Easy Run",
                efficiencyFactor: 1.10
            ),
            SynthesisRunSample(
                date: now.addingTimeInterval(-86400 * 6),
                durationSeconds: 3000,
                distanceMeters: 8000,
                workingAvgPaceSecPerKm: 360,
                workingAvgCadenceSPM: 160,
                workingAvgHeartRateBPM: 155,
                percentZone4: 0.1,
                detectedType: "Easy Run",
                efficiencyFactor: 1.10
            ),
            SynthesisRunSample(
                date: now.addingTimeInterval(-86400 * 18),
                durationSeconds: 3000,
                distanceMeters: 8000,
                workingAvgPaceSecPerKm: 340,
                workingAvgCadenceSPM: 162,
                workingAvgHeartRateBPM: 145,
                percentZone4: 0.1,
                detectedType: "Easy Run",
                efficiencyFactor: 1.25
            ),
            SynthesisRunSample(
                date: now.addingTimeInterval(-86400 * 22),
                durationSeconds: 3000,
                distanceMeters: 8000,
                workingAvgPaceSecPerKm: 340,
                workingAvgCadenceSPM: 162,
                workingAvgHeartRateBPM: 145,
                percentZone4: 0.1,
                detectedType: "Easy Run",
                efficiencyFactor: 1.25
            )
        ]
        let assessmentEaseUpEF = SessionSynthesisCore.evaluate30DayTrajectory(from: easeUpRunsEF, now: now, calendar: cal)
        #expect(assessmentEaseUpEF.verdict == .easeUp)

        // 3. Elevated heart rate drift (hrDelta >= 3.0) triggers .easeUp
        let easeUpRunsHR = [
            SynthesisRunSample(
                date: now.addingTimeInterval(-86400 * 3),
                durationSeconds: 3000,
                distanceMeters: 8000,
                workingAvgPaceSecPerKm: 350,
                workingAvgCadenceSPM: 160,
                workingAvgHeartRateBPM: 152,
                percentZone4: 0.1,
                detectedType: "Easy Run"
            ),
            SynthesisRunSample(
                date: now.addingTimeInterval(-86400 * 7),
                durationSeconds: 3000,
                distanceMeters: 8000,
                workingAvgPaceSecPerKm: 350,
                workingAvgCadenceSPM: 160,
                workingAvgHeartRateBPM: 152,
                percentZone4: 0.1,
                detectedType: "Easy Run"
            ),
            SynthesisRunSample(
                date: now.addingTimeInterval(-86400 * 17),
                durationSeconds: 3000,
                distanceMeters: 8000,
                workingAvgPaceSecPerKm: 350,
                workingAvgCadenceSPM: 160,
                workingAvgHeartRateBPM: 145,
                percentZone4: 0.1,
                detectedType: "Easy Run"
            ),
            SynthesisRunSample(
                date: now.addingTimeInterval(-86400 * 21),
                durationSeconds: 3000,
                distanceMeters: 8000,
                workingAvgPaceSecPerKm: 350,
                workingAvgCadenceSPM: 160,
                workingAvgHeartRateBPM: 145,
                percentZone4: 0.1,
                detectedType: "Easy Run"
            )
        ]
        let assessmentEaseUpHR = SessionSynthesisCore.evaluate30DayTrajectory(from: easeUpRunsHR, now: now, calendar: cal)
        #expect(assessmentEaseUpHR.verdict == .easeUp)

        // 4. Positive efficiency or lower heart rate triggers .onTrack
        let onTrackRuns = [
            SynthesisRunSample(
                date: now.addingTimeInterval(-86400 * 3),
                durationSeconds: 3000,
                distanceMeters: 8000,
                workingAvgPaceSecPerKm: 330,
                workingAvgCadenceSPM: 162,
                workingAvgHeartRateBPM: 140,
                percentZone4: 0.1,
                detectedType: "Easy Run",
                efficiencyFactor: 1.30
            ),
            SynthesisRunSample(
                date: now.addingTimeInterval(-86400 * 7),
                durationSeconds: 3000,
                distanceMeters: 8000,
                workingAvgPaceSecPerKm: 330,
                workingAvgCadenceSPM: 162,
                workingAvgHeartRateBPM: 140,
                percentZone4: 0.1,
                detectedType: "Easy Run",
                efficiencyFactor: 1.30
            ),
            SynthesisRunSample(
                date: now.addingTimeInterval(-86400 * 18),
                durationSeconds: 3000,
                distanceMeters: 8000,
                workingAvgPaceSecPerKm: 345,
                workingAvgCadenceSPM: 160,
                workingAvgHeartRateBPM: 146,
                percentZone4: 0.1,
                detectedType: "Easy Run",
                efficiencyFactor: 1.20
            ),
            SynthesisRunSample(
                date: now.addingTimeInterval(-86400 * 22),
                durationSeconds: 3000,
                distanceMeters: 8000,
                workingAvgPaceSecPerKm: 345,
                workingAvgCadenceSPM: 160,
                workingAvgHeartRateBPM: 146,
                percentZone4: 0.1,
                detectedType: "Easy Run",
                efficiencyFactor: 1.20
            )
        ]
        let assessmentOnTrack = SessionSynthesisCore.evaluate30DayTrajectory(from: onTrackRuns, now: now, calendar: cal)
        #expect(assessmentOnTrack.verdict == .onTrack)
    }

    @Test("Cold-start baseline fallback produces safe defaults without historical runs")
    func testColdStartBaselineFallback() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let cal = Calendar(identifier: .gregorian)

        let baseline = SessionSynthesisCore.computeWeightedBaseline(from: [], priorTo: now, calendar: cal)
        #expect(baseline.pace == 340.0)
        #expect(baseline.cadence == 155)

        let stats = SessionSynthesisCore.computeWeightedBaselineStats(from: [], priorTo: now, calendar: cal)
        #expect(stats == nil)

        let context = AthleteSynthesisContext(
            activeGoal: "10K Progression",
            experienceLevel: "Novice",
            useMetric: true,
            userHeightCm: 175.0,
            now: now,
            calendar: cal
        )
        let horizon = SessionHorizonCore.synthesizeHorizon(
            startDate: now,
            daysCount: 5,
            runs: [],
            context: context
        )
        #expect(horizon.count == 5)
        #expect(horizon[0].spec.cadenceFloor == 150)
        #expect(horizon[0].spec.paceBand != nil)
    }

    @Test("TrainingPhase resolution detects internal layoff gaps between historical runs")
    func testTrainingPhaseInternalLayoff() {
        let cal = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        // 6 total runs in 30 days, recent run is 2 days ago, but there is an internal 17-day gap
        let runDates: [Int] = [2, 4, 6, 23, 25, 27]
        let runs = runDates.map { daysAgo in
            SynthesisRunSample(
                date: now.addingTimeInterval(-Double(daysAgo * 86400)),
                durationSeconds: 2400,
                distanceMeters: 7000,
                workingAvgPaceSecPerKm: 340,
                workingAvgCadenceSPM: 160,
                workingAvgHeartRateBPM: 145,
                percentZone4: 0.1,
                detectedType: "Easy Run"
            )
        }

        let phase = SessionSynthesisCore.resolveTrainingPhase(
            activeGoal: "Marathon",
            targetDate: now.addingTimeInterval(86400 * 60),
            now: now,
            runs: runs,
            calendar: cal
        )
        #expect(phase == .base)
    }

    @Test("Progressive long run scales to boundaries for Marathon and Half")
    func testProgressiveLongRunBoundaries() {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "en_US_POSIX")
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        // Marathon upper bound clamp: 30 km * 1.10 = 33.0 km -> clamped to max 32.0 km
        let sample30k = SynthesisRunSample(
            date: now.addingTimeInterval(-86400 * 4),
            durationSeconds: 9900,
            distanceMeters: 30_000,
            workingAvgPaceSecPerKm: 330,
            workingAvgCadenceSPM: 165,
            workingAvgHeartRateBPM: 152,
            percentZone4: 0.1,
            detectedType: "Long Run"
        )
        let marathonCapped = SessionHorizonCore.progressiveLongRunKm(
            activeGoal: "Marathon",
            phase: .build,
            runs: [sample30k],
            now: now,
            calendar: cal
        )
        #expect(marathonCapped == 32.0)

        // Marathon lower bound taper clamp: 16 km * 0.65 = 10.4 km -> clamped to min 14.0 km
        let sample16k = SynthesisRunSample(
            date: now.addingTimeInterval(-86400 * 4),
            durationSeconds: 5280,
            distanceMeters: 16_000,
            workingAvgPaceSecPerKm: 330,
            workingAvgCadenceSPM: 165,
            workingAvgHeartRateBPM: 152,
            percentZone4: 0.1,
            detectedType: "Long Run"
        )
        let marathonTaperMin = SessionHorizonCore.progressiveLongRunKm(
            activeGoal: "Marathon",
            phase: .taper,
            runs: [sample16k],
            now: now,
            calendar: cal
        )
        #expect(marathonTaperMin == 14.0)

        // Half Marathon upper bound clamp: 20 km * 1.10 = 22.0 km -> clamped to max 21.0 km
        let sample20k = SynthesisRunSample(
            date: now.addingTimeInterval(-86400 * 3),
            durationSeconds: 6600,
            distanceMeters: 20_000,
            workingAvgPaceSecPerKm: 330,
            workingAvgCadenceSPM: 165,
            workingAvgHeartRateBPM: 152,
            percentZone4: 0.1,
            detectedType: "Long Run"
        )
        let halfCapped = SessionHorizonCore.progressiveLongRunKm(
            activeGoal: "Half Marathon",
            phase: .build,
            runs: [sample20k],
            now: now,
            calendar: cal
        )
        #expect(halfCapped == 21.0)
    }

    @Test("Effective weekly run days and custom preferred long run weekday in synthesizeHorizon")
    func testEffectiveWeeklyRunDaysAndPreferredLongRunWeekday() {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "en_US_POSIX")
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 4
        comps.day = 5 // Sunday (weekday 1)
        comps.hour = 8
        let sunday = cal.date(from: comps) ?? Date()

        #expect(SessionHorizonCore.effectiveWeeklyRunDays(targetDaysPerWeek: 4, trailingActiveDays: nil) == 4)
        #expect(SessionHorizonCore.effectiveWeeklyRunDays(targetDaysPerWeek: 5, trailingActiveDays: nil) == 5)
        #expect(SessionHorizonCore.effectiveWeeklyRunDays(targetDaysPerWeek: 6, trailingActiveDays: nil) == 6)
        #expect(SessionHorizonCore.effectiveWeeklyRunDays(targetDaysPerWeek: 7, trailingActiveDays: nil) == 6)
        #expect(SessionHorizonCore.effectiveWeeklyRunDays(targetDaysPerWeek: 1, trailingActiveDays: nil) == 3)

        let contextSundayLong = AthleteSynthesisContext(
            activeGoal: "Half Marathon",
            experienceLevel: "Intermediate",
            useMetric: true,
            userHeightCm: 175.0,
            now: sunday,
            calendar: cal,
            targetDaysPerWeek: 4,
            preferredLongRunWeekday: 1 // Sunday
        )

        let horizon = SessionHorizonCore.synthesizeHorizon(
            startDate: sunday,
            daysCount: 7,
            runs: [],
            context: contextSundayLong
        )

        #expect(horizon.count == 7)
        let restDays = horizon.filter(\.isRestDay)
        let runDays = horizon.filter { !$0.isRestDay }
        #expect(restDays.count == 3)
        #expect(runDays.count == 4)

        let sundayDay = horizon[0]
        #expect(sundayDay.sessionTitle.contains("Long Run"))

        let saturdayDay = horizon[6]
        #expect(!saturdayDay.sessionTitle.contains("Long Run"))
    }

    @Test("TrainingZoneCore supports Marathon and Fun goals with safe bridging cap")
    func testTrainingZoneCoreGoalPaceBridgingAndNewGoals() {
        let marathonZones = TrainingZoneCore.calculateZones(
            anchorPaceSecPerKm: 300.0,
            activeGoal: "Marathon"
        )
        #expect(marathonZones.zone4Threshold.lowSecPerKm == 295.0)
        #expect(marathonZones.zone4Threshold.highSecPerKm == 308.0)
        #expect(marathonZones.zone5Interval.lowSecPerKm == 285.0)
        #expect(marathonZones.zone5Interval.highSecPerKm == 295.0)

        let funZones = TrainingZoneCore.calculateZones(
            anchorPaceSecPerKm: 300.0,
            activeGoal: "Fun"
        )
        #expect(funZones.zone4Threshold.lowSecPerKm == 295.0)
        #expect(funZones.zone4Threshold.highSecPerKm == 310.0)
        #expect(funZones.zone5Interval.lowSecPerKm == 295.0)
        #expect(funZones.zone5Interval.highSecPerKm == 310.0)

        let safeBridged = TrainingZoneCore.calculateZones(
            anchorPaceSecPerKm: 300.0,
            activeGoal: "Marathon",
            targetPaceSecPerKm: 290.0
        )
        #expect(safeBridged.zone4Threshold.lowSecPerKm == 285.0)
        #expect(safeBridged.zone4Threshold.highSecPerKm == 298.0)

        let cappedBridged = TrainingZoneCore.calculateZones(
            anchorPaceSecPerKm: 300.0,
            activeGoal: "Marathon",
            targetPaceSecPerKm: 240.0
        )
        #expect(cappedBridged.zone4Threshold.lowSecPerKm == 280.0)
        #expect(cappedBridged.zone4Threshold.highSecPerKm == 293.0)

        let slowerTarget = TrainingZoneCore.calculateZones(
            anchorPaceSecPerKm: 300.0,
            activeGoal: "Marathon",
            targetPaceSecPerKm: 320.0
        )
        #expect(slowerTarget.zone4Threshold.lowSecPerKm == 295.0)
        #expect(slowerTarget.zone4Threshold.highSecPerKm == 308.0)
    }

    @Test("AthleteCalibrationCore makeIntent preserves prescribed drill title and adapted cadence")
    func testAthleteCalibrationCoreMakeIntentPreservesDrillAndCadence() {
        let specWithPrimer = PlannedSessionSpec(
            kind: "run",
            intent: .train,
            title: "Zone 2 Base Run",
            minutesLow: 30,
            minutesHigh: 45,
            paceBand: "5:30–5:50/km",
            cadenceFloor: 150,
            primerTitle: "Cadence Pyramids"
        )

        let intent = AthleteCalibrationCore.makeIntent(
            spec: specWithPrimer,
            subjectiveDistress: false,
            day: "Mon"
        )

        #expect(intent.prescribedDrillTitle == "Cadence Pyramids")
        #expect(intent.prescribedDrillId == "cadencePyramids")
        #expect(intent.targetCadenceSPM == 157)
        #expect(intent.prescribedDurationMinutes == 45)
        #expect(!intent.subjectiveDistress)

        let distressedIntent = AthleteCalibrationCore.makeIntent(
            spec: specWithPrimer,
            subjectiveDistress: true,
            day: "Mon"
        )
        #expect(distressedIntent.intent == .recovery)
        #expect(distressedIntent.subjectiveDistress)
        #expect(distressedIntent.prescribedDrillTitle == nil)
        #expect(distressedIntent.prescribedDrillId == nil)

        let restSpec = PlannedSessionSpec(
            kind: "rest",
            intent: .fullRest,
            title: "Rest Day",
            minutesLow: 0,
            minutesHigh: 0
        )
        let restIntent = AthleteCalibrationCore.makeIntent(
            spec: restSpec,
            subjectiveDistress: false,
            day: "Sun"
        )
        #expect(restIntent.prescribedDrillTitle == nil)
        #expect(restIntent.targetCadenceSPM == nil)
    }

    @Test("Steady-state split drift evaluates strict deceleration and acceleration boundaries")
    func testSteadyStateSplitDriftBoundaries() {
        let boundarySplits: [(pace: Double, hr: Int)] = [
            (pace: 360.0, hr: 135),
            (pace: 360.0, hr: 140),
            (pace: 385.0, hr: 154)
        ]
        let driftBoundary = SessionHorizonCore.evaluateSteadyStateSplitDrift(
            splits: boundarySplits,
            isIntervalOrTempo: false
        )
        #expect(driftBoundary == 14)

        let exceedSplits: [(pace: Double, hr: Int)] = [
            (pace: 360.0, hr: 135),
            (pace: 360.0, hr: 140),
            (pace: 385.1, hr: 154)
        ]
        let driftExceed = SessionHorizonCore.evaluateSteadyStateSplitDrift(
            splits: exceedSplits,
            isIntervalOrTempo: false
        )
        #expect(driftExceed == nil)

        let surgeSplits: [(pace: Double, hr: Int)] = [
            (pace: 360.0, hr: 135),
            (pace: 360.0, hr: 140),
            (pace: 355.0, hr: 152)
        ]
        let driftSurge = SessionHorizonCore.evaluateSteadyStateSplitDrift(
            splits: surgeSplits,
            isIntervalOrTempo: false
        )
        #expect(driftSurge == 12)

        let sprintSplits: [(pace: Double, hr: Int)] = [
            (pace: 360.0, hr: 135),
            (pace: 360.0, hr: 140),
            (pace: 354.0, hr: 154)
        ]
        let driftSprint = SessionHorizonCore.evaluateSteadyStateSplitDrift(
            splits: sprintSplits,
            isIntervalOrTempo: false
        )
        #expect(driftSprint == nil)

        let subtleHRSplits: [(pace: Double, hr: Int)] = [
            (pace: 360.0, hr: 135),
            (pace: 360.0, hr: 140),
            (pace: 365.0, hr: 151)
        ]
        let driftSubtle = SessionHorizonCore.evaluateSteadyStateSplitDrift(
            splits: subtleHRSplits,
            isIntervalOrTempo: false
        )
        #expect(driftSubtle == nil)
    }

    @Test("SynthesizeHorizon supports recovery overrides, multi-day recovery, and imperial units")
    func testSynthesizeHorizonRecoveryOverridesAndImperialUnits() {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "en_US_POSIX")
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 4
        comps.day = 5 // Sunday (weekday 1)
        comps.hour = 8
        let sunday = cal.date(from: comps) ?? Date()

        let context = AthleteSynthesisContext(
            activeGoal: "10K Progression",
            experienceLevel: "Intermediate",
            useMetric: true,
            userHeightCm: 175.0,
            now: sunday,
            calendar: cal
        )

        let recoveryHorizon = SessionHorizonCore.synthesizeHorizon(
            startDate: sunday,
            daysCount: 5,
            runs: [],
            context: context,
            isTomorrowRecovery: true
        )
        #expect(recoveryHorizon[0].sessionTitle == "Zone 1 Recovery Flush (40m)")
        #expect(recoveryHorizon[0].spec.intent == .recoveryFlush)
        #expect(recoveryHorizon[0].spec.hrCap?.contains("< 135 BPM") == true)
        #expect(recoveryHorizon[0].spec.minutesLow == 35)
        #expect(recoveryHorizon[0].spec.minutesHigh == 40)

        let restHorizon = SessionHorizonCore.synthesizeHorizon(
            startDate: sunday,
            daysCount: 5,
            runs: [],
            context: context,
            isTomorrowRest: true
        )
        #expect(restHorizon[0].sessionTitle == "Rest Day")
        #expect(restHorizon[0].isRestDay)
        #expect(restHorizon[0].spec.kind == "rest")
        #expect(restHorizon[0].spec.intent == .fullRest)

        let multiDayHorizon = SessionHorizonCore.synthesizeHorizon(
            startDate: sunday,
            daysCount: 5,
            runs: [],
            context: context,
            recoveryHoursRemaining: 48.0
        )
        let mondayDay = multiDayHorizon[1]
        #expect(mondayDay.spec.intent == .train)
        #expect(mondayDay.sessionTitle.contains("Easy Aerobic Run"))
        #expect(mondayDay.spec.hrCap?.contains("< 148 BPM") == true)

        let imperialContext = AthleteSynthesisContext(
            activeGoal: "10K Progression",
            experienceLevel: "Intermediate",
            useMetric: false,
            userHeightCm: 175.0,
            now: sunday,
            calendar: cal
        )
        let imperialHorizon = SessionHorizonCore.synthesizeHorizon(
            startDate: sunday,
            daysCount: 5,
            runs: [],
            context: imperialContext
        )
        let nonRestDay = imperialHorizon.first { !$0.isRestDay }
        #expect(nonRestDay != nil)
        if let day = nonRestDay {
            #expect(day.spec.paceBand?.contains("/mi") == true)
            #expect(day.sessionTitle.contains("mi"))
        }
    }

    @Test("TrainingZoneCore.resolveFitnessAnchorPace anchors Zone 4 to tempo capacity and shouldDowngradeForStrain gates .easeUp")
    func testFitnessAnchoredZonesAndStrainDowngradeGate() {
        let mixedSamples = [
            TrainingZoneAnchorSample(workingAvgPaceSecPerKm: 480.0, workingAvgHeartRateBPM: 138.0, percentZone4: 0.0, detectedType: "Easy Run", durationSeconds: 2400.0, isPrimer: false),
            TrainingZoneAnchorSample(workingAvgPaceSecPerKm: 391.0, workingAvgHeartRateBPM: 161.0, percentZone4: 0.50, detectedType: "Tempo Run", durationSeconds: 2540.0, isPrimer: false),
            TrainingZoneAnchorSample(workingAvgPaceSecPerKm: 375.0, workingAvgHeartRateBPM: 169.0, percentZone4: 0.74, detectedType: "Tempo Run", durationSeconds: 1909.0, isPrimer: false),
            TrainingZoneAnchorSample(workingAvgPaceSecPerKm: 420.0, workingAvgHeartRateBPM: 145.0, percentZone4: 0.15, detectedType: "Cadence Pyramids", durationSeconds: 600.0, isPrimer: true)
        ]
        // 7:30/km (450 s/km) easy-skewed rolling baseline must NOT drag Zone 4 to 7:23-7:38/km
        let anchor = TrainingZoneCore.resolveFitnessAnchorPace(
            samples: mixedSamples,
            fallbackBaselinePaceSecPerKm: 450.0
        )
        #expect(anchor >= 375.0 && anchor <= 395.0)
        let zones = TrainingZoneCore.calculateZones(anchorPaceSecPerKm: anchor, activeGoal: "10K Race")
        #expect(zones.zone4Threshold.highSecPerKm < 405.0)

        // Easy-only history uses conservative 0.90x offset rather than directly putting easy pace into Z4
        let easyOnlySamples = [
            TrainingZoneAnchorSample(workingAvgPaceSecPerKm: 480.0, workingAvgHeartRateBPM: 136.0, percentZone4: 0.0, detectedType: "Easy Run", durationSeconds: 2400.0, isPrimer: false)
        ]
        let easyAnchor = TrainingZoneCore.resolveFitnessAnchorPace(
            samples: easyOnlySamples,
            fallbackBaselinePaceSecPerKm: 450.0
        )
        #expect(abs(easyAnchor - 405.0) < 0.01)

        // Empty sample list preserves raw baseline fallback
        #expect(TrainingZoneCore.resolveFitnessAnchorPace(samples: [], fallbackBaselinePaceSecPerKm: 340.0) == 340.0)

        // Strain downgrade gate catches .easeUp even when readiness text is productive (e.g. ACWR = 1.32 < 1.40)
        #expect(SessionSynthesisCore.shouldDowngradeForStrain(readinessState: "productive", trajectoryVerdict: .easeUp, hadCardiacDrift: false, subjectiveDistress: false) == true)
        #expect(SessionSynthesisCore.shouldDowngradeForStrain(readinessState: "productive", trajectoryVerdict: .onTrack, hadCardiacDrift: false, subjectiveDistress: false) == false)
    }
}
