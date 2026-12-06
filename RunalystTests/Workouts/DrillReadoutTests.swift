import XCTest
@testable import Runalyst

final class DrillReadoutTests: XCTestCase {

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: "preferredWorkoutIsIndoor")
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: "preferredWorkoutIsIndoor")
        super.tearDown()
    }

    func testPostureCheckReadoutFormat() {
        let readout = DrillReadout.readout(for: .tempoSurges)

        XCTAssertEqual(readout.drillId, .tempoSurges)
        XCTAssertEqual(readout.title, "Posture Check")
        XCTAssertEqual(readout.subtitle, "Tempo Pre-Run • 10 min")
        XCTAssertEqual(
            readout.overview,
            "In this drill, you will complete a mechanical reset before your main run."
        )
        XCTAssertEqual(
            readout.breakdown,
            "You’ll start with a 2-minute easy warm-up jog. This is followed by 4 sets of intervals where you will run at a high, brisk cadence for 30 seconds, followed by a strict 60-second walk to catch your breath. You’ll finish with a 2-minute cool-down."
        )
        XCTAssertTrue(readout.coachingTip.contains("A taller posture reduces vertical bounce and saves energy."))
        XCTAssertTrue(readout.coachingTip.contains("160 SPM target without sprinting."))

        // Verify phase geometry
        let phases = readout.phases
        XCTAssertFalse(phases.isEmpty)

        // Warmup: 2 min = 120 seconds
        XCTAssertEqual(phases.first?.kind, .warmup)
        XCTAssertEqual(phases.first?.durationSeconds, 120)

        // 4 sets of (30s work + 60s walk)
        let workPhases = phases.filter { $0.kind == .work }
        let walkPhases = phases.filter {
            if case .recovery(let isWalk) = $0.kind {
                return isWalk
            }
            return false
        }
        XCTAssertEqual(workPhases.count, 4)
        XCTAssertEqual(walkPhases.count, 4)
        XCTAssertEqual(workPhases.first?.durationSeconds, 30)
        XCTAssertEqual(walkPhases.first?.durationSeconds, 60)

        // Cooldown: 2 min = 120 seconds
        XCTAssertEqual(phases.last?.kind, .cooldown)
        XCTAssertEqual(phases.last?.durationSeconds, 120)

        let totalDuration = phases.reduce(0) { $0 + $1.durationSeconds }
        XCTAssertEqual(totalDuration, 600) // 10 minutes total
    }

    func testStridesReadoutFormat() {
        let readout = DrillReadout.readout(for: .strides)

        XCTAssertEqual(readout.drillId, .strides)
        XCTAssertEqual(readout.title, "Strides")
        XCTAssertEqual(readout.subtitle, "Interval Pre-Run • 15 min")
        XCTAssertEqual(
            readout.overview,
            "In this drill, you will wake up your leg turnover and find a quick, springy rhythm before your run."
        )
        XCTAssertEqual(
            readout.breakdown,
            "You’ll start with a 5-minute easy jog to warm up the joints, followed by 6 short interval sets. In each interval, you’ll accelerate into a 20-second sprint, followed immediately by a 60-second walk to let your heart rate drop completely."
        )
        XCTAssertTrue(readout.coachingTip.contains("Don't fight through fatigue."))
        XCTAssertTrue(readout.coachingTip.contains("Use the full 60-second walk to recover"))

        // Verify phase geometry
        let phases = readout.phases
        XCTAssertFalse(phases.isEmpty)

        // Warm-up: 5 minutes = 300 seconds
        XCTAssertEqual(phases.first?.kind, .warmup)
        XCTAssertEqual(phases.first?.durationSeconds, 300)

        // 6 sets of (20s sprint + 60s walk)
        let workPhases = phases.filter { $0.kind == .work }
        let walkPhases = phases.filter {
            if case .recovery(let isWalk) = $0.kind {
                return isWalk
            }
            return false
        }
        XCTAssertEqual(workPhases.count, 6)
        XCTAssertEqual(walkPhases.count, 6)
        XCTAssertEqual(workPhases.first?.durationSeconds, 20)
        XCTAssertEqual(walkPhases.first?.durationSeconds, 60)

        let totalDuration = phases.reduce(0) { $0 + $1.durationSeconds }
        XCTAssertEqual(totalDuration, 900) // 15 minutes total
    }

    func testDynamicActivationReadoutFormat() {
        let readout = DrillReadout.readout(for: .zone2Run)

        XCTAssertEqual(readout.drillId, .zone2Run)
        XCTAssertEqual(readout.title, "Dynamic Activation")
        XCTAssertEqual(readout.subtitle, "Long Run / Zone 2 Pre-Run • 5 min")
        XCTAssertEqual(
            readout.overview,
            "In this drill, you will complete a continuous warm-up to lubricate your joints without burning vital glycogen."
        )
        XCTAssertEqual(
            readout.breakdown,
            "You’ll execute a single, continuous 5-minute block of low-intensity movement. There are no sprints or intervals—just a steady, progressive effort to elevate your core temperature before your long miles."
        )
        XCTAssertTrue(readout.coachingTip.contains("Keep your breathing entirely through your nose."))
        XCTAssertTrue(readout.coachingTip.contains("Zone 2."))

        // Verify phase geometry
        let phases = readout.phases
        XCTAssertEqual(phases.count, 1)
        XCTAssertEqual(phases.first?.kind, .warmup)
        XCTAssertEqual(phases.first?.durationSeconds, 300) // 5 minutes total
    }

    func testCustomTargetCadenceInterpolation() {
        let readout = DrillReadout.readout(for: .tempoSurges, targetCadence: "164 SPM")
        XCTAssertEqual(readout.targetCadence, "164 SPM")
        XCTAssertTrue(readout.coachingTip.contains("164 SPM target without sprinting"))
    }

    func testAllPreRunDrillsProduceValidReadouts() {
        for drill in PreRunDrillId.allCases {
            let readout = DrillReadout.readout(for: drill)
            XCTAssertFalse(readout.title.isEmpty)
            XCTAssertFalse(readout.overview.isEmpty)
            XCTAssertFalse(readout.breakdown.isEmpty)
            XCTAssertFalse(readout.coachingTip.isEmpty)
            XCTAssertFalse(readout.phases.isEmpty)
            XCTAssertGreaterThan(readout.durationMinutes, 0)
        }
    }

    func testCoachingTipsMatchBetweenTemplateAndReadout() {
        for drillId in PreRunDrillId.allCases {
            let template = DrillTemplate.template(for: drillId)
            let templateCue = template.generateInstructionalCue("165 SPM")
            let readout = DrillReadout.readout(for: drillId, targetCadence: "165 SPM")
            XCTAssertEqual(
                readout.coachingTip,
                templateCue,
                "Coaching tip must exactly match template for \(drillId)"
            )
        }
    }

    func testRhythmIntervalsScalesAcrossAllDurations() {
        for duration in DrillDuration.allCases {
            let readout = DrillReadout.readout(for: .rhythmIntervals, customDuration: duration)
            XCTAssertTrue(
                readout.subtitle.contains("\(duration.rawValue) min"),
                "Subtitle should mention \(duration.rawValue) min"
            )
            XCTAssertEqual(
                readout.overview,
                "In this drill, you will complete a rhythmic tempo tune-up to establish a consistent, economical cadence."
            )
            XCTAssertEqual(readout.durationMinutes, duration.rawValue)
            let totalSeconds = readout.phases.reduce(0) { $0 + $1.durationSeconds }
            XCTAssertEqual(
                totalSeconds,
                duration.rawValue * 60,
                "Total seconds for rhythmIntervals at \(duration) must equal \(duration.rawValue * 60)"
            )
        }
    }

    func testNeuromuscularPrimerScalesAcrossAllDurations() {
        for duration in DrillDuration.allCases {
            let readout = DrillReadout.readout(for: .neuromuscularPrimer, customDuration: duration)
            XCTAssertTrue(
                readout.subtitle.contains("\(duration.rawValue) min"),
                "Subtitle should mention \(duration.rawValue) min"
            )
            XCTAssertEqual(
                readout.overview,
                "In this drill, you will complete quick-step bursts to wake up fast turnover and keep your stride springy and light."
            )
            XCTAssertEqual(readout.durationMinutes, duration.rawValue)
            let totalSeconds = readout.phases.reduce(0) { $0 + $1.durationSeconds }
            XCTAssertEqual(
                totalSeconds,
                duration.rawValue * 60,
                "Total seconds for neuromuscularPrimer at \(duration) must equal \(duration.rawValue * 60)"
            )
        }
    }

    func testAllDrillPhasesSumToExactSelectedDuration() {
        for drillId in PreRunDrillId.allCases {
            for duration in DrillDuration.allCases {
                let drill = PreRunDrill(id: drillId, duration: duration)
                let phases = drill.generatePhases()
                let totalSeconds = phases.reduce(0) { $0 + $1.durationSeconds }
                XCTAssertEqual(
                    totalSeconds,
                    duration.rawValue * 60,
                    "Total phase duration for \(drillId) at \(duration) must be exactly \(duration.rawValue * 60)s"
                )
            }
        }
    }

    func testCadencePyramidsReadinessAdaptationDurationCohesion() {
        let dto = DrillPrescriptionDTO(
            title: "Cadence Pyramids",
            preRunDrillId: PreRunDrillId.cadencePyramids.rawValue,
            purpose: "Rhythm and turnover",
            targetCadence: "163-169 SPM",
            previousCadence: 159,
            durationMinutes: 10
        )
        let fatigueAssessment = ReadinessAssessment(
            state: .acuteFatigue,
            triggers: [.consecutiveHardDays],
            acuteLoad: 350.0,
            chronicWeeklyLoad: 200.0,
            acwr: 1.75,
            mileageDropFraction: nil
        )

        let activeItem = ActiveDrillReadoutItem.adaptive(
            dto: dto,
            readiness: fatigueAssessment
        )

        let readout = activeItem.readout
        // Phase math: 1.5m warm-up (90s) + 2 x (30s work + 45s walk = 150s) + 3m cool-down (180s) = 420s = 7 min
        XCTAssertEqual(readout.totalDurationSeconds, 420)
        XCTAssertEqual(readout.formattedDuration, "7 min")

        // Must display mathematically exact 7 min in subtitle, NEVER rounding up to 8 min
        XCTAssertTrue(readout.subtitle.contains("7 min"), "Subtitle must contain 7 min")
        XCTAssertFalse(readout.subtitle.contains("8 min"), "Subtitle must never display rounded-up 8 min")
        // Overview states the drill purpose without redundant duration
        XCTAssertEqual(
            readout.overview,
            "In this drill, you will complete a cadence progression to eliminate overstriding and protect your knees."
        )
        XCTAssertFalse(readout.overview.contains("7 min"), "Overview must not contain duration")
        XCTAssertFalse(readout.overview.contains("10-minute"), "Overview must not contain duration")
    }

    func testStridesFromPrescriptionDeloadReadoutCohesion() {
        let dto = DrillPrescriptionDTO(
            title: "Strides",
            preRunDrillId: PreRunDrillId.strides.rawValue,
            purpose: "Deload turnover",
            targetCadence: "165 SPM",
            previousCadence: 160,
            durationMinutes: 15,
            readinessState: ReadinessState.deload.rawValue
        )

        let activeItem = ActiveDrillReadoutItem.fromPrescription(
            dto: dto,
            customCoachingTip: "Deload phase in progress."
        )

        let readout = activeItem.readout
        // Phase math: 5m warmup (300s) + 3 x (20s sprint + 90s walk = 330s) + 2m cooldown (120s) = 750s = 12m 30s
        XCTAssertEqual(readout.totalDurationSeconds, 750)
        XCTAssertEqual(readout.formattedDuration, "12m 30s")
        XCTAssertTrue(readout.subtitle.contains("12m 30s"))
        XCTAssertFalse(readout.subtitle.contains("15 min"))
        XCTAssertTrue(readout.breakdown.contains("3 sets of 20-second strides"))
        XCTAssertTrue(readout.breakdown.contains("90 seconds of walk recovery"))
        XCTAssertEqual(readout.readinessState, .deload)
    }

    func testStridesFromPrescriptionAcuteFatigueReadoutCohesion() {
        let dto = DrillPrescriptionDTO(
            title: "Strides",
            preRunDrillId: PreRunDrillId.strides.rawValue,
            purpose: "Active recovery turnover",
            targetCadence: "165 SPM",
            previousCadence: 160,
            durationMinutes: 15,
            readinessState: ReadinessState.acuteFatigue.rawValue
        )

        let activeItem = ActiveDrillReadoutItem.fromPrescription(
            dto: dto,
            customCoachingTip: "Acute fatigue recovery."
        )

        let readout = activeItem.readout
        // Phase math: 5m warmup (300s) + 3 x (20s sprint + 60s walk = 240s) + 2m cooldown (120s) = 660s = 11 min
        XCTAssertEqual(readout.totalDurationSeconds, 660)
        XCTAssertEqual(readout.formattedDuration, "11 min")
        XCTAssertTrue(readout.subtitle.contains("11 min"))
        XCTAssertFalse(readout.subtitle.contains("15 min"))
        XCTAssertTrue(readout.breakdown.contains("3 sets of 20-second strides"))
        XCTAssertTrue(readout.breakdown.contains("1 minute of walk recovery"))
        XCTAssertEqual(readout.readinessState, .acuteFatigue)
    }

    func testTempoSurges35MinMainRunReadoutFormat() {
        let readout = DrillReadout.readout(for: .tempoSurges, customDuration: .thirtyFiveMinutes)

        XCTAssertEqual(readout.drillId, .tempoSurges)
        XCTAssertEqual(readout.subtitle, "Tempo Main Run • 35 min")
        XCTAssertFalse(readout.subtitle.contains("Tempo Pre-Run"))
        XCTAssertTrue(
            readout.breakdown.contains("finishing with a 7-minute cool-down."),
            "Breakdown must dynamically report the 7-minute cooldown matching its 420s cooldown phase"
        )
        XCTAssertFalse(
            readout.breakdown.contains("2-minute cool-down"),
            "Breakdown must not contain hardcoded 2-minute cooldown"
        )

        // Verify phase geometry: 4m warmup (240s) + 4 x (3m work + 3m walk = 1440s) + 7m cooldown (420s) = 2100s
        let phases = readout.phases
        XCTAssertEqual(phases.first?.kind, .warmup)
        XCTAssertEqual(phases.first?.durationSeconds, 240)
        XCTAssertEqual(phases.last?.kind, .cooldown)
        XCTAssertEqual(phases.last?.durationSeconds, 420)
        XCTAssertEqual(readout.totalDurationSeconds, 2100)
    }

    func testPreRunDrillPreciseStructureSummarySubMinuteCooldown() {
        // Acute fatigue 5m Cadence Pyramids drill has 1m warmup, 2x (20s work / 30s walk), and 90s (1.5m) cooldown
        let drill = PreRunDrill(
            id: .cadencePyramids,
            duration: .fiveMinutes,
            readinessState: .acuteFatigue
        )

        XCTAssertEqual(drill.formattedPhasesDuration, "4m 10s")
        XCTAssertEqual(drill.totalPhasesDurationSeconds, 250)
        XCTAssertEqual(drill.preciseStructureSummary, "1m in • 2x (20s / 30s) • 1.5m out")
        XCTAssertFalse(drill.preciseStructureSummary.contains("1m out"), "90s cooldown must format as 1.5m out, not truncated to 1m out")
    }

    @MainActor
    func testRunDetailCadenceFloorMatchingDiagnosticCopy() {
        // Run with cadence exactly matching floor (150 SPM)
        let matchingRun = RunRecord(
            hkWorkoutID: UUID(),
            date: Date(),
            totalDistanceMeters: 5000,
            duration: 2400,
            rawAvgPace: 467,
            rawAvgHeartRate: 138,
            rawAvgCadence: 150,
            workingAvgPace: 467,
            workingAvgCadence: 150,
            workingAvgHeartRate: 138,
            workingDistanceMeters: 5000,
            workingDurationSeconds: 2400,
            paceCV: 0.05,
            paceSlope: 0.0,
            percentZone4: 0.0,
            detectedTypeRaw: "Steady Effort"
        )
        let detailView = RunDetailView(runRecord: matchingRun)
        let takeaways = detailView.deterministicRunAnalysisTakeaways

        let cadTakeaway = takeaways.first(where: { $0.title == "Cadence & Form" })
        XCTAssertNotNil(cadTakeaway)
        XCTAssertTrue(
            cadTakeaway?.detail.contains("matching your 150 SPM mechanical floor") ?? false,
            "When cadence == floor, must say 'matching your X SPM mechanical floor', not 'safely above'"
        )
        XCTAssertFalse(
            cadTakeaway?.detail.contains("safely above") ?? false,
            "Must not say 'safely above' when cad == floor"
        )
    }

    func testWorkoutPhaseTimelineGeneration() {
        // Strides 15 min: Warmup (5m) + 6 x (20s work + 60s walk) + Cooldown (2m)
        let stridesDrill = PreRunDrill(id: .strides, duration: .fifteenMinutes)
        let stridesPhases = stridesDrill.generatePhases()

        XCTAssertFalse(stridesPhases.isEmpty)
        XCTAssertEqual(stridesPhases.first?.kind, .warmup)
        XCTAssertEqual(stridesPhases.first?.durationSeconds, 300)
        XCTAssertEqual(stridesPhases.first?.formattedDuration, "5m")

        let workPhases = stridesPhases.filter { $0.kind == .work }
        let recPhases = stridesPhases.filter {
            if case .recovery = $0.kind { return true }
            return false
        }
        XCTAssertEqual(workPhases.count, 6)
        XCTAssertEqual(recPhases.count, 6)
        XCTAssertEqual(workPhases.first?.durationSeconds, 20)
        XCTAssertEqual(recPhases.first?.durationSeconds, 60)
        XCTAssertEqual(recPhases.first?.name, "Walk")

        XCTAssertEqual(stridesPhases.last?.kind, .cooldown)
        XCTAssertEqual(stridesPhases.last?.durationSeconds, 120)

        // All drill cases across durations generate non-empty phases
        for drillId in PreRunDrillId.allCases {
            for duration in DrillDuration.allCases {
                let drill = PreRunDrill(id: drillId, duration: duration)
                let phases = drill.generatePhases()
                XCTAssertFalse(phases.isEmpty, "Phases should not be empty for \(drillId) at \(duration)")
                XCTAssertTrue(phases.allSatisfy { $0.durationSeconds > 0 })
            }
        }
    }

    // MARK: - Upcoming Schedule Card Scannability & Parsing Tests

    @MainActor
    func testUpcomingScheduleCardView_ParseSessionSchedule() {
        let p1 = UpcomingScheduleCardView.parseSessionSchedule("Aerobic Consistency Run (8 km)")
        XCTAssertEqual(p1.name, "Aerobic Consistency Run")
        XCTAssertEqual(p1.detail, "8 km")

        let p2 = UpcomingScheduleCardView.parseSessionSchedule("Zone 2 Steady (45m)")
        XCTAssertEqual(p2.name, "Zone 2 Steady")
        XCTAssertEqual(p2.detail, "45m")

        let p3 = UpcomingScheduleCardView.parseSessionSchedule("6 km Easy Aerobic Run")
        XCTAssertEqual(p3.name, "Easy Aerobic Run")
        XCTAssertEqual(p3.detail, "6 km")

        let p4 = UpcomingScheduleCardView.parseSessionSchedule("Long Run 14 km")
        XCTAssertEqual(p4.name, "Long Run")
        XCTAssertEqual(p4.detail, "14 km")

        let p5 = UpcomingScheduleCardView.parseSessionSchedule("Long Run 8.5 mi")
        XCTAssertEqual(p5.name, "Long Run")
        XCTAssertEqual(p5.detail, "8.5 mi")

        let p6 = UpcomingScheduleCardView.parseSessionSchedule("Tempo Surges • 30m")
        XCTAssertEqual(p6.name, "Tempo Surges")
        XCTAssertEqual(p6.detail, "30m")

        let p7 = UpcomingScheduleCardView.parseSessionSchedule("Rest Day")
        XCTAssertEqual(p7.name, "Rest Day")
        XCTAssertNil(p7.detail)
    }

    @MainActor
    func testUpcomingScheduleCardView_ScheduleCategoryScannability() {
        let restDay = MicrocycleDay(id: "1", dayLabel: "Wed", sessionTitle: "Rest Day", iconName: "bed.double.fill", isRestDay: true)
        XCTAssertEqual(UpcomingScheduleCardView.ScheduleCategory.category(for: restDay), .rest)

        let longDay = MicrocycleDay(id: "2", dayLabel: "Thu", sessionTitle: "Long Run 14 km", iconName: "figure.run", isRestDay: false)
        XCTAssertEqual(UpcomingScheduleCardView.ScheduleCategory.category(for: longDay), .longRun)

        let speedDay = MicrocycleDay(id: "3", dayLabel: "Tue", sessionTitle: "Tempo Surges (30m)", iconName: "bolt.fill", isRestDay: false)
        XCTAssertEqual(UpcomingScheduleCardView.ScheduleCategory.category(for: speedDay), .speedTempo)

        let easyDay = MicrocycleDay(id: "4", dayLabel: "Sun", sessionTitle: "Aerobic Consistency Run (8 km)", iconName: "leaf.fill", isRestDay: false)
        XCTAssertEqual(UpcomingScheduleCardView.ScheduleCategory.category(for: easyDay), .easyRecovery)

        let steadyDay = MicrocycleDay(id: "5", dayLabel: "Mon", sessionTitle: "Zone 2 Steady (45m)", iconName: "figure.run", isRestDay: false)
        XCTAssertEqual(UpcomingScheduleCardView.ScheduleCategory.category(for: steadyDay), .steadyAerobic)
    }

    func testDrillReadoutIndoorLocationSwitchesPhasesAndBreakdownToRampAndEasyJog() {
        let outdoor = DrillReadout.readout(for: .strides, isIndoor: false)
        XCTAssertFalse(outdoor.phases.contains(where: { $0.kind == .rampUp }))
        XCTAssertTrue(outdoor.phases.contains(where: { $0.name == "Walk" }))

        let indoor = outdoor.updatingLocation(isIndoor: true)
        let rampPhases = indoor.phases.filter { $0.kind == .rampUp }
        XCTAssertEqual(rampPhases.count, 6)
        XCTAssertEqual(rampPhases.first?.name, "Ramp Up")
        XCTAssertEqual(rampPhases.first?.durationSeconds, 12)
        XCTAssertTrue(indoor.phases.contains(where: { $0.name == "Easy Jog Recovery" }))
        XCTAssertTrue(indoor.breakdown.contains("belt ramp"))
        XCTAssertTrue(indoor.breakdown.contains("easy jog recovery"))
    }
}
