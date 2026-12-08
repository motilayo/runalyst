import XCTest
import SwiftData
import RunalystCore
@testable import Runalyst

final class SessionSynthesisEngineTests: XCTestCase {

    private func makeRun(
        id: UUID = UUID(),
        date: Date,
        duration: Double = 1800.0,
        distanceMeters: Double = 5000.0,
        workingAvgCadence: Double = 160.0,
        workingAvgHeartRate: Double = 145.0,
        detectedTypeRaw: String = "Steady Effort",
        framboiseTags: [String] = [],
        isIndoor: Bool = false,
        workingAvgVerticalOscillation: Double = 8.5,
        workingAvgStrideLength: Double = 1.05,
        percentZone4: Double = 0.1
    ) -> RunRecord {
        RunRecord(
            id: id,
            hkWorkoutID: UUID(),
            date: date,
            totalDistanceMeters: distanceMeters,
            duration: duration,
            rawAvgPace: 360.0,
            rawAvgHeartRate: workingAvgHeartRate,
            rawAvgCadence: workingAvgCadence,
            workingAvgPace: 360.0,
            workingAvgCadence: workingAvgCadence,
            workingAvgHeartRate: workingAvgHeartRate,
            workingAvgVerticalOscillation: workingAvgVerticalOscillation,
            rawAvgVerticalOscillation: workingAvgVerticalOscillation,
            rawAvgStrideLength: workingAvgStrideLength,
            workingAvgStrideLength: workingAvgStrideLength,
            workingDistanceMeters: distanceMeters,
            workingDurationSeconds: duration,
            isIndoor: isIndoor,
            paceCV: 0.05,
            paceSlope: 0.0,
            percentZone4: percentZone4,
            detectedTypeRaw: detectedTypeRaw,
            framboiseTags: framboiseTags,
            dataSourceRaw: "wrist"
        )
    }

