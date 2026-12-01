import XCTest
import HealthKit
import RunalystCore
import SwiftData
@testable import Runalyst

@MainActor
final class HealthKitManagerTests: XCTestCase {

    var mockStore: MockHealthStore!
    var sut: HealthKitManager!

    override func setUp() async throws {
        mockStore = MockHealthStore()
    }

    override func tearDown() async throws {
        mockStore = nil
        sut = nil
    }

    func testRequestAuthorization_WhenHealthDataNotAvailable_ThrowsError() async {
        // Arrange
        sut = HealthKitManager(healthStore: mockStore, isHealthDataAvailable: { false })

        // Act & Assert
        do {
            try await sut.requestAuthorization()
            XCTFail("Expected error to be thrown")
        } catch {
            let hkError = error as? HKError
            XCTAssertEqual(hkError?.code, .errorHealthDataUnavailable)
        }

        XCTAssertFalse(mockStore.requestAuthorizationCalled)
    }

    func testRequestAuthorization_WhenAvailable_RequestsTypesAndUpdatesStatus() async throws {
        // Arrange
        sut = HealthKitManager(healthStore: mockStore, isHealthDataAvailable: { true })
        mockStore.authorizationStatusToReturn = .sharingAuthorized

        // Act
        try await sut.requestAuthorization()

        // Assert
        XCTAssertTrue(mockStore.requestAuthorizationCalled)
        XCTAssertEqual(mockStore.requestedTypesToShare?.isEmpty, true)

        let readTypes = try XCTUnwrap(mockStore.requestedTypesToRead)
        XCTAssertTrue(readTypes.contains(HKObjectType.workoutType()))
        if let hrType = HKObjectType.quantityType(forIdentifier: .heartRate) {
            XCTAssertTrue(readTypes.contains(hrType))
        }

        XCTAssertTrue(mockStore.authorizationStatusCalled)
        XCTAssertTrue(mockStore.enableBackgroundDeliveryCalled)
        XCTAssertEqual(mockStore.enabledBackgroundDeliveryType, HKObjectType.workoutType())

        XCTAssertTrue(sut.isAuthorized)
    }

    func testRequestAuthorization_WhenAuthorizationFails_ThrowsError() async {
        // Arrange
        sut = HealthKitManager(healthStore: mockStore, isHealthDataAvailable: { true })
        let expectedError = NSError(domain: "Test", code: 1, userInfo: nil)
        mockStore.requestAuthorizationError = expectedError

        // Act & Assert
        do {
            try await sut.requestAuthorization()
            XCTFail("Expected error to be thrown")
        } catch {
            XCTAssertEqual(error as NSError, expectedError)
        }

        XCTAssertFalse(mockStore.authorizationStatusCalled)
        XCTAssertFalse(mockStore.enableBackgroundDeliveryCalled)
    }

    func testRequestAuthorizationIfNeeded_WhenUnnecessary_DoesNotCallRequestAuthorization() async throws {
        // Arrange
        sut = HealthKitManager(healthStore: mockStore, isHealthDataAvailable: { true })
        mockStore.statusForAuthorizationRequestToReturn = .unnecessary

        // Act
        try await sut.requestAuthorizationIfNeeded()

        // Assert
        XCTAssertFalse(mockStore.requestAuthorizationCalled)
        XCTAssertTrue(sut.isAuthorized)
        XCTAssertTrue(mockStore.enableBackgroundDeliveryCalled)
    }

    func testRequestAuthorizationIfNeeded_WhenShouldRequest_CallsRequestAuthorization() async throws {
        // Arrange
        sut = HealthKitManager(healthStore: mockStore, isHealthDataAvailable: { true })
        mockStore.statusForAuthorizationRequestToReturn = .shouldRequest

        // Act
        try await sut.requestAuthorizationIfNeeded()

        // Assert
        XCTAssertTrue(mockStore.requestAuthorizationCalled)
    }

    func testRefreshWorkoutMetrics_WhenWorkoutNotFound_ThrowsNoData() async throws {
        // Arrange
        sut = HealthKitManager(healthStore: mockStore, isHealthDataAvailable: { true })
        sut.workoutFetcher = { _ in nil }

        let schema = Schema([RunRecord.self, CoachingInsight.self, DrillRecommendation.self, TrainingCorrection.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let record = RunRecord(
            hkWorkoutID: UUID(),
            date: Date(),
            totalDistanceMeters: 5000,
            duration: 1800,
            rawAvgPace: 360,
            rawAvgHeartRate: 150,
            rawAvgCadence: 160,
            workingAvgPace: 360,
            workingAvgCadence: 160,
            workingAvgHeartRate: 150,
            paceCV: 0.05,
            paceSlope: 0.01,
            percentZone4: 0.1,
            detectedTypeRaw: "Easy Run"
        )
        context.insert(record)
        try context.save()

        // Act & Assert
        do {
            try await sut.refreshWorkoutMetrics(for: record, in: context)
            XCTFail("Expected HKError.errorNoData to be thrown")
        } catch let hkError as HKError {
            XCTAssertEqual(hkError.code, .errorNoData)
        }
    }

    func testRefreshWorkoutMetrics_WhenWorkoutExists_UpdatesScalarsAndClassification() async throws {
        // Arrange
        sut = HealthKitManager(healthStore: mockStore, isHealthDataAvailable: { true })
        let workoutUUID = UUID()
        let sampleWorkout = HKWorkout(
            activityType: .running,
            start: Date().addingTimeInterval(-1800),
            end: Date(),
            duration: 1800,
            totalEnergyBurned: nil,
            totalDistance: HKQuantity(unit: .meter(), doubleValue: 5000),
            metadata: nil
        )
        sut.workoutFetcher = { _ in sampleWorkout }

        let updatedDTO = RunRecordDTO(
            hkWorkoutID: workoutUUID,
            date: Date(),
            totalDistanceMeters: 5100,
            duration: 1800,
            rawAvgPace: 350,
            rawAvgHeartRate: 155,
            rawAvgCadence: 168,
            workingAvgPace: 348,
            workingAvgCadence: 170,
            workingAvgHeartRate: 156,
            rawAvgVerticalOscillation: 8.5,
            workingAvgVerticalOscillation: 8.4,
            rawAvgStrideLength: 1.22,
            workingAvgStrideLength: 1.25,
            workingDistanceMeters: 5050,
            workingDurationSeconds: 1780,
            isIndoor: false,
            paceCV: 0.04,
            paceSlope: 0.005,
            percentZone4: 0.15,
            detectedTypeRaw: "Tempo Run",
            framboiseTags: ["urbanTraffic"]
        )
        sut.runRecordExtractor = { _, _, _ in updatedDTO }

        let schema = Schema([RunRecord.self, CoachingInsight.self, DrillRecommendation.self, TrainingCorrection.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let record = RunRecord(
            hkWorkoutID: workoutUUID,
            date: Date(),
            totalDistanceMeters: 5000,
            duration: 1800,
            rawAvgPace: 360,
            rawAvgHeartRate: 150,
            rawAvgCadence: 160,
            workingAvgPace: 360,
            workingAvgCadence: 160,
            workingAvgHeartRate: 150,
            paceCV: 0.05,
            paceSlope: 0.01,
            percentZone4: 0.1,
            detectedTypeRaw: "Easy Run"
        )
        context.insert(record)
        try context.save()

        // Act
        try await sut.refreshWorkoutMetrics(for: record, in: context)

        // Assert
        XCTAssertEqual(record.detectedTypeRaw, "Tempo Run")
        XCTAssertEqual(record.workingAvgStrideLength, 1.25)
        XCTAssertEqual(record.rawAvgStrideLength, 1.22)
        XCTAssertEqual(record.workingAvgCadence, 170)
        XCTAssertEqual(record.workingAvgVerticalOscillation, 8.4)
        XCTAssertEqual(record.workingAvgPace, 348)
        XCTAssertTrue(record.framboiseTags.contains("urbanTraffic"))
    }

    func testRefreshWorkoutMetrics_PreservesManualCorrection() async throws {
        // Arrange
        sut = HealthKitManager(healthStore: mockStore, isHealthDataAvailable: { true })
        let workoutUUID = UUID()
        let sampleWorkout = HKWorkout(
            activityType: .running,
            start: Date().addingTimeInterval(-1800),
            end: Date(),
            duration: 1800,
            totalEnergyBurned: nil,
            totalDistance: HKQuantity(unit: .meter(), doubleValue: 5000),
            metadata: nil
        )
        sut.workoutFetcher = { _ in sampleWorkout }

        let updatedDTO = RunRecordDTO(
            hkWorkoutID: workoutUUID,
            date: Date(),
            totalDistanceMeters: 5100,
            duration: 1800,
            rawAvgPace: 350,
            rawAvgHeartRate: 155,
            rawAvgCadence: 168,
            workingAvgPace: 348,
            workingAvgCadence: 170,
            workingAvgHeartRate: 156,
            rawAvgVerticalOscillation: 8.5,
            workingAvgVerticalOscillation: 8.4,
            rawAvgStrideLength: 1.22,
            workingAvgStrideLength: 1.25,
            workingDistanceMeters: 5050,
            workingDurationSeconds: 1780,
            isIndoor: false,
            paceCV: 0.04,
            paceSlope: 0.005,
            percentZone4: 0.15,
            detectedTypeRaw: "Intervals",
            framboiseTags: []
        )
        sut.runRecordExtractor = { _, _, _ in updatedDTO }

        let schema = Schema([RunRecord.self, CoachingInsight.self, DrillRecommendation.self, TrainingCorrection.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let record = RunRecord(
            hkWorkoutID: workoutUUID,
            date: Date(),
            totalDistanceMeters: 5000,
            duration: 1800,
            rawAvgPace: 360,
            rawAvgHeartRate: 150,
            rawAvgCadence: 160,
            workingAvgPace: 360,
            workingAvgCadence: 160,
            workingAvgHeartRate: 150,
            paceCV: 0.05,
            paceSlope: 0.01,
            percentZone4: 0.1,
            detectedTypeRaw: "Steady Effort"
        )
        context.insert(record)

        // Insert manual TrainingCorrection for this run
        let correction = TrainingCorrection(
            runRecordID: record.id,
            originalLabel: "Easy Run",
            correctedLabel: "Steady Effort",
            featureVector: [360, 0.05, 0.01, 0.1, 30.0]
        )
        context.insert(correction)
        try context.save()

        // Act
        try await sut.refreshWorkoutMetrics(for: record, in: context)

        // Assert - manual correction remains "Steady Effort" even though DTO had "Intervals"
        XCTAssertEqual(record.detectedTypeRaw, "Steady Effort")
        XCTAssertEqual(record.workingAvgStrideLength, 1.25)
    }

    func testRefreshWorkoutMetrics_PreservesUserLinkedDrillTags() async throws {
        // Arrange
        sut = HealthKitManager(healthStore: mockStore, isHealthDataAvailable: { true })
        let workoutUUID = UUID()
        let sampleWorkout = HKWorkout(
            activityType: .running,
            start: Date().addingTimeInterval(-1800),
            end: Date(),
            duration: 1800,
            totalEnergyBurned: nil,
            totalDistance: HKQuantity(unit: .meter(), doubleValue: 5000),
            metadata: nil
        )
        sut.workoutFetcher = { _ in sampleWorkout }

        let updatedDTO = RunRecordDTO(
            hkWorkoutID: workoutUUID,
            date: Date(),
            totalDistanceMeters: 5100,
            duration: 1800,
            rawAvgPace: 350,
            rawAvgHeartRate: 155,
            rawAvgCadence: 168,
            workingAvgPace: 348,
            workingAvgCadence: 170,
            workingAvgHeartRate: 156,
            rawAvgVerticalOscillation: 8.5,
            workingAvgVerticalOscillation: 8.4,
            rawAvgStrideLength: 1.22,
            workingAvgStrideLength: 1.25,
            workingDistanceMeters: 5050,
            workingDurationSeconds: 1780,
            isIndoor: false,
            paceCV: 0.04,
            paceSlope: 0.005,
            percentZone4: 0.15,
            detectedTypeRaw: "Tempo Run",
            framboiseTags: ["prescribedDrill"]
        )
        sut.runRecordExtractor = { _, _, _ in updatedDTO }

        let schema = Schema([RunRecord.self, CoachingInsight.self, DrillRecommendation.self, TrainingCorrection.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let record = RunRecord(
            hkWorkoutID: workoutUUID,
            date: Date(),
            totalDistanceMeters: 5000,
            duration: 1800,
            rawAvgPace: 360,
            rawAvgHeartRate: 150,
            rawAvgCadence: 160,
            workingAvgPace: 360,
            workingAvgCadence: 160,
            workingAvgHeartRate: 150,
            paceCV: 0.05,
            paceSlope: 0.01,
            percentZone4: 0.1,
            detectedTypeRaw: "Easy Run",
            framboiseTags: ["userLinkedDrill", "drill:Strides"]
        )
        context.insert(record)
        try context.save()

        // Act
        try await sut.refreshWorkoutMetrics(for: record, in: context)

        // Assert
        XCTAssertTrue(record.framboiseTags.contains("userLinkedDrill"))
        XCTAssertTrue(record.framboiseTags.contains("prescribedDrill"))
    }

    func testRefreshWorkoutMetrics_PreservesPrimerSegmentEndOffsetSeconds() async throws {
        // Arrange
        sut = HealthKitManager(healthStore: mockStore, isHealthDataAvailable: { true })
        let workoutUUID = UUID()
        let sampleWorkout = HKWorkout(
            activityType: .running,
            start: Date().addingTimeInterval(-1620),
            end: Date(),
            duration: 1620,
            totalEnergyBurned: nil,
            totalDistance: HKQuantity(unit: .meter(), doubleValue: 4380),
            metadata: nil
        )
        sut.workoutFetcher = { _ in sampleWorkout }

        let updatedDTO = RunRecordDTO(
            hkWorkoutID: workoutUUID,
            date: Date(),
            totalDistanceMeters: 4400,
            duration: 1620,
            rawAvgPace: 368,
            rawAvgHeartRate: 142,
            rawAvgCadence: 152,
            workingAvgPace: 366,
            workingAvgCadence: 153,
            workingAvgHeartRate: 143,
            workingDistanceMeters: 4400,
            workingDurationSeconds: 1620,
            isIndoor: false,
            paceCV: 0.05,
            paceSlope: 0.0,
            percentZone4: 0.05,
            detectedTypeRaw: "Easy Run",
            framboiseTags: ["prescribedDrill", "cadence_pyramids", "drill:Cadence Pyramids"],
            primerSegmentEndOffsetSeconds: nil
        )
        sut.runRecordExtractor = { _, _, _ in updatedDTO }

        let schema = Schema([RunRecord.self, CoachingInsight.self, DrillRecommendation.self, TrainingCorrection.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let record = RunRecord(
            hkWorkoutID: workoutUUID,
            date: Date(),
            totalDistanceMeters: 4380,
            duration: 1620,
            rawAvgPace: 370,
            rawAvgHeartRate: 138,
            rawAvgCadence: 151,
            workingAvgPace: 370,
            workingAvgCadence: 151,
            workingAvgHeartRate: 138,
            paceCV: 0.05,
            paceSlope: 0.0,
            percentZone4: 0.05,
            detectedTypeRaw: "Easy Run",
            framboiseTags: ["prescribedDrill", "cadence_pyramids", "drill:Cadence Pyramids"],
            primerSegmentEndOffsetSeconds: 420.0
        )
        context.insert(record)
        try context.save()

        // Act
        try await sut.refreshWorkoutMetrics(for: record, in: context)

        // Assert
        XCTAssertEqual(record.primerSegmentEndOffsetSeconds, 420.0)
        XCTAssertEqual(record.workingAvgPace, 366)
    }

    func testFetchRecentWalkingDistanceMeters_WhenHealthDataUnavailable_ReturnsZero() async {
        sut = HealthKitManager(healthStore: mockStore, isHealthDataAvailable: { false })
        let distance = await sut.fetchRecentWalkingDistanceMeters(windowHours: 48)
        XCTAssertEqual(distance, 0.0)
    }

    func testFetchRecentWalkingDistanceMeters_WhenDenied_ReturnsZero() async {
        sut = HealthKitManager(healthStore: mockStore, isHealthDataAvailable: { true })
        mockStore.authorizationStatusToReturn = .sharingDenied
        let distance = await sut.fetchRecentWalkingDistanceMeters(windowHours: 48)
        XCTAssertEqual(distance, 0.0)
    }

    func testFetchRecentWalkingDistanceMeters_WhenWorkoutsExist_SumsDistanceMeters() async {
        sut = HealthKitManager(healthStore: mockStore, isHealthDataAvailable: { true })
        mockStore.authorizationStatusToReturn = .sharingAuthorized
        let walk1 = HKWorkout(
            activityType: .walking,
            start: Date().addingTimeInterval(-3600),
            end: Date(),
            duration: 3600,
            totalEnergyBurned: nil,
            totalDistance: HKQuantity(unit: .meter(), doubleValue: 3200),
            metadata: nil
        )
        let walk2 = HKWorkout(
            activityType: .walking,
            start: Date().addingTimeInterval(-7200),
            end: Date().addingTimeInterval(-3600),
            duration: 3600,
            totalEnergyBurned: nil,
            totalDistance: HKQuantity(unit: .meter(), doubleValue: 2800),
            metadata: nil
        )
        sut.walkingWorkoutsFetcher = { _ in [walk1, walk2] }
        let distance = await sut.fetchRecentWalkingDistanceMeters(windowHours: 48)
        XCTAssertEqual(distance, 6000.0)
    }

    func testExtractRunRecord_IngestsRunalystTargetCadenceMetadataAndPreservesRealTimestampPhaseEndOffset() async throws {
        sut = HealthKitManager(healthStore: mockStore, isHealthDataAvailable: { true })
        let start = Date(timeIntervalSince1970: 1_763_903_160)
        let primerEnd = start.addingTimeInterval(600.0)
        let workoutEnd = start.addingTimeInterval(2706.0)

        let primerEvent = HKWorkoutEvent(
            type: .segment,
            dateInterval: DateInterval(start: start, end: primerEnd),
            metadata: [
                "RunalystSegmentRole": "primer",
                "RunalystDrillId": "cadence_pyramids",
                "RunalystDrillTitle": "Cadence Pyramids",
                "RunalystTargetCadence": "152-158"
            ]
        )
        let workout = HKWorkout(
            activityType: .running,
            start: start,
            end: workoutEnd,
            workoutEvents: [primerEvent],
            totalEnergyBurned: nil,
            totalDistance: HKQuantity(unit: .meter(), doubleValue: 5750.0),
            metadata: [HKMetadataKeyIndoorWorkout: true]
        )

        // Construct PK=97 primer + main run buckets with internal trimmed gap (~1800-1890s)
        var rawBuckets: [BucketData] = []
        func appendPrimer(dur: Double, offset: inout Double, pace: Double, cad: Double, hr: Double) {
            let steps = max(1, Int((dur / 15.0).rounded()))
            let chunk = dur / Double(steps)
            for _ in 0..<steps {
                rawBuckets.append(BucketData(startTime: start.addingTimeInterval(offset), distanceMeters: (chunk * 1000.0) / pace, durationSeconds: chunk, meanPaceSecPerKm: pace, meanCadence: cad, meanHR: hr))
                offset += chunk
            }
        }
        var t = 0.0
        appendPrimer(dur: 120, offset: &t, pace: 540, cad: 132, hr: 118)
        appendPrimer(dur: 35, offset: &t, pace: 390, cad: 147, hr: 136)
        appendPrimer(dur: 40, offset: &t, pace: 495, cad: 130, hr: 129)
        appendPrimer(dur: 35, offset: &t, pace: 365, cad: 154, hr: 145)
        appendPrimer(dur: 40, offset: &t, pace: 500, cad: 130, hr: 136)
        appendPrimer(dur: 35, offset: &t, pace: 360, cad: 151, hr: 148)
        appendPrimer(dur: 40, offset: &t, pace: 495, cad: 130, hr: 141)
        appendPrimer(dur: 35, offset: &t, pace: 355, cad: 155, hr: 152)
        appendPrimer(dur: 220, offset: &t, pace: 560, cad: 120, hr: 125)

        t = 840.0
        while t < 2434.0 {
            if !(t >= 1800.0 && t < 1890.0) {
                let dur = min(15.0, 2434.0 - t)
                let pace = (t.truncatingRemainder(dividingBy: 60.0) < 30.0) ? 352.0 : 358.0
                rawBuckets.append(BucketData(startTime: start.addingTimeInterval(t), distanceMeters: (dur * 1000.0) / pace, durationSeconds: dur, meanPaceSecPerKm: pace, meanCadence: 153.0, meanHR: 162.0))
            }
            t += 15.0
        }
        t = 2434.0
        while t < 2706.0 {
            let dur = min(15.0, 2706.0 - t)
            rawBuckets.append(BucketData(startTime: start.addingTimeInterval(t), distanceMeters: (dur * 1000.0) / 580.0, durationSeconds: dur, meanPaceSecPerKm: 580.0, meanCadence: 118.0, meanHR: 132.0))
            t += 15.0
        }

        let engine = FramboiseEngine()
        let dto = try await sut.extractRunRecord(
            fromPrebuiltBuckets: rawBuckets,
            duration: 2706.0,
            distance: 5750.0,
            rawAvgHeartRate: 152.0,
            rawAvgCadence: 145.0,
            rawAvgOscillation: nil,
            rawAvgStride: nil,
            isIndoor: true,
            isGymKitMachine: false,
            dataSource: "wrist",
            workoutStartDate: start,
            workoutEndDate: workoutEnd,
            hkWorkoutID: workout.uuid,
            workout: workout,
            engine: engine,
            priorRuns: []
        )

        XCTAssertTrue(dto.framboiseTags.contains("drillTarget:152-158"))
        XCTAssertTrue(dto.framboiseTags.contains("drillIntervals:2/4"))
        let repDetails = dto.framboiseTags.first(where: { $0.hasPrefix("drillRepDetails:") })
        XCTAssertNotNil(repDetails)
        XCTAssertFalse(repDetails?.contains(":::") ?? true)
        XCTAssertNotEqual(dto.detectedTypeRaw, "Intervals")

        if let sigData = dto.runSignatureData,
           let sig = try? JSONDecoder().decode(RunSignature.self, from: sigData) {
            let maxEnd = sig.phaseSegments.map(\.endSeconds).max() ?? 0.0
            XCTAssertGreaterThanOrEqual(maxEnd, 2300.0)
        } else {
            XCTFail("Expected encoded RunSignature with phaseSegments")
        }
    }

    func testRunAnalyzerActor_SensorlessIndoorRunOmitsGCTAndSyntheticOscillation() async throws {
        if #available(iOS 26.0, *) {
            let schema = Schema([RunRecord.self, CoachingInsight.self, DrillRecommendation.self, TrainingCorrection.self])
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            let container = try ModelContainer(for: schema, configurations: [config])
            let context = container.mainContext

            let now = Date()
            let priorRun = RunRecord(
                hkWorkoutID: UUID(),
                date: now.addingTimeInterval(-3 * 86400),
                totalDistanceMeters: 5000,
                duration: 2400,
                rawAvgPace: 480,
                rawAvgHeartRate: 138,
                rawAvgCadence: 148.5,
                workingAvgPace: 480,
                workingAvgCadence: 148.5,
                workingAvgHeartRate: 138,
                workingAvgVerticalOscillation: nil,
                rawAvgVerticalOscillation: nil,
                workingDistanceMeters: 5000,
                workingDurationSeconds: 2400,
                isIndoor: true,
                paceCV: 0.04,
                paceSlope: 0.0,
                percentZone4: 0.0,
                detectedTypeRaw: "Easy Run",
                dataSourceRaw: "wrist"
            )
            let targetRun = RunRecord(
                hkWorkoutID: UUID(),
                date: now,
                totalDistanceMeters: 5750,
                duration: 2706,
                rawAvgPace: 470,
                rawAvgHeartRate: 155,
                rawAvgCadence: 145,
                workingAvgPace: 390,
                workingAvgCadence: 151.7,
                workingAvgHeartRate: 158,
                workingAvgVerticalOscillation: nil,
                rawAvgVerticalOscillation: nil,
                workingDistanceMeters: 5750,
                workingDurationSeconds: 2706,
                isIndoor: true,
                paceCV: 0.05,
                paceSlope: 0.0,
                percentZone4: 0.45,
                detectedTypeRaw: "Tempo Run",
                framboiseTags: ["prescribedDrill", "cadence_pyramids", "drill:Cadence Pyramids"],
                dataSourceRaw: "wrist"
            )
            context.insert(priorRun)
            context.insert(targetRun)
            try context.save()

            let actor = RunAnalyzerActor(modelContainer: container)
            let contexts = await actor.deterministicPromptContexts(for: targetRun.persistentModelID)
            XCTAssertNotNil(contexts)
            let combined = "\(contexts?.cadenceContext ?? "")\n\(contexts?.directiveContext ?? "")".lowercased()
            XCTAssertFalse(combined.contains("prolonged ground contact"))
            XCTAssertFalse(combined.contains("longer ground contact"))
            XCTAssertFalse(combined.contains("vertical_form"))
            XCTAssertFalse(combined.contains("9.5"))
        }
    }
}