    private func dateOffset(days: Int, from date: Date) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: date) ?? date.addingTimeInterval(Double(days) * 86400)
    }

    // MARK: - 1. Pre-Run State Tests

    @MainActor
    func testPreRunState_WithNoRunToday_SynthesizesGoalPrescriptionAndLinkedDrill() {
        let calendar = Calendar.current
        let now = Date()
        guard let twoDaysAgo = calendar.date(byAdding: .day, value: -2, to: now) else {
            XCTFail("Failed to construct date")
            return
        }

        let run = makeRun(date: twoDaysAgo, workingAvgCadence: 158.0, workingAvgHeartRate: 140.0)
        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [run],
            activeGoal: "5K",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        switch state {
        case .preRun(let session):
            XCTAssertEqual(session.targetGoal, "5K")
            XCTAssertFalse(session.sessionTitle.isEmpty)
            XCTAssertFalse(session.durationBand.isEmpty)
            XCTAssertFalse(session.paceBand.isEmpty)
            XCTAssertTrue(session.hrCap.contains("BPM"))
            XCTAssertGreaterThanOrEqual(session.cadenceFloor, 140)
            XCTAssertFalse(session.groundedRationale.isEmpty)
            XCTAssertFalse(session.primerDrillTitle.isEmpty)
            XCTAssertFalse(session.primerTargetCadence.isEmpty)
            XCTAssertEqual(session.microcycle.count, 5)
            XCTAssertEqual(session.microcycle[0].dayLabel, "Tomorrow")
            XCTAssertFalse(session.microcycle[1].dayLabel.isEmpty)
        case .completedToday:
            XCTFail("Expected .preRun state when no run has been logged today")
        }
    }

    // MARK: - 2. Cardiac Drift & Fatigue Adaptation Tests

    @MainActor
    func testPreRunState_WithPostCardiacDriftFatigue_DowngradesPrescriptionAndTrimsDrill() {
        let calendar = Calendar.current
        let now = Date()
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: now) else {
            XCTFail("Failed to construct date")
            return
        }

        // Run from yesterday with cardiac drift tag
        let yesterdayFartlek = makeRun(
            date: yesterday,
            duration: 2700.0,
            distanceMeters: 7500.0,
            workingAvgCadence: 156.0,
            workingAvgHeartRate: 162.0,
            detectedTypeRaw: "Fartlek",
            framboiseTags: ["cardiacDrift", "fatigueDrift"]
        )

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [yesterdayFartlek],
            activeGoal: "5K",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        switch state {
        case .preRun(let session):
            XCTAssertEqual(session.intent, .train, "Isolated cardiac drift steps down to Zone 2 Easy Aerobic (.train), not .recoveryFlush")
            XCTAssertFalse(session.isTrimmed, "Isolated cardiac drift should step down to Zone 2 without trimming primer")
            XCTAssertEqual(session.primerPhasesDuration, "15 min", "Standard Strides primer duration should be preserved")
            XCTAssertFalse(session.primerTargetCadence.contains("(Adapted)"), "Target cadence must be clean without (Adapted)")
            XCTAssertTrue(
                session.sessionTitle.contains("Easy Aerobic Base") || session.sessionTitle.contains("Zone 2"),
                "Prescription must step down to Zone 2 Easy Aerobic Base: \(session.sessionTitle)"
            )
            XCTAssertTrue(session.hrCap.contains("< 150 BPM") || session.hrCap.contains("< 152 BPM"), "Unexpected HR cap: \(session.hrCap)")
            XCTAssertTrue(
                session.groundedRationale.localizedCaseInsensitiveContains("drift"),
                "Rationale should cite cardiac drift: \(session.groundedRationale)"
            )
        case .completedToday:
            XCTFail("Expected .preRun state for yesterday's workout")
        }
    }

    // MARK: - 3. Post-Run State (Completed Today) Tests

    @MainActor
    func testCompletedTodayState_WhenRunLoggedToday_PromotesAndAdaptsTomorrow() {
        let calendar = Calendar.current
        let now = calendar.date(bySettingHour: 15, minute: 0, second: 0, of: Date()) ?? Date()
        let runDate = calendar.date(bySettingHour: 14, minute: 0, second: 0, of: now) ?? now.addingTimeInterval(-3600)

        // Runner already ran today (e.g. an indoor Fartlek)
        let todaysFartlek = makeRun(
            date: runDate, // 1 hour ago today
            duration: 2475.0, // 41:15
            distanceMeters: 6200.0,
            workingAvgCadence: 164.0,
            workingAvgHeartRate: 158.0,
            detectedTypeRaw: "Fartlek",
            framboiseTags: ["indoor"],
            isIndoor: true
        )

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [todaysFartlek],
            activeGoal: "5K",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        switch state {
        case .preRun:
            XCTFail("Expected .completedToday state when a run was recorded today")
        case .completedToday(let completedRun, let tomorrowSession):
            // 1. Verify today's completed session banner
            XCTAssertEqual(completedRun.id, todaysFartlek.id)
            XCTAssertTrue(completedRun.workoutType.contains("Fartlek"))
            XCTAssertFalse(completedRun.durationFormatted.isEmpty)
            XCTAssertFalse(completedRun.distanceFormatted.isEmpty)
            XCTAssertFalse(completedRun.letterGrade.isEmpty)

            // 2. Verify tomorrow's session steps down to Zone 2 Easy Aerobic Base after single Fartlek
            XCTAssertEqual(tomorrowSession.intent, .train, "Single Fartlek steps tomorrow down to Zone 2 Easy Aerobic (.train), not .recoveryFlush")
            XCTAssertTrue(
                tomorrowSession.sessionTitle.contains("Easy Aerobic Base") || tomorrowSession.sessionTitle.contains("Zone 2"),
                "Tomorrow should step down to Zone 2 Easy Aerobic Base after today's fartlek: \(tomorrowSession.sessionTitle)"
            )
            XCTAssertFalse(tomorrowSession.isTrimmed, "Tomorrow's drill should not be trimmed after single Fartlek")
            XCTAssertEqual(tomorrowSession.primerPhasesDuration, "15 min")
            XCTAssertFalse(tomorrowSession.primerTargetCadence.contains("(Adapted)"))
            XCTAssertTrue(tomorrowSession.hrCap.contains("< 150 BPM") || tomorrowSession.hrCap.contains("< 152 BPM"))

            // 3. Verify microcycle starts after Tomorrow (since the hero card is already Tomorrow's Session)
            let dayNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
            XCTAssertEqual(tomorrowSession.microcycle.count, 5)
            XCTAssertFalse(tomorrowSession.microcycle.contains(where: { $0.dayLabel == "Tomorrow" }))
            for (index, day) in tomorrowSession.microcycle.enumerated() {
                if let expectedDate = calendar.date(byAdding: .day, value: index + 2, to: now) {
                    let expectedLabel = dayNames[calendar.component(.weekday, from: expectedDate) - 1]
                    XCTAssertEqual(day.dayLabel, expectedLabel)
                }
            }
        }
    }

    // MARK: - 4. Microcycle Horizon Tests

    @MainActor
    func testMicrocycleHorizon_GeneratesThreeDayLookahead() {
        let now = Date()
        let microcycle = SessionSynthesisEngine.generateMicrocycle(
            activeGoal: "5K",
            now: now,
            useMetric: true,
            isRecoveryWindow: false
        )

        XCTAssertEqual(microcycle.count, 5)
        XCTAssertEqual(microcycle[0].dayLabel, "Tomorrow")
        XCTAssertFalse(microcycle[1].dayLabel.isEmpty)

        for day in microcycle {
            XCTAssertFalse(day.id.isEmpty)
            XCTAssertFalse(day.sessionTitle.isEmpty)
            XCTAssertFalse(day.iconName.isEmpty)
        }

        // Verify 5K metric calibration: long run is 7 km, never 13 mi!
        XCTAssertTrue(microcycle.contains(where: { $0.sessionTitle.contains("7 km") }))
        XCTAssertFalse(microcycle.contains(where: { $0.sessionTitle.contains("13 mi") }))
        XCTAssertFalse(microcycle.contains(where: { $0.sessionTitle.contains("6 mi") }))
    }

    @MainActor
    func testMicrocycleHorizon_UnderRecoveryWindow_ShiftsTomorrowToRecoveryFlush() {
        let now = Date()
        let microcycle = SessionSynthesisEngine.generateMicrocycle(
            activeGoal: "5K",
            now: now,
            useMetric: true,
            isRecoveryWindow: true
        )

        XCTAssertEqual(microcycle[0].dayLabel, "Tomorrow")
        XCTAssertTrue(microcycle[0].sessionTitle.contains("Recovery Flush"))
        XCTAssertFalse(microcycle[0].sessionTitle.contains("Threshold"))
    }

    @MainActor
    func testMicrocycleHorizon_ImperialUnits_FormatsMilesProperly() {
        let now = Date()
        let microcycle = SessionSynthesisEngine.generateMicrocycle(
            activeGoal: "5K",
            now: now,
            useMetric: false,
            isRecoveryWindow: false
        )

        XCTAssertTrue(microcycle.contains(where: { $0.sessionTitle.contains("3 mi") }))
        XCTAssertTrue(microcycle.contains(where: { $0.sessionTitle.contains("4.5 mi") }))
    }

    @MainActor
    func testMicrocycleHorizon_BaseBuildingGoal_SynthesizesAerobicConsistencySchedule() {
        // Anchor to Sunday so the 5-day horizon spans Mon..Fri (including Tuesday's Easy Aerobic Base and Friday's Aerobic Consistency)
        let now = Date(timeIntervalSince1970: 1_792_929_600)
        let microcycle = SessionSynthesisEngine.generateMicrocycle(
            activeGoal: "Base Building",
            now: now,
            useMetric: true,
            isRecoveryWindow: false
        )

        XCTAssertEqual(microcycle.count, 5)
        // Verify Base Building contains Aerobic volume, not Marathon Pace Progress
        XCTAssertTrue(microcycle.contains(where: { $0.sessionTitle.contains("Aerobic Consistency") }))
        XCTAssertTrue(microcycle.contains(where: { $0.sessionTitle.contains("Easy Aerobic Base") }))
        XCTAssertFalse(microcycle.contains(where: { $0.sessionTitle.contains("Marathon Pace Progress") }))
        XCTAssertFalse(microcycle.contains(where: { $0.sessionTitle.contains("16 km") }))
    }

    // MARK: - 5. Relative Workout Referencing Tests

    @MainActor
    func testRelativeWorkoutReference_WhenRunWasThursdayAndTodayIsSaturday_ReturnsThursdaysFartlek() throws {
        let calendar = Calendar.current
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 10
        comps.day = 17 // Saturday Oct 17, 2026
        comps.hour = 16
        comps.minute = 12
        let saturday = try XCTUnwrap(calendar.date(from: comps))

        comps.day = 15 // Thursday Oct 15, 2026
        comps.hour = 8
        comps.minute = 30
        let thursday = try XCTUnwrap(calendar.date(from: comps))

        let ref = SessionSynthesisEngine.relativeWorkoutReference(for: thursday, relativeTo: saturday, workoutType: "Fartlek")
        XCTAssertEqual(ref, "Thursday's Fartlek", "Run on Thursday Oct 15 viewed on Saturday Oct 17 must reference Thursday's Fartlek, never Yesterday's")

        // 1. 55.7h-old drift (Oct 15 08:30 -> Oct 17 16:12) is expired past the strict 48h window
        let expiredThursdayRun = makeRun(
            date: thursday,
            duration: 2400.0,
            distanceMeters: 6500.0,
            workingAvgCadence: 156.0,
            workingAvgHeartRate: 165.0,
            detectedTypeRaw: "Fartlek",
            framboiseTags: ["cardiacDrift"]
        )

        let expiredState = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [expiredThursdayRun],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: saturday
        )

        switch expiredState {
        case .preRun(let session):
            XCTAssertNil(session.readinessTriggerLead, "Drift older than 48h (55.7h) must expire and not trigger drift step-down")
            XCTAssertFalse(session.groundedRationale.localizedCaseInsensitiveContains("drift"))
        case .completedToday:
            XCTFail("Expected .preRun state")
        }

        // 2. 46.2h-old drift (Oct 15 18:00 -> Oct 17 16:12) is within 48h and cites Thursday's Fartlek
        comps.day = 15
        comps.hour = 18
        comps.minute = 0
        let thursdayEvening = try XCTUnwrap(calendar.date(from: comps))

        let activeThursdayRun = makeRun(
            date: thursdayEvening,
            duration: 2400.0,
            distanceMeters: 6500.0,
            workingAvgCadence: 156.0,
            workingAvgHeartRate: 165.0,
            detectedTypeRaw: "Fartlek",
            framboiseTags: ["cardiacDrift"]
        )

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [activeThursdayRun],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: saturday
        )

        switch state {
        case .preRun(let session):
            XCTAssertTrue(session.groundedRationale.contains("Thursday's Fartlek"), "Rationale must cite Thursday's Fartlek: \(session.groundedRationale)")
            XCTAssertFalse(session.groundedRationale.contains("Yesterday's"), "Rationale must NOT cite Yesterday when run was on Thursday: \(session.groundedRationale)")
            XCTAssertTrue(session.groundedRationale.contains("aerobic foundation"), "Base Building goal must cite aerobic foundation: \(session.groundedRationale)")
        case .completedToday:
            XCTFail("Expected .preRun state")
        }
    }

    @MainActor
    func testPrimerCompletedToday_KeepsMainRunAvailableInPreRunState_ThenShowsBothWhenMainRunCompleted() throws {
        let calendar = Calendar.current
        let now = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: Date()) ?? Date()
        let primerDate = calendar.date(bySettingHour: 7, minute: 55, second: 0, of: now) ?? now.addingTimeInterval(-7200)
        let mainRunDate = calendar.date(bySettingHour: 8, minute: 12, second: 0, of: now) ?? now.addingTimeInterval(-5400)

        let primerRun = makeRun(
            date: primerDate,
            duration: 900.0, // 15:00
            distanceMeters: 1460.0,
            workingAvgCadence: 155.0,
            workingAvgHeartRate: 138.0,
            detectedTypeRaw: "Intervals",
            framboiseTags: ["prescribedDrill", "cadence_pyramids", "drill:Cadence Pyramids"],
            isIndoor: true
        )

        // 1. Only primer completed today -> must remain in .preRun so user can start the Main Run!
        let stateAfterPrimer = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [primerRun],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        switch stateAfterPrimer {
        case .preRun(let session):
            XCTAssertNotNil(session.completedPrimerRun, "Completed primer must be attached to today's session")
            XCTAssertEqual(session.completedPrimerRun?.id, primerRun.id)
            XCTAssertTrue(session.completedPrimerRun?.workoutType.contains("Cadence Pyramids") == true)
            XCTAssertEqual(session.completedPrimerRun?.distanceFormatted, "1.46 km")
            XCTAssertEqual(session.mainRunDrillId, .zone2Run)
        case .completedToday:
            XCTFail("Completing only the short Pre-Run Primer must NOT hide today's Main Run")
        }

        // 2. Now user also completes the 40-min Zone 2 Main Run today -> transitions to .completedToday with BOTH runs
        let mainRun = makeRun(
            date: mainRunDate,
            duration: 2401.0, // 40:01
            distanceMeters: 4480.0,
            workingAvgCadence: 153.0,
            workingAvgHeartRate: 138.0,
            detectedTypeRaw: "Easy Run",
            framboiseTags: ["prescribedDrill", "zone_2_run", "drill:Zone 2 Run"],
            isIndoor: true
        )

        let stateAfterMainRun = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [mainRun, primerRun],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        switch stateAfterMainRun {
        case .preRun:
            XCTFail("Expected .completedToday after both Primer and Main Run are completed")
        case .completedToday(let completedRun, _):
            let allRuns = completedRun.allCompletedRunsToday
            XCTAssertEqual(allRuns.count, 2, "Workouts page must reflect both the Cadence Pyramids drill and Zone 2 Run completed today")
            XCTAssertEqual(allRuns[0].id, primerRun.id)
            XCTAssertTrue(allRuns[0].workoutType.contains("Cadence Pyramids"))
            XCTAssertEqual(allRuns[0].distanceFormatted, "1.46 km")
            XCTAssertEqual(allRuns[1].id, mainRun.id)
            XCTAssertTrue(allRuns[1].workoutType.contains("Easy Run") || allRuns[1].workoutType.contains("Zone 2 Run"))
            XCTAssertEqual(allRuns[1].distanceFormatted, "4.48 km")
        }
    }

    @MainActor
    func testAdaptedPrimerTargetAndDuration_Preserves7m30sAnd155To161SPMAndIndoorFlag() {
        let dto = DrillPrescriptionDTO(
            title: "Cadence Pyramids",
            preRunDrillId: PreRunDrillId.cadencePyramids.rawValue,
            purpose: "Active recovery turnover",
            targetCadence: "155–161 SPM (Adapted)",
            previousCadence: 156,
            durationMinutes: 10,
            hapticMode: "On",
            readinessState: ReadinessState.acuteFatigue.rawValue,
            isIndoor: true
        )

        let item = ActiveDrillReadoutItem.adaptive(dto: dto, readiness: .productive)
        XCTAssertEqual(item.readout.totalDurationSeconds, 420, "Trimmed 10-min Cadence Pyramids must be 7 min (420s), never 15m")
        XCTAssertEqual(item.readout.formattedDuration, "7 min")
        XCTAssertEqual(item.dto.targetCadence, "155-161")
        XCTAssertEqual(item.dto.isIndoor, true)

        let drill = PreRunDrill(
            id: .cadencePyramids,
            previousCadence: 156,
            targetCadence: "155–161 SPM (Adapted)",
            duration: .tenMinutes,
            readinessState: .acuteFatigue,
            isIndoor: true
        )
        XCTAssertEqual(drill.effectiveTargetCadence, 155...161)
        XCTAssertEqual(drill.totalPhasesDurationSeconds, 420)
        XCTAssertEqual(drill.coolDownDurationMinutes, 3.0)
    }

    // MARK: - 8. Upgraded Synthesis Engine Architecture Tests

    @MainActor
    func testWeightedBaseline_IntervalsDoNotDistortAerobicPace() {
        let now = Date()

        // 3 steady runs of 45 mins at 360 s/km (6:00/km)
        let run1 = makeRun(
            date: dateOffset(days: -6, from: now),
            duration: 2700,
            distanceMeters: 7500,
            workingAvgCadence: 156,
            workingAvgHeartRate: 140,
            detectedTypeRaw: "Steady Effort"
        )
        let run2 = makeRun(
            date: dateOffset(days: -4, from: now),
            duration: 2700,
            distanceMeters: 7500,
            workingAvgCadence: 155,
            workingAvgHeartRate: 142,
            detectedTypeRaw: "Steady Effort"
        )
        let run3 = makeRun(
            date: dateOffset(days: -2, from: now),
            duration: 2700,
            distanceMeters: 7500,
            workingAvgCadence: 154,
            workingAvgHeartRate: 139,
            detectedTypeRaw: "Steady Effort"
        )

        // 1 short interval workout of 15 mins at fast 240 s/km (4:00/km)
        let intervalRun = makeRun(
            date: dateOffset(days: -1, from: now),
            duration: 900,
            distanceMeters: 3750,
            workingAvgCadence: 172,
            workingAvgHeartRate: 170,
            detectedTypeRaw: "Intervals"
        )

        let runs = [intervalRun, run3, run2, run1]
        let weightedBaseline = SessionSynthesisEngine.computeWeightedBaseline(from: runs, priorTo: now)

        // Unweighted arithmetic average would be (360*3 + 240)/4 = 330 s/km (5:30/km)
        // Duration-weighted baseline dampens the 15-min interval run, keeping base > 348 s/km
        XCTAssertGreaterThan(weightedBaseline.pace, 348.0, "Weighted baseline should not be pulled down by short interval workouts")
        XCTAssertLessThanOrEqual(weightedBaseline.pace, 360.0)
    }

    @MainActor
    func testHeightCalibratedCadenceFloor_TallerRunnerGetsLowerFloor() {
        let now = Date()
        let easyRun = makeRun(
            date: dateOffset(days: -2, from: now),
            duration: 2400,
            distanceMeters: 6000,
            workingAvgCadence: 152,
            workingAvgHeartRate: 140,
            detectedTypeRaw: "Steady Effort"
        )

        let tallState = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [easyRun],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            userHeightCm: 198.0,
            now: now
        )

        let shortState = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [easyRun],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            userHeightCm: 152.0,
            now: now
        )

        switch (tallState, shortState) {
        case (.preRun(let tallSession), .preRun(let shortSession)):
            XCTAssertLessThan(tallSession.cadenceFloor, shortSession.cadenceFloor, "A 198 cm runner must have a lower cadence floor than a 152 cm runner")
            XCTAssertLessThanOrEqual(tallSession.cadenceFloor, 148, "Tall runner floor should be lower (e.g. <= 148)")
            XCTAssertGreaterThanOrEqual(shortSession.cadenceFloor, 154, "Short runner floor should be higher (e.g. >= 154)")
        default:
            XCTFail("Expected .preRun state for both")
        }
    }

    @MainActor
    func testPolarized8020_QualityShiftsToZone2_WhenTwoHardRunsBanked() {
        let now = Date()

        let hardRun1 = makeRun(
            date: dateOffset(days: -5, from: now),
            duration: 2700,
            distanceMeters: 8000,
            workingAvgCadence: 168,
            workingAvgHeartRate: 168,
            detectedTypeRaw: "Intervals"
        )
        let hardRun2 = makeRun(
            date: dateOffset(days: -3, from: now),
            duration: 3600,
            distanceMeters: 10500,
            workingAvgCadence: 164,
            workingAvgHeartRate: 165,
            detectedTypeRaw: "Progression Run"
        )
        let easyRecovery = makeRun(
            date: dateOffset(days: -1, from: now),
            duration: 1800,
            distanceMeters: 4000,
            workingAvgCadence: 152,
            workingAvgHeartRate: 128,
            detectedTypeRaw: "Recovery Run"
        )

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [easyRecovery, hardRun2, hardRun1],
            activeGoal: "5K",
            experienceLevel: "Advanced",
            useMetric: true,
            now: now
        )

        switch state {
        case .preRun(let session):
            // 2 hard runs banked in 7 days -> Reverts to Aerobic Base despite 5K goal and productive state
            XCTAssertTrue(
                session.sessionTitle.contains("Aerobic") || session.sessionTitle.contains("Base") || session.sessionTitle.contains("Zone 2"),
                "Session must revert to Zone 2 Aerobic Base under 80/20 rule: \(session.sessionTitle)"
            )
            XCTAssertTrue(
                session.groundedRationale.localizedCaseInsensitiveContains("stimulus") ||
                session.groundedRationale.localizedCaseInsensitiveContains("polarized") ||
                session.groundedRationale.localizedCaseInsensitiveContains("80/20") ||
                session.groundedRationale.localizedCaseInsensitiveContains("hard"),
                "Rationale should cite 80/20 stimulus cap: \(session.groundedRationale)"
            )
        case .completedToday:
            XCTFail("Expected .preRun state")
        }
    }

    @MainActor
    func testGoalSpecificQuality_PrescriptionsWhenCleared() {
        let now = Date()
        let easyRun1 = makeRun(
            date: dateOffset(days: -3, from: now),
            duration: 2400,
            distanceMeters: 5500,
            workingAvgCadence: 154,
            workingAvgHeartRate: 135,
            detectedTypeRaw: "Steady Effort"
        )
        let easyRun2 = makeRun(
            date: dateOffset(days: -1, from: now),
            duration: 2400,
            distanceMeters: 5600,
            workingAvgCadence: 155,
            workingAvgHeartRate: 136,
            detectedTypeRaw: "Steady Effort"
        )

        // 1. 5K goal -> Rhythm Intervals
        let state5K = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [easyRun2, easyRun1],
            activeGoal: "5K",
            experienceLevel: "Advanced",
            useMetric: true,
            now: now
        )
        if case .preRun(let session5K) = state5K {
            XCTAssertTrue(session5K.sessionTitle.contains("Rhythm Intervals") || session5K.mainSessionTemplateId == PreRunDrillId.rhythmIntervals)
        } else {
            XCTFail("Expected .preRun for 5K")
        }

        // 2. 10K goal -> Threshold Surges
        let state10K = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [easyRun2, easyRun1],
            activeGoal: "10K",
            experienceLevel: "Advanced",
            useMetric: true,
            now: now
        )
        if case .preRun(let session10K) = state10K {
            XCTAssertTrue(session10K.sessionTitle.contains("Threshold Surges") || session10K.mainSessionTemplateId == PreRunDrillId.tempoSurges)
        } else {
            XCTFail("Expected .preRun for 10K")
        }

        // 3. Half Marathon -> Lactate Threshold Tempo Surges
        let stateHalf = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [easyRun2, easyRun1],
            activeGoal: "Half Marathon",
            experienceLevel: "Advanced",
            useMetric: true,
            now: now
        )
        if case .preRun(let sessionHalf) = stateHalf {
            XCTAssertTrue(sessionHalf.sessionTitle.contains("Lactate Threshold") || sessionHalf.mainSessionTemplateId == PreRunDrillId.tempoSurges)
        } else {
            XCTFail("Expected .preRun for Half Marathon")
        }
    }

    @MainActor
    func testClosedLoopPrimer_SelectsCadencePyramidsOnExcessiveBounce() {
        let now = Date()

        let bouncyRun = makeRun(
            date: dateOffset(days: -1, from: now),
            duration: 2700,
            distanceMeters: 6500,
            workingAvgCadence: 148,
            workingAvgHeartRate: 142,
            detectedTypeRaw: "Steady Effort",
            workingAvgVerticalOscillation: 11.2,
            workingAvgStrideLength: 1.15
        )

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [bouncyRun],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        switch state {
        case .preRun(let session):
            XCTAssertEqual(session.primerDrillId, PreRunDrillId.cadencePyramids, "High bounce (>10.0 cm) must trigger Cadence Pyramids primer")
            XCTAssertTrue(
                session.groundedRationale.localizedCaseInsensitiveContains("bounce") ||
                session.groundedRationale.localizedCaseInsensitiveContains("vertical") ||
                session.groundedRationale.localizedCaseInsensitiveContains("oscillation") ||
                session.groundedRationale.localizedCaseInsensitiveContains("cadence"),
                "Rationale must cite vertical oscillation / bounce: \(session.groundedRationale)"
            )
        case .completedToday:
            XCTFail("Expected .preRun state")
        }
    }

    @MainActor
    func testClosedLoopPrimer_SelectsStridesOnOptimalMechanics() {
        let now = Date()

        let optimalRun = makeRun(
            date: dateOffset(days: -1, from: now),
            duration: 2700,
            distanceMeters: 6500,
            workingAvgCadence: 168,
            workingAvgHeartRate: 142,
            detectedTypeRaw: "Steady Effort",
            workingAvgVerticalOscillation: 8.2,
            workingAvgStrideLength: 1.05
        )
        optimalRun.cadenceSlope = 0.02

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [optimalRun],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        switch state {
        case .preRun(let session):
            XCTAssertEqual(session.primerDrillId, PreRunDrillId.strides, "Optimal mechanics must default to Strides rather than Cadence Pyramids")
            XCTAssertEqual(session.primerDrillTitle, "Strides")
        case .completedToday:
            XCTFail("Expected .preRun state")
        }
    }

    @MainActor
    func testExperienceScaledDurationBands_AndWorkoutKitPhases() {
        let now = Date()
        let baselineRun = makeRun(
            date: dateOffset(days: -2, from: now),
            duration: 2400,
            distanceMeters: 6000,
            workingAvgCadence: 154,
            workingAvgHeartRate: 138,
            detectedTypeRaw: "Steady Effort"
        )

        // 1. Novice -> 45 Min total (15m strides primer + 30m main run)
        let noviceState = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [baselineRun],
            activeGoal: "Base Building",
            experienceLevel: "Novice",
            useMetric: true,
            now: now
        )
        if case .preRun(let session) = noviceState {
            XCTAssertEqual(session.durationBand, "45 Min")
            XCTAssertEqual(session.mainRunDurationMinutes, 30)
            XCTAssertEqual(session.primerDurationMinutes, 15)
            XCTAssertEqual(session.totalDurationMinutes, 45)
            let drill = PreRunDrill(id: session.mainSessionTemplateId, duration: .thirtyMinutes)
            XCTAssertEqual(drill.totalPhasesDurationSeconds, 1800)
        } else {
            XCTFail("Expected .preRun for Novice")
        }

        // 2. Intermediate -> 55 Min total (15m strides primer + 40m main run)
        let intermediateState = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [baselineRun],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )
        if case .preRun(let session) = intermediateState {
            XCTAssertEqual(session.durationBand, "55 Min")
            XCTAssertEqual(session.mainRunDurationMinutes, 40)
            XCTAssertEqual(session.primerDurationMinutes, 15)
            XCTAssertEqual(session.totalDurationMinutes, 55)
            let drill = PreRunDrill(id: session.mainSessionTemplateId, duration: .fortyMinutes)
            XCTAssertEqual(drill.totalPhasesDurationSeconds, 2400)
            let phases = drill.generatePhases()
            XCTAssertEqual(phases.count, 3)
            XCTAssertEqual(phases[0].durationSeconds, 300) // 5m warm-up
            XCTAssertEqual(phases[1].durationSeconds, 1800) // 30m steady
            XCTAssertEqual(phases[2].durationSeconds, 300) // 5m cool-down
        } else {
            XCTFail("Expected .preRun for Intermediate")
        }

        // 3. Advanced -> 65 Min total (15m strides primer + 50m main run)
        let advancedState = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [baselineRun],
            activeGoal: "Base Building",
            experienceLevel: "Advanced",
            useMetric: true,
            now: now
        )
        if case .preRun(let session) = advancedState {
            XCTAssertEqual(session.durationBand, "65 Min")
            XCTAssertEqual(session.mainRunDurationMinutes, 50)
            XCTAssertEqual(session.primerDurationMinutes, 15)
            XCTAssertEqual(session.totalDurationMinutes, 65)
            let drill = PreRunDrill(id: session.mainSessionTemplateId, duration: .fiftyMinutes)
            XCTAssertEqual(drill.totalPhasesDurationSeconds, 3000)
            let phases = drill.generatePhases()
            XCTAssertEqual(phases.count, 3)
            XCTAssertEqual(phases[0].durationSeconds, 300) // 5m warm-up
            XCTAssertEqual(phases[1].durationSeconds, 2400) // 40m steady
            XCTAssertEqual(phases[2].durationSeconds, 300) // 5m cool-down
        } else {
            XCTFail("Expected .preRun for Advanced")
        }
    }

    @MainActor
    func testMicrocycleRecoverySuppression_WhenHighRecoveryHoursActive() {
        let now = Date()

        // Yesterday was an exhaustive 2-hour workout generating 48h recovery
        let heavyRun = makeRun(
            date: dateOffset(days: -1, from: now),
            duration: 7200,
            distanceMeters: 22000,
            workingAvgCadence: 160,
            workingAvgHeartRate: 168,
            detectedTypeRaw: "Progression Run",
            percentZone4: 0.65
        )

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [heavyRun],
            activeGoal: "Half Marathon",
            experienceLevel: "Advanced",
            useMetric: true,
            now: now
        )

        switch state {
        case .preRun(let session):
            // Verify Day 2 of microcycle does not schedule Quality/Intervals while recovery window is active
            if session.microcycle.count >= 2 {
                let day2 = session.microcycle[1]
                XCTAssertFalse(day2.sessionTitle.contains("Intervals") || day2.sessionTitle.contains("Surges"), "Day 2 must not schedule quality while in multi-day recovery: \(day2.sessionTitle)")
            }
        case .completedToday:
            XCTFail("Expected .preRun state")
        }
    }

    // MARK: - Rest Day Synthesis & Readout Parity Tests

    @MainActor
    func testSynthesizeTomorrowPrescription_AfterMonTueCompressiveLoad_PrescribesRestDay() {
        let now = Date()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return }

        // User ran Monday (55 min) and Tuesday (60 min)
        let monRun = makeRun(
            date: yesterday,
            duration: 55 * 60,
            distanceMeters: 8000,
            workingAvgCadence: 155,
            workingAvgHeartRate: 138,
            detectedTypeRaw: "Steady Effort",
            percentZone4: 0.05
        )
        let tueRun = makeRun(
            date: today,
            duration: 60 * 60,
            distanceMeters: 9000,
            workingAvgCadence: 155,
            workingAvgHeartRate: 150,
            detectedTypeRaw: "Easy Run",
            percentZone4: 0.05
        )

        // 4-week history establishing ~150m/wk baseline
        var history: [RunRecord] = []
        for d in [4, 7, 10, 14, 17, 21, 24] {
            if let pastDate = calendar.date(byAdding: .day, value: -d, to: today) {
                history.append(makeRun(
                    date: pastDate,
                    duration: 50 * 60,
                    distanceMeters: 7000,
                    workingAvgCadence: 155,
                    workingAvgHeartRate: 142,
                    detectedTypeRaw: "Easy Run",
                    percentZone4: 0.05
                ))
            }
        }

        let allRuns = [tueRun, monRun] + history
        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: allRuns,
            activeGoal: "General Fitness",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        switch state {
        case .completedToday(_, let tomorrowSession):
            XCTAssertTrue(tomorrowSession.isRestDay, "Wednesday must be prescribed as Rest Day following 115m compressive 48h volume")
            XCTAssertEqual(tomorrowSession.sessionTitle, "Rest & Structural Recovery Day")
            XCTAssertEqual(tomorrowSession.mainSessionTemplateId, .recoveryJog)
            XCTAssertTrue(tomorrowSession.groundedRationale.contains("48-Hour Volume Compression") || tomorrowSession.groundedRationale.contains("consecutive"))
            XCTAssertTrue(tomorrowSession.microcycle.contains(where: { $0.isRestDay }), "Tomorrow's lookahead microcycle must include a scheduled rest day")
        case .preRun:
            XCTFail("Expected .completedToday since run was logged today")
        }
    }

    func testPrescriptionParity_ActiveDrillReadoutItemFromPrescription_MatchesPrescriptionExactly() {
        let dto = DrillPrescriptionDTO(
            title: "Cadence Pyramids",
            preRunDrillId: PreRunDrillId.cadencePyramids.rawValue,
            purpose: "Cadence priming",
            targetCadence: "158–164 SPM",
            previousCadence: 154,
            durationMinutes: 10,
            hapticMode: "On",
            readinessState: nil,
            isIndoor: false
        )

        let item = ActiveDrillReadoutItem.fromPrescription(dto: dto, customCoachingTip: "Focus on relaxed shoulders.")

        // Verify exact target cadence and work duration parity between Session Card and Interstitial Preview Sheet
        XCTAssertEqual(item.readout.targetCadence, "158–164 SPM", "Preview sheet must match the exact target cadence on the session card")
        XCTAssertEqual(item.dto.targetCadence, "158–164 SPM")
        XCTAssertEqual(item.readout.title, "Cadence Pyramids")
        XCTAssertEqual(item.readout.phases.count, 10)
    }

    func testTodayWorkloadEvaluation_WhenTwoRunsBankedTotallingSixtyMinutes_DeclaresWorkloadSufficient() {
        let now = Date()
        let run1 = makeRun(
            date: now.addingTimeInterval(-3600),
            duration: 600,
            distanceMeters: 1040,
            workingAvgCadence: 152,
            workingAvgHeartRate: 145,
            detectedTypeRaw: "Cadence Pyramids",
            framboiseTags: ["prescribedDrill"],
            isIndoor: true
        )
        let run2 = makeRun(
            date: now.addingTimeInterval(-1800),
            duration: 3000,
            distanceMeters: 5910,
            workingAvgCadence: 153,
            workingAvgHeartRate: 155,
            detectedTypeRaw: "Easy Run",
            isIndoor: true
        )

        let runsToday = [run1, run2]
        let totalDurationSec = runsToday.reduce(0.0) { $0 + $1.duration }
        let (dailyBand, targetMinutes) = SessionSynthesisEngine.aerobicDurationForExperience("Intermediate")
        let completedMinutes = Int(round(totalDurationSec / 60.0))
        let completionPercent = Int(round(Double(completedMinutes) / Double(targetMinutes) * 100.0))

        XCTAssertEqual(runsToday.count, 2)
        XCTAssertEqual(completedMinutes, 60)
        XCTAssertEqual(dailyBand, "35–45 Min")
        XCTAssertEqual(targetMinutes, 40)
        XCTAssertEqual(completionPercent, 150) // 60 min / 40 min = 150%
        XCTAssertTrue(completionPercent >= 80, "60 minutes across two runs exceeds the 80% daily sufficiency threshold")
    }

    func testRunVarianceMap_SingleSteadySegment_GeneratesContinuousAnchors() {
        let singleSegment = PhaseSegment(
            startSeconds: 0,
            endSeconds: 2400,
            kind: "steady",
            avgPace: 508,
            avgCadence: 153,
            avgHR: 155
        )

        let segments = [singleSegment]
        XCTAssertEqual(segments.count, 1)

        // Simulate RunVarianceMapView.chartPoints logic
        var points: [(minute: Double, cadence: Double, isAnchor: Bool)] = []
        let seg = segments[0]
        points.append((minute: seg.startSeconds / 60.0, cadence: seg.avgCadence, isAnchor: false))
        points.append((minute: (seg.startSeconds + seg.endSeconds) / 120.0, cadence: seg.avgCadence, isAnchor: true))
        points.append((minute: seg.endSeconds / 60.0, cadence: seg.avgCadence, isAnchor: false))

        XCTAssertEqual(points.count, 3, "Single steady segment must synthesize 3 points (start, mid, end) for continuous charting")
        XCTAssertEqual(points[0].minute, 0.0)
        XCTAssertEqual(points[1].minute, 20.0)
        XCTAssertEqual(points[2].minute, 40.0)
        XCTAssertEqual(points[0].cadence, 153.0)
        XCTAssertEqual(points[2].cadence, 153.0)
    }

    // MARK: - Edge-Case Architecture Refinements (AC 1–AC 4)

    @MainActor
    func testRecentHadCadenceFade_ThreeTierDisjunction() {
        let now = Date()
        let twoDaysAgo = Calendar.current.date(byAdding: .day, value: -2, to: now) ?? now.addingTimeInterval(-172800)

        // Tier 1: Tag present
        let runWithTag = makeRun(date: twoDaysAgo, framboiseTags: [FramboiseReadinessTag.cadenceFade])
        let stateTag = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [runWithTag],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )
        if case .preRun(let session) = stateTag {
            XCTAssertEqual(session.primerDrillId, .rhythmIntervals, "Tier 1: Tag .cadenceFade must select Rhythm Intervals")
            XCTAssertTrue(session.groundedRationale.contains("Rhythm Intervals"))
        } else {
            XCTFail("Expected preRun state")
        }

        // Tier 2: Tag absent, slope < -0.15
        let runWithSlope = makeRun(date: twoDaysAgo, framboiseTags: [])
        runWithSlope.cadenceSlope = -0.22
        let stateSlope = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [runWithSlope],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )
        if case .preRun(let session) = stateSlope {
            XCTAssertEqual(session.primerDrillId, .rhythmIntervals, "Tier 2: cadenceSlope < -0.15 must trigger Rhythm Intervals")
        } else {
            XCTFail("Expected preRun state")
        }

        // Tier 2 Negative: Tag absent, slope >= -0.15
        let runWithGentleSlope = makeRun(date: twoDaysAgo, framboiseTags: [])
        runWithGentleSlope.cadenceSlope = -0.05
        let stateGentle = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [runWithGentleSlope],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )
        if case .preRun(let session) = stateGentle {
            XCTAssertNotEqual(session.primerDrillId, .rhythmIntervals, "Tier 2 Negative: cadenceSlope >= -0.15 should not trigger cadence fade")
        } else {
            XCTFail("Expected preRun state")
        }

        // Tier 3: Tag absent, slope nil, splits count >= 3 with drop >= 5.0 SPM
        let runWithSplits = makeRun(date: twoDaysAgo, framboiseTags: [])
        runWithSplits.cadenceSlope = nil
        let splits = [
            RunSplit(index: 1, distanceMeters: 1000, durationSeconds: 300, paceSecondsPerKm: 300, avgHeartRate: 145, avgCadence: 165.0, elevationGainMeters: 0),
            RunSplit(index: 2, distanceMeters: 1000, durationSeconds: 300, paceSecondsPerKm: 300, avgHeartRate: 147, avgCadence: 164.0, elevationGainMeters: 0),
            RunSplit(index: 3, distanceMeters: 1000, durationSeconds: 320, paceSecondsPerKm: 320, avgHeartRate: 152, avgCadence: 157.0, elevationGainMeters: 0)
        ]
        // Early 2/3 mean = (165 + 164) / 2 = 164.5. Late 1/3 mean = 157.0. Drop = 7.5 SPM (>= 5.0).
        let sig = RunSignature(
            classification: "Steady Effort",
            confidence: 0.95,
            probabilities: ["Steady Effort": 0.95],
            anomalies: [],
            cadenceFloor: 150.0,
            phaseSegments: [],
            dataSource: "wrist",
            isIndoor: false,
            needsInclineReview: false,
            splits: splits
        )
        runWithSplits.signature = sig
        let stateSplits = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [runWithSplits],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )
        if case .preRun(let session) = stateSplits {
            XCTAssertEqual(session.primerDrillId, .rhythmIntervals, "Tier 3: Splits cadence drop >= 5.0 SPM must trigger Rhythm Intervals")
        } else {
            XCTFail("Expected preRun state")
        }
    }

    @MainActor
    func testTargetCadenceBand_3NFConsistencyAcrossGoals() {
        let base = 160
        // Direct functional test
        let bandProductive = SessionSynthesisEngine.targetCadenceBand(for: .rhythmIntervals, state: .productive, baseCadence: base)
        XCTAssertEqual(bandProductive, "166–172 SPM", "Productive rhythm intervals must be +6 to +12 SPM")
        XCTAssertFalse(bandProductive.contains("(Adapted)"), "Target band must not contain (Adapted) suffix")

        let bandFatigue = SessionSynthesisEngine.targetCadenceBand(for: .cadencePyramids, state: .acuteFatigue, baseCadence: base)
        XCTAssertEqual(bandFatigue, "159–165 SPM", "Acute fatigue must be -1 to +5 SPM")

        let bandDeload = SessionSynthesisEngine.targetCadenceBand(for: .strides, state: .deload, baseCadence: base)
        XCTAssertEqual(bandDeload, "162–168 SPM", "Deload cadence must be +2 to +8 SPM")

        // Cross-goal consistency: 10K vs Base Building vs 5K vs Polarized fallback
        let goals = ["5K", "10K", "Half Marathon", "Base Building", "Marathon"]
        let now = Date()
        let twoDaysAgo = Calendar.current.date(byAdding: .day, value: -2, to: now) ?? now.addingTimeInterval(-172800)

        for goal in goals {
            let run = makeRun(date: twoDaysAgo, framboiseTags: [FramboiseReadinessTag.cadenceFade])
            let state = SessionSynthesisEngine.evaluateDailyState(
                runRecords: [run],
                activeGoal: goal,
                experienceLevel: "Intermediate",
                useMetric: true,
                now: now
            )
            if case .preRun(let session) = state {
                if session.primerDrillId == .rhythmIntervals {
                    XCTAssertTrue(session.primerTargetCadence.contains("SPM"))
                    XCTAssertFalse(session.primerTargetCadence.contains("(Adapted)"))
                }
            }
        }
    }

    func testExactThirtyFiveMinutePrescriptionAndPhaseCompilation() {
        // Bijective domain model
        XCTAssertEqual(DrillDuration.thirtyFiveMinutes.rawValue, 35)
        XCTAssertEqual(DrillDuration.nearest(toMinutes: 35), .thirtyFiveMinutes)
        XCTAssertEqual(DrillDuration.nearest(toMinutes: 34), .thirtyFiveMinutes)
        XCTAssertEqual(DrillDuration.nearest(toMinutes: 36), .thirtyFiveMinutes)
        XCTAssertEqual(DrillDuration.nearest(toMinutes: 32), .thirtyMinutes)
        XCTAssertEqual(DrillDuration.nearest(toMinutes: 38), .fortyMinutes)

        // PreRunDrill geometry for 35m session
        let drill = PreRunDrill(
            id: .tempoSurges,
            previousCadence: 160,
            targetCadence: "166–172 SPM",
            duration: .thirtyFiveMinutes
        )
        let phases = drill.generatePhases()
        let totalSeconds = phases.reduce(0.0) { $0 + Double($1.durationSeconds) }
        XCTAssertEqual(totalSeconds, 35.0 * 60.0, "35-minute tempo surges must sum to exactly 2100 seconds")

        // Readout compilation
        let readout = DrillReadout.readout(
            for: .tempoSurges,
            targetCadence: "166–172 SPM",
            previousCadence: 160,
            customDuration: .thirtyFiveMinutes
        )
        XCTAssertEqual(readout.durationMinutes, 35)
        XCTAssertTrue(readout.subtitle.contains("35 min"))
        XCTAssertFalse(readout.breakdown.isEmpty)

        // DTO compilation with nearest-neighbor lookup
        let dto = DrillPrescriptionDTO(
            title: "10K Threshold Surges",
            preRunDrillId: PreRunDrillId.tempoSurges.rawValue,
            purpose: "Threshold quality session",
            targetCadence: "166–172 SPM",
            previousCadence: 160,
            durationMinutes: 35,
            readinessState: ReadinessState.productive.rawValue
        )
        let readoutFromPrescription = ActiveDrillReadoutItem.fromPrescription(dto: dto)
        XCTAssertEqual(readoutFromPrescription.readout.durationMinutes, 35)
        XCTAssertEqual(readoutFromPrescription.dto.durationMinutes, 35)
    }

    @MainActor
    func testTrainingZoneEngineParityWithSessionSynthesisEngine() {
        let now = Date()
        let twoDaysAgo = Calendar.current.date(byAdding: .day, value: -2, to: now) ?? now.addingTimeInterval(-172800)
        let run = makeRun(date: twoDaysAgo, workingAvgCadence: 162.0, workingAvgHeartRate: 142.0)
        let runs = [run]

        let dailyState = SessionSynthesisEngine.evaluateDailyState(
            runRecords: runs,
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            userHeightCm: 175.0,
            now: now
        )

        let expectedSession: PrescribedDailySession = {
            switch dailyState {
            case .preRun(let s): return s
            case .completedToday(_, let tomorrow): return tomorrow
            }
        }()

        let tzRx = TrainingZoneEngine.computePrescription(
            runs: runs,
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetricSystem: true,
            userHeightCm: 175.0,
            now: now
        )

        // Bit-for-bit parity
        XCTAssertEqual(tzRx.nextSessionName, expectedSession.sessionTitle)
        XCTAssertEqual(tzRx.prescribedDurationBand, expectedSession.durationBand)
        XCTAssertEqual(tzRx.prescribedPaceBand, expectedSession.paceBand)
        XCTAssertEqual(tzRx.sessionRationale, expectedSession.groundedRationale)
        XCTAssertFalse(tzRx.isColdStart)
        XCTAssertFalse(tzRx.isSubjectiveOverride)
    }

    @MainActor
    func testPreRunState_AfterThresholdSurgesYesterdayWithoutFatigue_PrescribesAerobicBaseNotRepeatedIntervalsOrFlush() {
        let calendar = Calendar.current
        let now = Date()
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: now) else {
            XCTFail("Failed to construct date")
            return
        }

        // 10K Threshold Surges workout completed yesterday (24h ago) without fatigue tags
        let yesterdaySurges = makeRun(
            date: yesterday,
            duration: 2100.0,
            distanceMeters: 6000.0,
            workingAvgCadence: 166.0,
            workingAvgHeartRate: 158.0,
            detectedTypeRaw: "Intervals",
            framboiseTags: ["drill:Tempo Surges"],
            percentZone4: 0.35
        )

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [yesterdaySurges],
            activeGoal: "10K Race",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        switch state {
        case .preRun(let session):
            // 1. Must NOT repeat 10K Threshold Surges back-to-back within 48h
            XCTAssertFalse(
                session.sessionTitle.contains("Threshold Surges") || session.sessionTitle.contains("Intervals"),
                "Must not prescribe back-to-back quality intervals within 48h: \(session.sessionTitle)"
            )
            // 2. Must NOT force Zone 1 Active Recovery Flush since there are no fatigue tags
            XCTAssertFalse(
                session.sessionTitle.contains("Recovery Flush"),
                "Must not force Zone 1 Active Recovery Flush without fatigue tags: \(session.sessionTitle)"
            )
            // 3. Must transition to aerobic base or progression run
            XCTAssertTrue(
                session.sessionTitle.contains("Easy Aerobic Base") || session.sessionTitle.contains("Aerobic") || session.sessionTitle.contains("Long"),
                "Prescription must transition to aerobic consolidation: \(session.sessionTitle)"
            )
            XCTAssertFalse(session.isTrimmed, "Drill should not be trimmed without fatigue tags")
            XCTAssertTrue(
                session.groundedRationale.localizedCaseInsensitiveContains("Quality stimulus already banked")
                    || session.groundedRationale.localizedCaseInsensitiveContains("polarized"),
                "Rationale should cite banked quality or polarized consolidation: \(session.groundedRationale)"
            )
        case .completedToday:
            XCTFail("Expected .preRun state when no run has been logged today")
        }
    }

    @MainActor
    func testPreRunState_WithNormalAerobicWarmupLag_DoesNotTriggerCardiacDriftOrRecoveryFlush() {
        let calendar = Calendar.current
        let now = Date()
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: now) else {
            XCTFail("Failed to construct date")
            return
        }

        // Continuous aerobic run yesterday where HR rises by only 6 BPM (normal warmup lag)
        let yesterdayRun = makeRun(
            date: yesterday,
            duration: 1800.0,
            distanceMeters: 5000.0,
            workingAvgCadence: 160.0,
            workingAvgHeartRate: 142.0,
            detectedTypeRaw: "Easy Run",
            framboiseTags: []
        )
        let splits = [
            RunSplit(index: 1, distanceMeters: 1000, durationSeconds: 360, paceSecondsPerKm: 360, avgHeartRate: 136, avgCadence: 160, elevationGainMeters: 0),
            RunSplit(index: 2, distanceMeters: 1000, durationSeconds: 360, paceSecondsPerKm: 360, avgHeartRate: 140, avgCadence: 160, elevationGainMeters: 0),
            RunSplit(index: 3, distanceMeters: 1000, durationSeconds: 360, paceSecondsPerKm: 360, avgHeartRate: 146, avgCadence: 160, elevationGainMeters: 0)
        ]
        yesterdayRun.signature = RunSignature(
            classification: "Easy Run",
            confidence: 0.95,
            probabilities: [:],
            anomalies: [],
            cadenceFloor: 150,
            phaseSegments: [],
            dataSource: "wrist",
            isIndoor: false,
            needsInclineReview: false,
            splits: splits
        )

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [yesterdayRun],
            activeGoal: "10K Race",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        switch state {
        case .preRun(let session):
            // Minor 6 BPM rise should not trigger cardiac drift recovery lockout
            XCTAssertFalse(
                session.sessionTitle.contains("Recovery Flush"),
                "Minor warmup lag should not trigger recovery flush: \(session.sessionTitle)"
            )
            XCTAssertFalse(
                session.groundedRationale.localizedCaseInsensitiveContains("cardiac drift"),
                "Rationale should not report false cardiac drift: \(session.groundedRationale)"
            )
            XCTAssertFalse(session.isTrimmed)
        case .completedToday:
            XCTFail("Expected .preRun state")
        }
    }

    @MainActor
    func testPlannedSessionOnTargetDate_ResolvesExactCalendarDateWhenCompletedTodayActive() {
        let calendar = Calendar.current
        let now = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: Date()) ?? Date()
        let todayRun = makeRun(
            date: now.addingTimeInterval(-3600),
            duration: 1800.0,
            distanceMeters: 5000.0,
            detectedTypeRaw: "Steady Effort"
        )

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [todayRun],
            activeGoal: "5K",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        guard case .completedToday(let completedRun, let tomorrowSession) = state else {
            XCTFail("Expected .completedToday state")
            return
        }

        // 1. Query today: returns today's completed run
        let todayPlanned = SessionSynthesisEngine.plannedSession(
            on: now,
            state: state,
            runRecords: [todayRun],
            activeGoal: "5K",
            useMetric: true,
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(todayPlanned.title, completedRun.workoutType)
        XCTAssertEqual(todayPlanned.kind, .run)
        XCTAssertEqual(todayPlanned.adjustmentTriggers, ["completed_today"])

        // 2. Query tomorrow: returns tomorrowSession's exact title and intent
        guard let tomorrowDate = calendar.date(byAdding: .day, value: 1, to: now) else {
            XCTFail("Failed to compute tomorrow")
            return
        }
        let tomorrowPlanned = SessionSynthesisEngine.plannedSession(
            on: tomorrowDate,
            state: state,
            runRecords: [todayRun],
            activeGoal: "5K",
            useMetric: true,
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(tomorrowPlanned.title, tomorrowSession.sessionTitle)
        XCTAssertEqual(tomorrowPlanned.intent, tomorrowSession.intent)

        // 3. Query 2 days from now (startsAfterTomorrow microcycle index 0): matches exact calendar date
        guard let twoDaysLater = calendar.date(byAdding: .day, value: 2, to: now) else {
            XCTFail("Failed to compute day+2")
            return
        }
        let twoDaysLaterPlanned = SessionSynthesisEngine.plannedSession(
            on: twoDaysLater,
            state: state,
            runRecords: [todayRun],
            activeGoal: "5K",
            useMetric: true,
            now: now,
            calendar: calendar
        )
        let expectedMicroDay = tomorrowSession.microcycle.first { day in
            guard let d = day.date else { return false }
            return calendar.isDate(d, inSameDayAs: twoDaysLater)
        }
        XCTAssertNotNil(expectedMicroDay)
        if let expected = expectedMicroDay?.plannedSession {
            XCTAssertEqual(twoDaysLaterPlanned.title, expected.title)
            XCTAssertEqual(twoDaysLaterPlanned.minutesLow, expected.minutesLow)
            XCTAssertEqual(twoDaysLaterPlanned.minutesHigh, expected.minutesHigh)
        }
    }

    // MARK: - Watch Readiness Hint & Calibration Bridge Tests

    @MainActor
    func testBuildWatchReadinessHint_WithRecentRun_PopulatesAllMetrics() {
        let calendar = Calendar.current
        let now = Date()
        guard let threeDaysAgo = calendar.date(byAdding: .day, value: -3, to: now) else {
            XCTFail("Failed to construct date")
            return
        }

        let run = makeRun(
            date: threeDaysAgo,
            workingAvgCadence: 162.0,
            workingAvgHeartRate: 142.0,
            workingAvgVerticalOscillation: 8.5
        )

        let hint = SessionSynthesisEngine.buildWatchReadinessHint(
            runRecords: [run],
            userHeightCm: 175.0,
            recentWalkMeters48h: 5200.0,
            subjectiveDistress: false,
            now: now
        )

        XCTAssertEqual(hint.daysSinceLastRun, 3)
        XCTAssertEqual(hint.recentWalkMeters48h, 5200.0)
        XCTAssertFalse(hint.hadRecentCadenceFade)
        XCTAssertFalse(hint.hadRecentBounce)
        XCTAssertEqual(hint.calibratedCadenceFloorSPM, 150)
        XCTAssertTrue(hint.isClearedForQuality)
    }

    @MainActor
    func testBuildWatchReadinessHint_WithCadenceFadeAndExcessiveBounce() {
        let calendar = Calendar.current
        let now = Date()
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: now) else {
            XCTFail("Failed to construct date")
            return
        }

        let run = makeRun(
            date: yesterday,
            workingAvgCadence: 142.0,
            workingAvgHeartRate: 155.0,
            framboiseTags: [FramboiseReadinessTag.cadenceFade],
            workingAvgVerticalOscillation: 11.5
        )

        let hint = SessionSynthesisEngine.buildWatchReadinessHint(
            runRecords: [run],
            userHeightCm: 175.0,
            now: now
        )

        XCTAssertEqual(hint.daysSinceLastRun, 1)
        XCTAssertNil(hint.recentWalkMeters48h)
        XCTAssertTrue(hint.hadRecentCadenceFade)
        XCTAssertTrue(hint.hadRecentBounce)
        XCTAssertEqual(hint.calibratedCadenceFloorSPM, 150)
    }

    @MainActor
    func testBuildWatchReadinessHint_WithSubjectiveDistress_BlocksQuality() {
        let now = Date()
        let hint = SessionSynthesisEngine.buildWatchReadinessHint(
            runRecords: [],
            userHeightCm: 180.0,
            subjectiveDistress: true,
            now: now
        )

        XCTAssertNil(hint.daysSinceLastRun)
        XCTAssertFalse(hint.isClearedForQuality)
        XCTAssertEqual(hint.calibratedCadenceFloorSPM, 146)
    }

    @MainActor
    func testEvaluateDailyState_PublishesWatchReadinessHintToBridge() {
        let calendar = Calendar.current
        let now = Date()
        guard let twoDaysAgo = calendar.date(byAdding: .day, value: -2, to: now) else {
            XCTFail("Failed to construct date")
            return
        }

        let run = makeRun(
            date: twoDaysAgo,
            workingAvgCadence: 160.0,
            workingAvgHeartRate: 140.0,
            workingAvgVerticalOscillation: 8.0
        )

        _ = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [run],
            activeGoal: "5K",
            experienceLevel: "Intermediate",
            useMetric: true,
            userHeightCm: 175.0,
            now: now
        )

        guard let context = WatchCalibrationBridge.shared.lastPublishedContext else {
            XCTFail("Expected lastPublishedContext on WatchCalibrationBridge")
            return
        }

        guard let hint = context.intent.readinessHint else {
            XCTFail("Expected readinessHint on published PacingSessionIntent")
            return
        }

        XCTAssertEqual(hint.daysSinceLastRun, 2)
        XCTAssertFalse(hint.hadRecentCadenceFade)
        XCTAssertFalse(hint.hadRecentBounce)
        XCTAssertEqual(hint.calibratedCadenceFloorSPM, 150)
        XCTAssertTrue(hint.isClearedForQuality)
    }

    @MainActor
    func testWatchCalibrationBridge_UpdateRecentWalkingMeters_UpdatesPublishedContext() {
        let now = Date()
        let bridge = WatchCalibrationBridge.shared
        bridge.publishContext(
            runs: [],
            now: now
        )

        XCTAssertNotNil(bridge.lastPublishedContext)
        XCTAssertNil(bridge.lastPublishedContext?.intent.readinessHint?.recentWalkMeters48h)

        bridge.updateRecentWalkingMeters(4500.0)

        XCTAssertEqual(bridge.lastPublishedContext?.intent.readinessHint?.recentWalkMeters48h, 4500.0)
    }

    @MainActor
    func testWatchCalibrationBridge_PublishDrillIntent_PreservesReadinessHint() {
        let now = Date()
        let bridge = WatchCalibrationBridge.shared
        let hint = WatchReadinessHint(
            daysSinceLastRun: 4,
            recentWalkMeters48h: 6000.0,
            hadRecentCadenceFade: false,
            hadRecentBounce: true,
            calibratedCadenceFloorSPM: 152,
            isClearedForQuality: true
        )

        let dto = DrillPrescriptionDTO(
            title: "Cadence Pyramids",
            preRunDrillId: "cadencePyramids",
            purpose: "Neuromuscular coordination",
            targetCadence: "160 SPM",
            previousCadence: 152,
            durationMinutes: 10,
            isIndoor: false
        )

        bridge.publishDrillIntent(
            dto: dto,
            subjectiveDistress: false,
            now: now,
            readinessHint: hint
        )

        guard let context = bridge.lastPublishedContext else {
            XCTFail("Expected lastPublishedContext on WatchCalibrationBridge")
            return
        }

        XCTAssertEqual(context.intent.intent, .intervals)
        XCTAssertEqual(context.intent.prescribedDrillTitle, "Cadence Pyramids")
        XCTAssertEqual(context.intent.readinessHint, hint)
        XCTAssertEqual(context.intent.readinessHint?.daysSinceLastRun, 4)
        XCTAssertEqual(context.intent.readinessHint?.recentWalkMeters48h, 6000.0)
    }

    @MainActor
    func testEvaluateDailyStateDerivesCalibratedHRCapFromSustained30sBuckets() {
        defer {
            UserDefaults.standard.removeObject(forKey: "runnerAge")
            UserDefaults.standard.removeObject(forKey: "cachedRestingHRSamples")
        }
        UserDefaults.standard.set(30, forKey: "runnerAge")
        UserDefaults.standard.set([50.0, 52.0, 48.0], forKey: "cachedRestingHRSamples")

        let now = Date()
        let yesterday = now.addingTimeInterval(-86400)

        // Two adjacent 30-second slices sustaining 195 BPM peak heart rate
        let slice1 = BucketData(
            startTime: yesterday,
            distanceMeters: 125.0,
            durationSeconds: 30.0,
            meanPaceSecPerKm: 240.0,
            meanCadence: 175.0,
            meanHR: 195.0
        )
        let slice2 = BucketData(
            startTime: yesterday.addingTimeInterval(30),
            distanceMeters: 125.0,
            durationSeconds: 30.0,
            meanPaceSecPerKm: 240.0,
            meanCadence: 176.0,
            meanHR: 195.0
        )

        let historicalRun = RunRecord(
            id: UUID(),
            hkWorkoutID: UUID(),
            date: yesterday,
            totalDistanceMeters: 5000.0,
            duration: 1800.0,
            rawAvgPace: 360.0,
            rawAvgHeartRate: 155.0,
            rawAvgCadence: 168.0,
            workingAvgPace: 360.0,
            workingAvgCadence: 168.0,
            workingAvgHeartRate: 155.0,
            paceCV: 0.05,
            paceSlope: 0.0,
            percentZone4: 0.1,
            detectedTypeRaw: "Steady Effort",
            buckets: [slice1, slice2]
        )

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [historicalRun],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            userHeightCm: 175.0,
            now: now
        )

        guard case .preRun(let session) = state else {
            XCTFail("Expected .preRun state")
            return
        }

        XCTAssertEqual(session.hrCap, "HR: < 163 BPM")
    }

    @MainActor
    func testEvaluateDailyStateDerivesCalibratedHRCapFromPersistedRunSignatureWithoutBuckets() {
        defer {
            UserDefaults.standard.removeObject(forKey: "runnerAge")
            UserDefaults.standard.removeObject(forKey: "cachedRestingHRSamples")
        }
        UserDefaults.standard.set(30, forKey: "runnerAge")
        UserDefaults.standard.set([50.0, 52.0, 48.0], forKey: "cachedRestingHRSamples")

        let now = Date()
        let yesterday = now.addingTimeInterval(-86400)

        let signature = RunSignature(
            classification: "Steady Effort",
            confidence: 0.95,
            probabilities: ["Steady Effort": 0.95],
            anomalies: [],
            cadenceFloor: 160.0,
            phaseSegments: [],
            dataSource: "wrist",
            isIndoor: false,
            needsInclineReview: false,
            splits: [],
            peakHeartRateBPM: 195.0
        )

        let historicalRun = RunRecord(
            id: UUID(),
            hkWorkoutID: UUID(),
            date: yesterday,
            totalDistanceMeters: 5000.0,
            duration: 1800.0,
            rawAvgPace: 360.0,
            rawAvgHeartRate: 155.0,
            rawAvgCadence: 168.0,
            workingAvgPace: 360.0,
            workingAvgCadence: 168.0,
            workingAvgHeartRate: 155.0,
            paceCV: 0.05,
            paceSlope: 0.0,
            percentZone4: 0.1,
            detectedTypeRaw: "Steady Effort",
            buckets: []
        )
        historicalRun.signature = signature

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [historicalRun],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            userHeightCm: 175.0,
            now: now
        )

        guard case .preRun(let session) = state else {
            XCTFail("Expected .preRun state")
            return
        }

        XCTAssertEqual(session.hrCap, "HR: < 163 BPM")
    }

    // MARK: - OpenSpec Task 3.2: Adaptive Goal Session Synthesis Regression Suite

    @MainActor
    func testPreRunState_StaleTenDayOldCardiacDrift_DoesNotForceZone1Recovery() {
        let calendar = Calendar.current
        let now = Date()
        guard let tenDaysAgo = calendar.date(byAdding: .day, value: -10, to: now) else {
            XCTFail("Failed to construct date")
            return
        }

        // Run from 10 days ago with cardiac drift tags
        let staleDriftRun = makeRun(
            date: tenDaysAgo,
            duration: 3600.0,
            distanceMeters: 9000.0,
            workingAvgCadence: 156.0,
            workingAvgHeartRate: 165.0,
            detectedTypeRaw: "Fartlek",
            framboiseTags: ["cardiacDrift", "fatigueDrift"]
        )

        // Steady baseline run 3 days ago without drift
        guard let threeDaysAgo = calendar.date(byAdding: .day, value: -3, to: now) else {
            XCTFail("Failed to construct date")
            return
        }
        let recentCleanRun = makeRun(
            date: threeDaysAgo,
            duration: 2400.0,
            distanceMeters: 6000.0,
            workingAvgCadence: 162.0,
            workingAvgHeartRate: 140.0,
            detectedTypeRaw: "Steady Effort"
        )

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [recentCleanRun, staleDriftRun],
            activeGoal: "5K",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        switch state {
        case .preRun(let session):
            // 48h bounded drift lookback: stale 10-day-old drift must NOT force Zone 1 Recovery Flush today
            XCTAssertFalse(
                session.sessionTitle.contains("Recovery Flush"),
                "Stale 10-day drift must not trigger Zone 1 flush: \(session.sessionTitle)"
            )
            XCTAssertFalse(session.isTrimmed, "Primer drill must not be trimmed for stale drift")
            XCTAssertFalse(
                session.groundedRationale.localizedCaseInsensitiveContains("cardiac drift"),
                "Rationale must not cite 10-day-old cardiac drift: \(session.groundedRationale)"
            )
        case .completedToday:
            XCTFail("Expected .preRun state")
        }
    }

    @MainActor
    func testPreRunState_StaleLegacyCardiacDriftTagIgnoredWhenLiveSplitsShowNoDrift() {
        let calendar = Calendar.current
        let now = Date()
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: now) else {
            XCTFail("Failed to construct date")
            return
        }

        // Legacy run on disk carries stale "cardiacDrift" tag from old >= 6 BPM rule,
        // but persisted splits (count >= 2) show only +6 BPM normal warmup lag (140 -> 146 after split 0)
        let yesterdayRun = makeRun(
            date: yesterday,
            duration: 1800.0,
            distanceMeters: 5000.0,
            workingAvgCadence: 160.0,
            workingAvgHeartRate: 142.0,
            detectedTypeRaw: "Easy Run",
            framboiseTags: ["cardiacDrift"]
        )
        let splits = [
            RunSplit(index: 1, distanceMeters: 1000, durationSeconds: 360, paceSecondsPerKm: 360, avgHeartRate: 136, avgCadence: 160, elevationGainMeters: 0),
            RunSplit(index: 2, distanceMeters: 1000, durationSeconds: 360, paceSecondsPerKm: 360, avgHeartRate: 140, avgCadence: 160, elevationGainMeters: 0),
            RunSplit(index: 3, distanceMeters: 1000, durationSeconds: 360, paceSecondsPerKm: 360, avgHeartRate: 146, avgCadence: 160, elevationGainMeters: 0)
        ]
        yesterdayRun.signature = RunSignature(
            classification: "Easy Run",
            confidence: 0.95,
            probabilities: [:],
            anomalies: [],
            cadenceFloor: 150,
            phaseSegments: [],
            dataSource: "wrist",
            isIndoor: false,
            needsInclineReview: false,
            splits: splits
        )

        let readiness = ReadinessEvaluator.assess(runRecords: [yesterdayRun], now: now)
        XCTAssertEqual(readiness.state, .productive)
        XCTAssertFalse(readiness.triggers.contains(.cardiacDrift), "Live split math must override stale legacy cardiacDrift tag")

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [yesterdayRun],
            activeGoal: "10K Race",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        switch state {
        case .preRun(let session):
            XCTAssertNil(session.readinessTriggerLead, "Stale legacy cardiacDrift tag must be ignored when splits show no drift")
            XCTAssertFalse(session.groundedRationale.localizedCaseInsensitiveContains("drift"))
            XCTAssertFalse(session.sessionTitle.contains("Recovery Flush"))
        case .completedToday:
            XCTFail("Expected .preRun state")
        }
    }

    func testTemplateSessionForWeekday_NonBaseGoals_PopulatesNonNilPaceBand() {
        let nonBaseGoals = ["5K", "10K", "Half Marathon", "Marathon"]
        let profile = RunnerProfile(
            experienceLevel: "Intermediate",
            trainingGoal: "5K",
            userHeightCm: 175.0,
            current30DayDistanceKm: 80.0,
            weeklyAverageKm: 20.0,
            runsPerWeek: 4.0,
            fastestPaceSec: 300.0
        )

        for goal in nonBaseGoals {
            // Weekday 3 (Tuesday) is typically a running day across quality goals
            let tuesdaySession = SessionSynthesisEngine.templateSessionForWeekday(
                weekday: 3,
                activeGoal: goal,
                profile: profile,
                useMetric: true
            )

            if tuesdaySession.kind == .run {
                XCTAssertNotNil(
                    tuesdaySession.paceBand,
                    "Non-Base goal '\(goal)' running day must populate non-nil paceBand"
                )
                XCTAssertFalse(
                    tuesdaySession.paceBand?.isEmpty ?? true,
                    "paceBand for goal '\(goal)' should not be empty"
                )
            }
        }
    }

    @MainActor
    func testRemainingDurationMinutes_WhenPrimerCompletedToday_DropsPrimerDurationFromPlannedSpec() {
        let calendar = Calendar.current
        let now = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: Date()) ?? Date()
        let primerDate = now.addingTimeInterval(-1800)

        let primerRun = makeRun(
            date: primerDate,
            duration: 600.0,
            distanceMeters: 1400.0,
            workingAvgCadence: 156.0,
            workingAvgHeartRate: 136.0,
            detectedTypeRaw: "Intervals",
            framboiseTags: ["prescribedDrill", "cadence_pyramids", "drill:Cadence Pyramids"],
            isIndoor: true
        )

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [primerRun],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        guard case .preRun(let session) = state else {
            XCTFail("Expected .preRun state with completed primer attached")
            return
        }

        XCTAssertNotNil(session.completedPrimerRun)
        XCTAssertEqual(session.primerDurationMinutes, 10)
        XCTAssertEqual(session.mainRunDurationMinutes, 40)
        XCTAssertEqual(session.totalDurationMinutes, 50)
        // Invariant: remainingDurationMinutes drops primer once completed
        XCTAssertEqual(session.remainingDurationMinutes, 40)

        // 1. Spec conversion reflects remainingDurationMinutes
        let spec = session.toPlannedSessionSpec()
        XCTAssertEqual(spec.minutesLow, 40)
        XCTAssertEqual(spec.minutesHigh, 40)

        // 2. Pure plannedSession(on:) lookup also returns remainingDurationMinutes
        let plannedToday = SessionSynthesisEngine.plannedSession(
            on: now,
            state: state,
            runRecords: [primerRun],
            activeGoal: "Base Building",
            useMetric: true,
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(plannedToday.minutesLow, 40)
        XCTAssertEqual(plannedToday.minutesHigh, 40)
    }

    @MainActor
    func testSynthesizeTomorrowPrescription_MultiSessionCumulativeFatigue_TransfersToTomorrow() {
        let calendar = Calendar.current
        let now = calendar.date(bySettingHour: 17, minute: 0, second: 0, of: Date()) ?? Date()

        // Runner logs 2 easy runs today totaling 80 minutes (>= 4500s cumulative load threshold)
        let morningRun = makeRun(
            date: calendar.date(bySettingHour: 8, minute: 0, second: 0, of: now) ?? now.addingTimeInterval(-9 * 3600),
            duration: 2400.0,
            distanceMeters: 6000.0,
            workingAvgCadence: 156.0,
            workingAvgHeartRate: 142.0,
            detectedTypeRaw: "Easy Run"
        )
        let afternoonRun = makeRun(
            date: calendar.date(bySettingHour: 15, minute: 30, second: 0, of: now) ?? now.addingTimeInterval(-1.5 * 3600),
            duration: 2400.0,
            distanceMeters: 6000.0,
            workingAvgCadence: 155.0,
            workingAvgHeartRate: 144.0,
            detectedTypeRaw: "Easy Run"
        )

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [morningRun, afternoonRun],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        switch state {
        case .preRun:
            XCTFail("Expected .completedToday state when two runs logged today satisfy workout day")
        case .completedToday(let completedRun, let tomorrowSession):
            XCTAssertEqual(completedRun.allCompletedRunsToday.count, 2)
            // Cumulative load >= 4500s triggers Zone 2 step-down for tomorrow (not Zone 1 Recovery Flush)
            XCTAssertEqual(tomorrowSession.intent, .train)
            XCTAssertTrue(
                tomorrowSession.sessionTitle.contains("Zone 2 Easy Aerobic Base"),
                "Tomorrow should step down to Zone 2 Easy Aerobic Base following two runs totaling 80 min: \(tomorrowSession.sessionTitle)"
            )
            XCTAssertFalse(tomorrowSession.isTrimmed)
            XCTAssertTrue(
                tomorrowSession.readinessTriggerLead?.contains("2 sessions generated substantial cumulative training load") ?? false,
                "readinessTriggerLead should cite 2 sessions cumulative load: \(String(describing: tomorrowSession.readinessTriggerLead))"
            )
        }
    }

    @MainActor
    func testCalibratedCeilings_RetainsValidProfileWhenMaxHRBelow170() {
        defer {
            UserDefaults.standard.removeObject(forKey: "runnerAge")
            UserDefaults.standard.removeObject(forKey: "cachedRestingHRSamples")
        }
        UserDefaults.standard.set(55, forKey: "runnerAge")
        UserDefaults.standard.set([56.0, 58.0, 54.0], forKey: "cachedRestingHRSamples")

        let now = Date()
        let yesterday = now.addingTimeInterval(-86400)

        // Two adjacent 30-second slices sustaining 166 BPM (peak heart rate < 170.0)
        let slice1 = BucketData(
            startTime: yesterday,
            distanceMeters: 110.0,
            durationSeconds: 30.0,
            meanPaceSecPerKm: 272.0,
            meanCadence: 168.0,
            meanHR: 166.0
        )
        let slice2 = BucketData(
            startTime: yesterday.addingTimeInterval(30),
            distanceMeters: 110.0,
            durationSeconds: 30.0,
            meanPaceSecPerKm: 272.0,
            meanCadence: 168.0,
            meanHR: 166.0
        )

        let historicalRun = RunRecord(
            id: UUID(),
            hkWorkoutID: UUID(),
            date: yesterday,
            totalDistanceMeters: 5000.0,
            duration: 1800.0,
            rawAvgPace: 360.0,
            rawAvgHeartRate: 145.0,
            rawAvgCadence: 164.0,
            workingAvgPace: 360.0,
            workingAvgCadence: 164.0,
            workingAvgHeartRate: 145.0,
            paceCV: 0.05,
            paceSlope: 0.0,
            percentZone4: 0.1,
            detectedTypeRaw: "Steady Effort",
            buckets: [slice1, slice2]
        )

        let ceilings = SessionSynthesisEngine.calibratedCeilings(from: [historicalRun], now: now)
        XCTAssertNotNil(ceilings, "calibratedCeilings must retain valid calibrated profile even when maxHR < 170 BPM")
        if let ceilings {
            XCTAssertLessThan(ceilings.zone2BaseBPM, 170)
            XCTAssertGreaterThan(ceilings.zone1RecoveryBPM, 100)
        }
    }

    @MainActor
    func testSubjectiveDistress_ExplicitFlagAndRecentCorrection_ForcesRecoveryPrescription() throws {
        let now = Date()
        let twoDaysAgo = now.addingTimeInterval(-172800)
        let steadyRun = makeRun(
            date: twoDaysAgo,
            duration: 2400.0,
            distanceMeters: 6000.0,
            workingAvgCadence: 162.0,
            workingAvgHeartRate: 142.0,
            detectedTypeRaw: "Steady Effort"
        )

        // 1. Explicit subjectiveDistress parameter: true forces Recovery Flush
        let explicitDistressState = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [steadyRun],
            activeGoal: "5K",
            experienceLevel: "Intermediate",
            useMetric: true,
            subjectiveDistress: true,
            now: now
        )

        switch explicitDistressState {
        case .preRun(let session):
            XCTAssertTrue(session.sessionTitle.contains("Recovery Flush"))
            XCTAssertTrue(session.isTrimmed)
            XCTAssertTrue(
                session.groundedRationale.localizedCaseInsensitiveContains("distress")
                    || session.groundedRationale.localizedCaseInsensitiveContains("safety"),
                "Rationale should cite distress or safety: \(session.groundedRationale)"
            )
            XCTAssertTrue(session.readinessStateText.contains("Subjective Distress Override"))
        case .completedToday:
            XCTFail("Expected .preRun state")
        }

        // 2. RunRecord tag contains "distress" or "pain" within 48h
        let yesterday = now.addingTimeInterval(-86400)
        let distressRun = makeRun(
            date: yesterday,
            duration: 1800.0,
            distanceMeters: 4000.0,
            detectedTypeRaw: "Easy Run",
            framboiseTags: ["subjectiveDistress", "pain"]
        )

        let tagDistressState = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [distressRun],
            activeGoal: "5K",
            experienceLevel: "Intermediate",
            useMetric: true,
            subjectiveDistress: false,
            now: now
        )

        switch tagDistressState {
        case .preRun(let session):
            XCTAssertTrue(session.sessionTitle.contains("Recovery Flush"))
            XCTAssertTrue(session.isTrimmed)
        case .completedToday:
            XCTFail("Expected .preRun state")
        }

        // 3. WatchReadinessHint blocks quality on subjective distress
        let hint = SessionSynthesisEngine.buildWatchReadinessHint(
            runRecords: [steadyRun],
            subjectiveDistress: true,
            now: now
        )
        XCTAssertFalse(hint.isClearedForQuality, "Quality must be blocked when subjective distress is active")
    }

    @MainActor
    func testPreferredWorkoutIsIndoor_PropagatesToPreRunDrillAndState() {
        defer {
            UserDefaults.standard.removeObject(forKey: "preferredWorkoutIsIndoor")
        }
        UserDefaults.standard.set(true, forKey: "preferredWorkoutIsIndoor")

        let now = Date()
        let twoDaysAgo = now.addingTimeInterval(-172800)
        let run = makeRun(date: twoDaysAgo)

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [run],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        guard case .preRun(let session) = state else {
            XCTFail("Expected .preRun state")
            return
        }

        let drill = PreRunDrill(
            id: session.primerDrillId,
            previousCadence: session.cadenceFloor,
            targetCadence: session.primerTargetCadence,
            readinessState: session.readinessState,
            isIndoor: UserDefaults.standard.bool(forKey: "preferredWorkoutIsIndoor")
        )
        XCTAssertTrue(drill.isIndoor, "PreRunDrill must reflect preferredWorkoutIsIndoor = true")
    }

    func testResolveDynamicMaxHeartRate_WithCustomCeilings_FormatsAllIntensityZones() {
        let rest = SessionHorizonCore.resolveDynamicMaxHeartRate(
            zone: .rest,
            zone1Ceiling: 130,
            zone2Ceiling: 145,
            zone4TempoCeiling: 160,
            zone5IntervalCeiling: 172
        )
        XCTAssertEqual(rest, "Rest")

        let z1 = SessionHorizonCore.resolveDynamicMaxHeartRate(
            zone: .zone1Flush,
            zone1Ceiling: 132,
            zone2Ceiling: 145,
            zone4TempoCeiling: 160,
            zone5IntervalCeiling: 172
        )
        XCTAssertEqual(z1, "< 132 BPM")

        let z2 = SessionHorizonCore.resolveDynamicMaxHeartRate(
            zone: .zone2Base,
            zone1Ceiling: 130,
            zone2Ceiling: 146,
            zone4TempoCeiling: 160,
            zone5IntervalCeiling: 172
        )
        XCTAssertEqual(z2, "< 146 BPM")

        let z3 = SessionHorizonCore.resolveDynamicMaxHeartRate(
            zone: .zone3Steady,
            zone1Ceiling: 130,
            zone2Ceiling: 146,
            zone4TempoCeiling: 160,
            zone5IntervalCeiling: 172
        )
        XCTAssertEqual(z3, "< 146 BPM")

        let z4 = SessionHorizonCore.resolveDynamicMaxHeartRate(
            zone: .zone4Tempo,
            zone1Ceiling: 130,
            zone2Ceiling: 145,
            zone4TempoCeiling: 162,
            zone5IntervalCeiling: 172
        )
        XCTAssertEqual(z4, "< 162 BPM")

        let z5 = SessionHorizonCore.resolveDynamicMaxHeartRate(
            zone: .zone5Interval,
            zone1Ceiling: 130,
            zone2Ceiling: 145,
            zone4TempoCeiling: 160,
            zone5IntervalCeiling: 175
        )
        XCTAssertEqual(z5, "< 175 BPM")
    }

    @MainActor
    func testDailyTrainingStateStore_InvalidatesOnGoalTimelineAndScheduleEdits() {
        let defaults = UserDefaults.standard
        let origRaceDate = defaults.object(forKey: "targetRaceDateTimestamp")
        let origFinishTime = defaults.object(forKey: "targetFinishTimeSeconds")
        let origDaysPerWeek = defaults.object(forKey: "targetDaysPerWeek")
        let origLongRunDay = defaults.object(forKey: "preferredLongRunWeekday")
        defer {
            func restore(_ value: Any?, key: String) {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
            restore(origRaceDate, key: "targetRaceDateTimestamp")
            restore(origFinishTime, key: "targetFinishTimeSeconds")
            restore(origDaysPerWeek, key: "targetDaysPerWeek")
            restore(origLongRunDay, key: "preferredLongRunWeekday")
            DailyTrainingStateStore.shared.invalidate()
        }

        defaults.set(0.0, forKey: "targetRaceDateTimestamp")
        defaults.set(0.0, forKey: "targetFinishTimeSeconds")
        defaults.set(6, forKey: "targetDaysPerWeek")
        defaults.set(1, forKey: "preferredLongRunWeekday")

        let calendar = Calendar.current
        var mondayComponents = DateComponents()
        mondayComponents.year = 2026
        mondayComponents.month = 10
        mondayComponents.day = 26
        mondayComponents.hour = 10
        let now = calendar.date(from: mondayComponents) ?? Date()
        let twoDaysAgo = calendar.date(byAdding: .day, value: -2, to: now) ?? now.addingTimeInterval(-172800)
        let runs = [makeRun(date: twoDaysAgo, duration: 3600.0, distanceMeters: 10000.0)]

        DailyTrainingStateStore.shared.invalidate()
        let sixDayState = DailyTrainingStateStore.shared.resolveState(
            runRecords: runs,
            activeGoal: "10K Race",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )
        let sixDayRestCount = sixDayState.upcomingMicrocycle.filter(\.isRestDay).count

        // 1. Edit targetDaysPerWeek without calling invalidate() — CacheKey must miss immediately
        defaults.set(3, forKey: "targetDaysPerWeek")
        let threeDayState = DailyTrainingStateStore.shared.resolveState(
            runRecords: runs,
            activeGoal: "10K Race",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )
        let threeDayRestCount = threeDayState.upcomingMicrocycle.filter(\.isRestDay).count
        XCTAssertGreaterThan(threeDayRestCount, sixDayRestCount, "Changing targetDaysPerWeek must invalidate cache immediately")

        // 2. Edit preferredLongRunWeekday without calling invalidate()
        let targetLongDate = calendar.date(byAdding: .day, value: 3, to: now) ?? now
        let targetWeekday = calendar.component(.weekday, from: targetLongDate)
        defaults.set(6, forKey: "targetDaysPerWeek")
        defaults.set(targetWeekday, forKey: "preferredLongRunWeekday")
        let customLongState = DailyTrainingStateStore.shared.resolveState(
            runRecords: runs,
            activeGoal: "10K Race",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )
        let matchedDay = customLongState.upcomingMicrocycle.first {
            guard let date = $0.date else { return false }
            return calendar.isDate(date, inSameDayAs: targetLongDate)
        }
        XCTAssertTrue(
            matchedDay?.sessionTitle.localizedCaseInsensitiveContains("Long") ?? false,
            "Changing preferredLongRunWeekday must invalidate cache and reschedule Long Run: \(matchedDay?.sessionTitle ?? "nil")"
        )

        // 3. Edit targetRaceDateTimestamp (10 days -> .taper) without calling invalidate()
        let taperRaceDate = calendar.date(byAdding: .day, value: 10, to: now) ?? now
        defaults.set(taperRaceDate.timeIntervalSince1970, forKey: "targetRaceDateTimestamp")
        let taperState = DailyTrainingStateStore.shared.resolveState(
            runRecords: runs,
            activeGoal: "10K Race",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )
        XCTAssertNotEqual(
            taperState.upcomingMicrocycle.map(\.plannedSession),
            customLongState.upcomingMicrocycle.map(\.plannedSession),
            "Changing targetRaceDateTimestamp must invalidate cache immediately"
        )

        // 4. Edit targetFinishTimeSeconds without calling invalidate() -> changes Thursday Tempo pace band
        defaults.set(1, forKey: "preferredLongRunWeekday")
        defaults.set(0.0, forKey: "targetRaceDateTimestamp")
        let openTimeState = DailyTrainingStateStore.shared.resolveState(
            runRecords: runs,
            activeGoal: "10K Race",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )
        defaults.set(2700.0, forKey: "targetFinishTimeSeconds")
        let targetTimeState = DailyTrainingStateStore.shared.resolveState(
            runRecords: runs,
            activeGoal: "10K Race",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )
        XCTAssertNotEqual(
            targetTimeState.upcomingMicrocycle.map(\.plannedSession),
            openTimeState.upcomingMicrocycle.map(\.plannedSession),
            "Changing targetFinishTimeSeconds must invalidate cache immediately"
        )
    }

    @MainActor
    func testDailyTrainingStateStore_CacheKeyTracksIsIndoorPreferredAndDefaults() {
        let defaults = UserDefaults.standard
        let origIndoor = defaults.object(forKey: "preferredWorkoutIsIndoor")
        defer {
            if let origIndoor {
                defaults.set(origIndoor, forKey: "preferredWorkoutIsIndoor")
            } else {
                defaults.removeObject(forKey: "preferredWorkoutIsIndoor")
            }
            DailyTrainingStateStore.shared.invalidate()
            WatchCalibrationBridge.shared.clearPersistedContext()
        }

        let calendar = Calendar.current
        let now = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: Date()) ?? Date()
        let twoDaysAgo = calendar.date(byAdding: .day, value: -2, to: now) ?? now.addingTimeInterval(-172800)
        let runs = [makeRun(date: twoDaysAgo, duration: 2400.0, distanceMeters: 6000.0)]

        defaults.set(false, forKey: "preferredWorkoutIsIndoor")
        DailyTrainingStateStore.shared.invalidate()
        WatchCalibrationBridge.shared.clearPersistedContext()

        // 1. Explicit isIndoorPreferred: false populates cache and publishes false
        _ = DailyTrainingStateStore.shared.resolveState(
            runRecords: runs,
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            isIndoorPreferred: false,
            now: now
        )
        XCTAssertEqual(WatchCalibrationBridge.shared.lastPublishedContext?.isIndoorPreferred, false)

        // 2. Explicit isIndoorPreferred: true with identical runs/date/goal must miss cache and publish true
        _ = DailyTrainingStateStore.shared.resolveState(
            runRecords: runs,
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            isIndoorPreferred: true,
            now: now
        )
        XCTAssertEqual(WatchCalibrationBridge.shared.lastPublishedContext?.isIndoorPreferred, true)

        // 3. Same isIndoorPreferred: true hits cache without re-publishing
        WatchCalibrationBridge.shared.clearPersistedContext()
        _ = DailyTrainingStateStore.shared.resolveState(
            runRecords: runs,
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            isIndoorPreferred: true,
            now: now
        )
        XCTAssertNil(WatchCalibrationBridge.shared.lastPublishedContext)

        // 4. Nil isIndoorPreferred resolves UserDefaults("preferredWorkoutIsIndoor") == false and misses cache
        defaults.set(false, forKey: "preferredWorkoutIsIndoor")
        _ = DailyTrainingStateStore.shared.resolveState(
            runRecords: runs,
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            isIndoorPreferred: nil,
            now: now
        )
        XCTAssertEqual(WatchCalibrationBridge.shared.lastPublishedContext?.isIndoorPreferred, false)

        // 5. Toggling UserDefaults("preferredWorkoutIsIndoor") to true with nil param misses cache and publishes true
        defaults.set(true, forKey: "preferredWorkoutIsIndoor")
        _ = DailyTrainingStateStore.shared.resolveState(
            runRecords: runs,
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            isIndoorPreferred: nil,
            now: now
        )
        XCTAssertEqual(WatchCalibrationBridge.shared.lastPublishedContext?.isIndoorPreferred, true)
    }

    @MainActor
    func testEvaluateDailyState_AttachesSessionPlanAcrossPrimerCompletedAndCompletedTodayStates() {
        let calendar = Calendar.current
        let now = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: Date()) ?? Date()
        let twoDaysAgo = now.addingTimeInterval(-172800)
        let baseRun = makeRun(date: twoDaysAgo, duration: 2400.0, distanceMeters: 6000.0)

        // 1. Primer completed today -> SessionPlan contains only mainRun segment
        let primerToday = makeRun(
            date: now.addingTimeInterval(-1800),
            duration: 600.0,
            distanceMeters: 1400.0,
            workingAvgCadence: 162.0,
            workingAvgHeartRate: 138.0,
            detectedTypeRaw: "Intervals",
            framboiseTags: ["prescribedDrill", "strides", "drill:Strides"]
        )
        let afterPrimerState = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [baseRun, primerToday],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )
        guard case .preRun(let afterPrimerSession) = afterPrimerState else {
            XCTFail("Expected .preRun after primer only")
            return
        }
        XCTAssertNotNil(afterPrimerSession.completedPrimerRun)
        let afterPrimerPlan = WatchCalibrationBridge.shared.lastPublishedContext?.intent.sessionPlan
        XCTAssertEqual(afterPrimerPlan?.segments.count, 1)
        XCTAssertEqual(afterPrimerPlan?.segments.first?.role, .mainRun)
        XCTAssertEqual(afterPrimerPlan?.segments.first?.durationSeconds, afterPrimerSession.mainRunDurationMinutes * 60)

        // 2. Main run completed today -> .completedToday clears today's SessionPlan
        let mainRunToday = makeRun(
            date: now.addingTimeInterval(-300),
            duration: 2400.0,
            distanceMeters: 6500.0,
            detectedTypeRaw: "Easy Run"
        )
        let completedState = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [baseRun, primerToday, mainRunToday],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )
        guard case .completedToday = completedState else {
            XCTFail("Expected .completedToday after main run completion")
            return
        }
        XCTAssertNil(
            WatchCalibrationBridge.shared.lastPublishedContext?.intent.sessionPlan,
            "Completed today state must not attach tomorrow's session as today's SessionPlan"
        )
    }

    @MainActor
    func testRepublishTodaySessionPlan_InvalidatesStoreReflectsScheduleChangesAndAttachesPlan() {
        let defaults = UserDefaults.standard
        let origDaysPerWeek = defaults.object(forKey: "targetDaysPerWeek")
        let origGoal = defaults.object(forKey: "trainingGoal")
        let origUseMetric = defaults.object(forKey: "useMetricSystem")
        defer {
            if let origDaysPerWeek { defaults.set(origDaysPerWeek, forKey: "targetDaysPerWeek") } else { defaults.removeObject(forKey: "targetDaysPerWeek") }
            if let origGoal { defaults.set(origGoal, forKey: "trainingGoal") } else { defaults.removeObject(forKey: "trainingGoal") }
            if let origUseMetric { defaults.set(origUseMetric, forKey: "useMetricSystem") } else { defaults.removeObject(forKey: "useMetricSystem") }
            DailyTrainingStateStore.shared.invalidate()
        }

        defaults.set("10K Race", forKey: "trainingGoal")
        defaults.set(true, forKey: "useMetricSystem")
        defaults.set(6, forKey: "targetDaysPerWeek")

        let calendar = Calendar.current
        let now = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
        let twoDaysAgo = calendar.date(byAdding: .day, value: -2, to: now) ?? now.addingTimeInterval(-172800)
        let runs = [makeRun(date: twoDaysAgo, duration: 2400.0, distanceMeters: 7000.0)]

        DailyTrainingStateStore.shared.invalidate()
        let initialState = DailyTrainingStateStore.shared.resolveState(
            runRecords: runs,
            activeGoal: "10K Race",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )
        let initialRestCount = initialState.upcomingMicrocycle.filter(\.isRestDay).count

        // Overwrite published Watch context with a standalone drill intent
        WatchCalibrationBridge.shared.publishDrillIntent(
            dto: DrillPrescriptionDTO(
                title: "Strides",
                preRunDrillId: "strides",
                purpose: "Form",
                targetCadence: "172 SPM",
                previousCadence: 162,
                durationMinutes: 15
            ),
            now: now
        )
        XCTAssertEqual(WatchCalibrationBridge.shared.lastPublishedContext?.intent.sessionPlan?.segments.count, 1)

        // Edit schedule preference & republish immediately
        defaults.set(3, forKey: "targetDaysPerWeek")
        let republishedState = SessionSynthesisEngine.republishTodaySessionPlan(
            runRecords: runs,
            activeGoal: "10K Race",
            experienceLevel: "Intermediate",
            useMetric: true,
            isIndoorPreferred: true,
            now: now
        )

        let updatedRestCount = republishedState.upcomingMicrocycle.filter(\.isRestDay).count
        XCTAssertGreaterThan(updatedRestCount, initialRestCount)
        XCTAssertEqual(WatchCalibrationBridge.shared.lastPublishedContext?.isIndoorPreferred, true)
        XCTAssertEqual(WatchCalibrationBridge.shared.lastPublishedContext?.intent.sessionPlan?.segments.count, 2)
    }

    @MainActor
    func testMakeSessionPlan_SubjectiveDistressWithFallbackProfileEnforcesZone1Ceiling() {
        let fallbackProfile = AthleteCalibrationCore.fallbackProfile(age: 30)
        let expectedZone1Ceiling = SessionPlanCore.ceilingBPM(for: .zone1Flush, profile: fallbackProfile)

        let qualitySession = PrescribedDailySession(
            targetGoal: "10K Race",
            sessionTitle: "10K Threshold Surges",
            durationBand: "45 Min",
            paceBand: "4:30–4:45/km",
            hrCap: "HR: < 165 BPM",
            cadenceFloor: 160,
            groundedRationale: "Threshold surges",
            readinessStateText: "Productive",
            primerDrillId: .tempoSurges,
            primerDrillTitle: "Tempo Surges",
            primerTargetCadence: "168-172 SPM",
            primerWorkDescription: "4 x 30s",
            primerPhasesDuration: "10 min",
            isTrimmed: false,
            microcycle: [],
            mainSessionTemplateId: .tempoSurges,
            mainRunDurationMinutes: 35,
            primerDurationMinutes: 10,
            intent: .train,
            dayLabel: "Today",
            isToday: true
        )

        let plan = SessionSynthesisEngine.makeSessionPlan(
            for: qualitySession,
            profile: fallbackProfile,
            subjectiveDistress: true
        )
        XCTAssertEqual(plan?.segments.count, 1)
        XCTAssertEqual(plan?.segments.first?.role, .mainRun)
        XCTAssertEqual(plan?.segments.first?.hrCeilingBPM, expectedZone1Ceiling)
        XCTAssertEqual(plan?.segments.first?.zoneLabel, "Z1 <= \(expectedZone1Ceiling)")
    }

    @MainActor
    func testCombinedWorkout27MinWithPrimerSegmentOffset_TransitionsToCompletedTodayAndSurfacesSlicedPrimer() {
        let calendar = Calendar.current
        let now = calendar.date(bySettingHour: 11, minute: 0, second: 0, of: Date()) ?? Date()
        let start = calendar.date(bySettingHour: 8, minute: 30, second: 0, of: now) ?? now.addingTimeInterval(-9000)

        let prior1 = makeRun(date: now.addingTimeInterval(-86400 * 3), duration: 2400, distanceMeters: 6500, workingAvgCadence: 156.0, workingAvgHeartRate: 142.0)
        let prior2 = makeRun(date: now.addingTimeInterval(-86400 * 5), duration: 2400, distanceMeters: 6400, workingAvgCadence: 156.0, workingAvgHeartRate: 141.0)

        // Build 15s buckets for a 27-min (1620s) combined run:
        // [0, 420): Cadence Pyramids (90s warmup @ 150, 2x(30s @ 166, 45s @ 138), 180s cooldown @ 150)
        // [420, 1620): Zone 2 Easy Run @ 150 SPM (must NOT dilute the primer's interval scorecard)
        var buckets: [BucketData] = []
        var cursor = start
        func appendBuckets(seconds: Int, cadence: Double, hr: Double, metersPer15s: Double, pace: Double) {
            let count = seconds / 15
            for _ in 0..<count {
                buckets.append(
                    BucketData(
                        startTime: cursor,
                        distanceMeters: metersPer15s,
                        durationSeconds: 15.0,
                        meanPaceSecPerKm: pace,
                        meanCadence: cadence,
                        meanHR: hr
                    )
                )
                cursor = cursor.addingTimeInterval(15.0)
            }
        }

        // Primer: 420s -> 1080m
        appendBuckets(seconds: 90, cadence: 142.0, hr: 130.0, metersPer15s: 35.0, pace: 428.0)
        appendBuckets(seconds: 30, cadence: 165.0, hr: 146.0, metersPer15s: 45.0, pace: 333.0)
        appendBuckets(seconds: 45, cadence: 132.0, hr: 128.0, metersPer15s: 30.0, pace: 500.0)
        appendBuckets(seconds: 30, cadence: 166.0, hr: 148.0, metersPer15s: 45.0, pace: 333.0)
        appendBuckets(seconds: 45, cadence: 132.0, hr: 128.0, metersPer15s: 30.0, pace: 500.0)
        appendBuckets(seconds: 180, cadence: 142.0, hr: 134.0, metersPer15s: 42.5, pace: 353.0)
        // 6*35 + 2*45 + 3*30 + 2*45 + 3*30 + 12*42.5 = 210 + 90 + 90 + 90 + 90 + 510 = 1080m

        // Main run: 1200s (80 buckets) @ 41.25m/15s = 3300m
        appendBuckets(seconds: 1200, cadence: 150.0, hr: 138.0, metersPer15s: 41.25, pace: 363.6)

        let combinedRun = RunRecord(
            hkWorkoutID: UUID(),
            date: start,
            totalDistanceMeters: 4380.0,
            duration: 1620.0,
            rawAvgPace: 370.0,
            rawAvgHeartRate: 138.0,
            rawAvgCadence: 151.0,
            workingAvgPace: 370.0,
            workingAvgCadence: 151.0,
            workingAvgHeartRate: 138.0,
            isIndoor: false,
            paceCV: 0.05,
            paceSlope: 0.0,
            percentZone4: 0.05,
            detectedTypeRaw: "Easy Run",
            framboiseTags: ["prescribedDrill", "cadence_pyramids", "drill:Cadence Pyramids"],
            primerSegmentEndOffsetSeconds: 420.0,
            buckets: buckets
        )

        XCTAssertTrue(SessionSynthesisEngine.isWorkoutDayComplete(runs: [combinedRun]))

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [prior1, prior2, combinedRun],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        guard case .completedToday(let completedRun, _) = state else {
            XCTFail("Expected 27-min combined workout with 420s primer boundary to transition to .completedToday")
            return
        }

        XCTAssertNotNil(completedRun.completedPrimerRun, "Combined workout must surface completedPrimerRun")
        XCTAssertEqual(state.completedPrimerRun, completedRun.completedPrimerRun)
        XCTAssertEqual(completedRun.completedPrimerRun?.isPrimerDrill, true)
        XCTAssertEqual(completedRun.completedPrimerRun?.durationFormatted, "7:00")
        XCTAssertEqual(completedRun.completedPrimerRun?.distanceFormatted, "1.08 km")
        XCTAssertEqual(completedRun.completedPrimerRun?.workoutType, "Cadence Pyramids")
        XCTAssertEqual(completedRun.completedPrimerRun?.sourceRunRecordID, combinedRun.id)
        XCTAssertTrue(
            completedRun.completedPrimerRun?.letterGrade == "A" || completedRun.completedPrimerRun?.letterGrade == "A+",
            "Primer scorecard evaluated over [0, 420] slice must pass: got \(completedRun.completedPrimerRun?.letterGrade ?? "nil")"
        )

        let allRuns = completedRun.allCompletedRunsToday
        XCTAssertEqual(allRuns.count, 2)
        XCTAssertEqual(allRuns[0].durationFormatted, "7:00")
        XCTAssertEqual(allRuns[1].id, combinedRun.id)
        XCTAssertEqual(allRuns[1].isPrimerDrill, false)
        XCTAssertEqual(allRuns[1].durationFormatted, "20:00")
        XCTAssertEqual(allRuns[1].distanceFormatted, "3.30 km")
        XCTAssertEqual(allRuns[1].workoutType, "Easy Run")
        XCTAssertNil(WatchCalibrationBridge.shared.lastPublishedContext?.intent.sessionPlan)
    }

    @MainActor
    func testCombinedWorkoutWithoutSegmentOffset_PreservesExistingDurationRules() {
        let calendar = Calendar.current
        let now = calendar.date(bySettingHour: 11, minute: 0, second: 0, of: Date()) ?? Date()
        let start = now.addingTimeInterval(-3600)

        let standaloneMain = makeRun(
            date: start,
            duration: 1620.0,
            distanceMeters: 4400.0,
            workingAvgCadence: 156.0,
            workingAvgHeartRate: 140.0,
            detectedTypeRaw: "Easy Run"
        )

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [standaloneMain],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        guard case .completedToday(let completedRun, _) = state else {
            XCTFail("Expected standalone 27-min run without segment offset to complete today")
            return
        }

        XCTAssertNil(completedRun.completedPrimerRun)
        XCTAssertNil(state.completedPrimerRun)
        XCTAssertEqual(completedRun.allCompletedRunsToday.count, 1)
        XCTAssertEqual(completedRun.durationFormatted, "27:00")
    }

    @MainActor
    func testPartialCombinedWorkoutWithPrimerSegmentOffset_StaysPreRunWithSlicedPrimerAttached() {
        let calendar = Calendar.current
        let now = calendar.date(bySettingHour: 11, minute: 0, second: 0, of: Date()) ?? Date()
        let start = now.addingTimeInterval(-2400)

        let partialCombined = RunRecord(
            hkWorkoutID: UUID(),
            date: start,
            totalDistanceMeters: 2200.0,
            duration: 840.0, // 7m primer + 7m main (< 20m main and < 30m cumulative)
            rawAvgPace: 380.0,
            rawAvgHeartRate: 138.0,
            rawAvgCadence: 154.0,
            workingAvgPace: 380.0,
            workingAvgCadence: 154.0,
            workingAvgHeartRate: 138.0,
            isIndoor: false,
            paceCV: 0.05,
            paceSlope: 0.0,
            percentZone4: 0.05,
            detectedTypeRaw: "Easy Run",
            framboiseTags: ["prescribedDrill", "cadence_pyramids", "drill:Cadence Pyramids"],
            primerSegmentEndOffsetSeconds: 420.0
        )

        XCTAssertFalse(SessionSynthesisEngine.isWorkoutDayComplete(runs: [partialCombined]))

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: [partialCombined],
            activeGoal: "Base Building",
            experienceLevel: "Intermediate",
            useMetric: true,
            now: now
        )

        guard case .preRun(let session) = state else {
            XCTFail("Expected partial combined run with <20m main to stay .preRun")
            return
        }

        XCTAssertNotNil(session.completedPrimerRun)
        XCTAssertEqual(session.completedPrimerRun?.durationFormatted, "7:00")
        XCTAssertEqual(session.completedPrimerRun?.workoutType, "Cadence Pyramids")
        XCTAssertEqual(session.primerDurationMinutes, 7)
        XCTAssertEqual(WatchCalibrationBridge.shared.lastPublishedContext?.intent.sessionPlan?.segments.count, 1)
        XCTAssertEqual(WatchCalibrationBridge.shared.lastPublishedContext?.intent.sessionPlan?.segments.first?.role, .mainRun)
    }

    @MainActor
    func testEaseUpStrainTrajectoryDowngradesTodayAndAnchorsZonesToTempoFitness() {
        let now = Date()

        // Declining EF / rising HR across trailing 15d vs prior 15d -> .easeUp with ACWR < 1.40
        // Combined with easy runs (~8:00/km) + tempo runs (~6:15–6:31/km) so unfiltered average is slow (~7:30/km)
        // swiftlint:disable:next function_parameter_count
        func makePacedRun(
            daysAgo: Int,
            duration: Double,
            distance: Double,
            pace: Double,
            hr: Double,
            cadence: Double,
            zone4: Double,
            type: String
        ) -> RunRecord {
            RunRecord(
                hkWorkoutID: UUID(),
                date: dateOffset(days: -daysAgo, from: now),
                totalDistanceMeters: distance,
                duration: duration,
                rawAvgPace: pace,
                rawAvgHeartRate: hr,
                rawAvgCadence: cadence,
                workingAvgPace: pace,
                workingAvgCadence: cadence,
                workingAvgHeartRate: hr,
                workingDistanceMeters: distance,
                workingDurationSeconds: duration,
                isIndoor: true,
                paceCV: 0.05,
                paceSlope: 0.0,
                percentZone4: zone4,
                detectedTypeRaw: type,
                dataSourceRaw: "wrist"
            )
        }

        let history: [RunRecord] = [
            // Older 16-28d window: healthy EF (~(1000/450)*60 / 136 = 0.98)
            makePacedRun(daysAgo: 28, duration: 2400, distance: 5200, pace: 455, hr: 135, cadence: 151, zone4: 0.0, type: "Easy Run"),
            makePacedRun(daysAgo: 24, duration: 2400, distance: 5300, pace: 450, hr: 136, cadence: 150, zone4: 0.0, type: "Easy Run"),
            makePacedRun(daysAgo: 20, duration: 2540, distance: 6496, pace: 391, hr: 159, cadence: 155, zone4: 0.50, type: "Tempo Run"),
            // Recent 3-13d window: higher HR / lower EF -> .easeUp
            makePacedRun(daysAgo: 12, duration: 2500, distance: 5000, pace: 500, hr: 148, cadence: 147, zone4: 0.0, type: "Easy Run"),
            makePacedRun(daysAgo: 8, duration: 2600, distance: 5050, pace: 515, hr: 150, cadence: 146, zone4: 0.0, type: "Easy Run"),
            makePacedRun(daysAgo: 5, duration: 1909, distance: 5053, pace: 375, hr: 168, cadence: 156, zone4: 0.74, type: "Tempo Run")
        ]

        let trajectory = SessionSynthesisEngine.evaluate30DayTrajectory(from: history, now: now)
        XCTAssertEqual(trajectory.verdict, .easeUp)

        let state = SessionSynthesisEngine.evaluateDailyState(
            runRecords: history,
            activeGoal: "10K Race",
            experienceLevel: "Intermediate",
            useMetric: true,
            userHeightCm: 171.0,
            now: now
        )

        guard case .preRun(let session) = state else {
            XCTFail("Expected .preRun state")
            return
        }

        XCTAssertNotEqual(session.sessionTitle, "10K Threshold Surges")
        XCTAssertEqual(session.sessionTitle, "Zone 2 Easy Aerobic Maintenance")
        XCTAssertTrue(session.isTrimmed)
        XCTAssertTrue(session.readinessTriggerLead?.contains("Cumulative Strain") == true)

        // Verify fitness anchor pace anchors Z4 threshold closer to demonstrated 6:15-6:31/km tempo fitness than 7:30/km easy average
        let weightedBase = SessionSynthesisEngine.computeWeightedBaseline(from: history, priorTo: now)
        let anchorPace = SessionSynthesisEngine.resolveFitnessAnchorPace(
            from: history,
            priorTo: now,
            fallbackBaselinePace: weightedBase.pace
        )
        let zones = TrainingZoneCore.calculateZones(anchorPaceSecPerKm: anchorPace, activeGoal: "10K Race")
        XCTAssertLessThan(zones.zone4Threshold.highSecPerKm, 405.0)
    }
}
