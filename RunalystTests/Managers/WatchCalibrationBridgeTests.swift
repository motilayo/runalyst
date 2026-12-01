import AVFoundation
import HealthKit
import os
import RunalystCore
@testable import Runalyst
import WatchConnectivity
import XCTest

@MainActor
final class WatchCalibrationBridgeTests: XCTestCase {

    func testPreservePrescribedDrillIntentAcrossLaunchWatchWorkout() async {
        let bridge = WatchCalibrationBridge.shared
        let originalHandler = bridge.startWatchAppHandler
        defer { bridge.startWatchAppHandler = originalHandler }
        bridge.startWatchAppHandler = { _, completion in
            completion(true, nil)
        }

        let dto = DrillPrescriptionDTO(
            title: "Cadence Pyramids",
            preRunDrillId: "cadencePyramids",
            purpose: "Form reset",
            targetCadence: "165-170",
            previousCadence: 160,
            durationMinutes: 10,
            isIndoor: false
        )

        bridge.publishDrillIntent(dto: dto)

        guard let initialContext = bridge.lastPublishedContext else {
            XCTFail("Expected lastPublishedContext to be non-nil after publishDrillIntent")
            return
        }

        XCTAssertEqual(initialContext.intent.prescribedDrillTitle, "Cadence Pyramids")
        XCTAssertEqual(initialContext.intent.prescribedDrillId, "cadencePyramids")
        XCTAssertEqual(initialContext.intent.intent, .intervals)
        XCTAssertEqual(initialContext.intent.prescribedDurationMinutes, 10)

        // Launch companion workout with indoor override
        let launchResult = await bridge.launchWatchWorkout(isIndoor: true)
        XCTAssertEqual(launchResult, .launched)

        guard let preservedContext = bridge.lastPublishedContext else {
            XCTFail("Expected lastPublishedContext to be preserved after launchWatchWorkout")
            return
        }

        XCTAssertEqual(preservedContext.intent.prescribedDrillTitle, "Cadence Pyramids")
        XCTAssertEqual(preservedContext.intent.prescribedDrillId, "cadencePyramids")
        XCTAssertEqual(preservedContext.intent.intent, .intervals)
        XCTAssertEqual(preservedContext.intent.prescribedDurationMinutes, 10)
        XCTAssertEqual(preservedContext.isIndoorPreferred, true)
    }

    func testLaunchWatchWorkoutReturnsFailureOnWatchError() async {
        let bridge = WatchCalibrationBridge.shared
        let originalHandler = bridge.startWatchAppHandler
        defer { bridge.startWatchAppHandler = originalHandler }

        bridge.startWatchAppHandler = { configuration, completion in
            XCTAssertEqual(configuration.activityType, .running)
            XCTAssertEqual(configuration.locationType, .outdoor)
            let err = NSError(domain: "HKErrorDomain", code: 100, userInfo: [NSLocalizedDescriptionKey: "Watch is locked"])
            completion(false, err)
        }

        let result = await bridge.launchWatchWorkout(isIndoor: false)
        XCTAssertEqual(result, .failed("Watch is locked"))
    }

    func testPurgeLegacyWorkoutKitPlansRunsOnce() async {
        let suiteName = "WatchCalibrationBridgeTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to allocate isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        actor Counter {
            var count = 0
            func increment() { count += 1 }
        }
        let counter = Counter()

        await WatchCalibrationBridge.purgeLegacyWorkoutKitPlansIfNeeded(userDefaults: defaults) {
            await counter.increment()
        }
        let afterFirst = await counter.count
        XCTAssertEqual(afterFirst, 1)
        XCTAssertTrue(defaults.bool(forKey: WatchCalibrationBridge.didPurgeLegacyWorkoutKitPlansKey))

        await WatchCalibrationBridge.purgeLegacyWorkoutKitPlansIfNeeded(userDefaults: defaults) {
            await counter.increment()
        }
        let afterSecond = await counter.count
        XCTAssertEqual(afterSecond, 1, "Cleanup must execute only once once flag is set")
    }

    func testPreserveLastPublishedContextOnRequestContextSync() async throws {
        let bridge = WatchCalibrationBridge.shared

        let dto = DrillPrescriptionDTO(
            title: "Tempo Surges",
            preRunDrillId: "tempoSurges",
            purpose: "Neuromuscular priming",
            targetCadence: "172-176",
            previousCadence: 168,
            durationMinutes: 15,
            isIndoor: true
        )

        bridge.publishDrillIntent(dto: dto)
        let publishedBefore = bridge.lastPublishedContext
        XCTAssertNotNil(publishedBefore)

        let message: [String: Any] = [
            "remoteCommand": WatchRemoteCommand.requestContextSync.rawValue
        ]

        let replyExpectation = expectation(description: "ReplyHandler called for requestContextSync")
        var capturedReply: [String: Any]?

        bridge.session(WCSession.default, didReceiveMessage: message) { reply in
            capturedReply = reply
            replyExpectation.fulfill()
        }

        await fulfillment(of: [replyExpectation], timeout: 2.0)

        XCTAssertEqual(capturedReply?["status"] as? String, "ok")
        guard let data = capturedReply?["pacingContext"] as? Data else {
            XCTFail("Expected pacingContext data in reply")
            return
        }

        let repliedContext = try JSONDecoder().decode(WatchPacingContext.self, from: data)
        XCTAssertEqual(repliedContext.intent.prescribedDrillTitle, "Tempo Surges")
        XCTAssertEqual(repliedContext.intent.intent, .intervals)
        XCTAssertEqual(bridge.lastPublishedContext?.intent.prescribedDrillTitle, "Tempo Surges")
    }

    func testRejectStaleLiveSnapshot() {
        let bridge = WatchCalibrationBridge.shared
        let now = Date().timeIntervalSince1970

        let staleSnapshot = WatchLiveRunSnapshot(
            schemaVersion: 1,
            phase: .running,
            location: .outdoor,
            runIntent: .adaptiveBase,
            prescribedDrillTitle: nil,
            stateTitle: "Running",
            biometricStatusLabel: "Nominal",
            biometricStatusToken: .vibrantGreen,
            filteredPaceFormatted: "5:00 /km",
            targetPaceFormatted: "5:00 /km",
            filteredHeartRateFormatted: "150 BPM",
            filteredCadenceFormatted: "170 SPM",
            elapsedTimeFormatted: "10:00",
            deviationTitle: "On Pace",
            paceGaugeNormalizedPosition: 0.5,
            targetBandLowerNormalized: 0.45,
            targetBandUpperNormalized: 0.55,
            calibrationProgress: nil,
            completedDebrief: nil,
            updatedAtEpochSeconds: now - 90.0
        )

        XCTAssertTrue(staleSnapshot.isStale(at: now))

        guard let staleData = try? JSONEncoder().encode(staleSnapshot) else {
            XCTFail("Failed to encode snapshot")
            return
        }

        bridge.handleReceivedLiveSnapshotData(staleData)

        if let current = bridge.latestWatchSnapshot {
            XCTAssertNotEqual(current.updatedAtEpochSeconds, staleSnapshot.updatedAtEpochSeconds)
        }
    }

    func testAcceptFreshLiveSnapshotAndStalenessClear() {
        let bridge = WatchCalibrationBridge.shared
        let now = Date().timeIntervalSince1970

        let freshSnapshot = WatchLiveRunSnapshot(
            schemaVersion: 1,
            phase: .running,
            location: .indoor,
            runIntent: .pushPerformance,
            prescribedDrillTitle: nil,
            stateTitle: "Running",
            biometricStatusLabel: "Nominal",
            biometricStatusToken: .vibrantGreen,
            filteredPaceFormatted: "5:10 /km",
            targetPaceFormatted: "5:15 /km",
            filteredHeartRateFormatted: "145 BPM",
            filteredCadenceFormatted: "172 SPM",
            elapsedTimeFormatted: "05:00",
            deviationTitle: "On Pace",
            paceGaugeNormalizedPosition: 0.5,
            targetBandLowerNormalized: 0.45,
            targetBandUpperNormalized: 0.55,
            calibrationProgress: nil,
            completedDebrief: nil,
            updatedAtEpochSeconds: now - 5.0
        )

        XCTAssertFalse(freshSnapshot.isStale(at: now))

        guard let freshData = try? JSONEncoder().encode(freshSnapshot) else {
            XCTFail("Failed to encode snapshot")
            return
        }

        bridge.handleReceivedLiveSnapshotData(freshData)
        XCTAssertEqual(bridge.latestWatchSnapshot?.updatedAtEpochSeconds, freshSnapshot.updatedAtEpochSeconds)

        let wasStaleEarly = bridge.refreshStalenessIfNeeded(now: Date(timeIntervalSince1970: now + 10.0))
        XCTAssertFalse(wasStaleEarly)
        XCTAssertNotNil(bridge.latestWatchSnapshot)

        let wasStaleLate = bridge.refreshStalenessIfNeeded(now: Date(timeIntervalSince1970: now + 60.0))
        XCTAssertTrue(wasStaleLate)
        XCTAssertNil(bridge.latestWatchSnapshot)
    }

    func testDismissCompletedDebrief_PreventsZombieResurrection_AndAcceptsNewerDebrief() {
        let bridge = WatchCalibrationBridge.shared
        defer {
            bridge.dismissCompletedDebrief()
            UserDefaults.standard.removeObject(forKey: "lastDismissedWatchSnapshotEpoch")
        }

        let now = Date().timeIntervalSince1970
        let debrief1 = WatchRunDebrief(
            adaptationsBullet: "Paced within +/- 4 sec/km of prescribed target.",
            efficiencyScoreBullet: "Stayed in live aerobic band for 28 minutes before recovery shift.",
            formInsightBullet: "Held steady 172 SPM turnover across the run.",
            elapsedFormatted: "32:45",
            distanceFormatted: "6.20 KM",
            averagePaceFormatted: "5:17 /km",
            averageHeartRateFormatted: "152 BPM",
            averageCadenceFormatted: "172 SPM"
        )

        let snapshot1 = WatchLiveRunSnapshot(
            schemaVersion: 1,
            phase: .completed,
            location: .outdoor,
            runIntent: .adaptiveBase,
            prescribedDrillTitle: nil,
            stateTitle: "Run Complete",
            biometricStatusLabel: "Saved to Health",
            biometricStatusToken: .vibrantGreen,
            filteredPaceFormatted: "5:17 /km",
            targetPaceFormatted: "5:15 /km",
            filteredHeartRateFormatted: "152 BPM",
            filteredCadenceFormatted: "172 SPM",
            elapsedTimeFormatted: "32:45",
            deviationTitle: "On Pace",
            paceGaugeNormalizedPosition: 0.5,
            targetBandLowerNormalized: 0.45,
            targetBandUpperNormalized: 0.55,
            calibrationProgress: nil,
            completedDebrief: debrief1,
            updatedAtEpochSeconds: now - 10.0
        )

        guard let data1 = try? JSONEncoder().encode(snapshot1) else {
            XCTFail("Failed to encode snapshot1")
            return
        }

        // Receive completed snapshot
        bridge.handleReceivedLiveSnapshotData(data1)
        XCTAssertEqual(bridge.latestWatchSnapshot?.phase, .completed)
        XCTAssertEqual(bridge.latestCompletedDebrief?.distanceFormatted, "6.20 KM")

        // Dismiss completed debrief
        bridge.dismissCompletedDebrief()
        XCTAssertNil(bridge.latestCompletedDebrief)
        XCTAssertNil(bridge.latestWatchSnapshot)
        XCTAssertEqual(
            UserDefaults.standard.double(forKey: "lastDismissedWatchSnapshotEpoch"),
            snapshot1.updatedAtEpochSeconds
        )

        // Re-delivery of the same or older completed snapshot should be ignored
        bridge.handleReceivedLiveSnapshotData(data1)
        XCTAssertNil(bridge.latestCompletedDebrief, "Zombie debrief should NOT be resurrected")
        XCTAssertNil(bridge.latestWatchSnapshot)

        // However, a newer completed snapshot (> lastDismissedEpoch) should be accepted
        let debrief2 = WatchRunDebrief(
            adaptationsBullet: "Paced within +/- 4 sec/km of prescribed target.",
            efficiencyScoreBullet: "Stayed in live aerobic band for 32 minutes before recovery shift.",
            formInsightBullet: "Held steady 174 SPM turnover across the run.",
            elapsedFormatted: "36:10",
            distanceFormatted: "7.00 KM",
            averagePaceFormatted: "5:10 /km",
            averageHeartRateFormatted: "155 BPM",
            averageCadenceFormatted: "174 SPM"
        )

        let snapshot2 = WatchLiveRunSnapshot(
            schemaVersion: 1,
            phase: .completed,
            location: .outdoor,
            runIntent: .adaptiveBase,
            prescribedDrillTitle: nil,
            stateTitle: "Run Complete",
            biometricStatusLabel: "Saved to Health",
            biometricStatusToken: .vibrantGreen,
            filteredPaceFormatted: "5:10 /km",
            targetPaceFormatted: "5:15 /km",
            filteredHeartRateFormatted: "155 BPM",
            filteredCadenceFormatted: "174 SPM",
            elapsedTimeFormatted: "36:10",
            deviationTitle: "On Pace",
            paceGaugeNormalizedPosition: 0.5,
            targetBandLowerNormalized: 0.45,
            targetBandUpperNormalized: 0.55,
            calibrationProgress: nil,
            completedDebrief: debrief2,
            updatedAtEpochSeconds: now + 5.0
        )
        guard let data2 = try? JSONEncoder().encode(snapshot2) else {
            XCTFail("Failed to encode snapshot2")
            return
        }

        bridge.handleReceivedLiveSnapshotData(data2)
        XCTAssertEqual(bridge.latestWatchSnapshot?.elapsedTimeFormatted, "36:10")
        XCTAssertEqual(bridge.latestCompletedDebrief?.distanceFormatted, "7.00 KM")
    }

    func testCompanionVoiceRelayCancelSafety() {
        let relay = CompanionVoiceRelay.shared
        let dummyUtterance = AVSpeechUtterance(string: "Test speech")

        relay.speechSynthesizer(AVSpeechSynthesizer(), didCancel: dummyUtterance)
        relay.speechSynthesizer(AVSpeechSynthesizer(), didFinish: dummyUtterance)
    }

    func testPublishContextFlattensRunBucketsAndPreservesSpecFloorAndDuration() {
        let bridge = WatchCalibrationBridge.shared
        defer {
            UserDefaults.standard.removeObject(forKey: "runnerAge")
            UserDefaults.standard.removeObject(forKey: "cachedRestingHRSamples")
        }
        UserDefaults.standard.set(30, forKey: "runnerAge")
        UserDefaults.standard.set([52.0, 54.0, 50.0], forKey: "cachedRestingHRSamples")

        let now = Date()
        let bucket1 = BucketData(
            startTime: now.addingTimeInterval(-1800),
            distanceMeters: 250.0,
            durationSeconds: 60.0,
            meanPaceSecPerKm: 240.0,
            meanCadence: 175.0,
            meanHR: 194.0
        )
        let bucket2 = BucketData(
            startTime: now.addingTimeInterval(-1740),
            distanceMeters: 250.0,
            durationSeconds: 60.0,
            meanPaceSecPerKm: 240.0,
            meanCadence: 174.0,
            meanHR: 196.0
        )
        let bucket3 = BucketData(
            startTime: now.addingTimeInterval(-1680),
            distanceMeters: 250.0,
            durationSeconds: 60.0,
            meanPaceSecPerKm: 240.0,
            meanCadence: 176.0,
            meanHR: 193.0
        )

        let run = RunRecord(
            id: UUID(),
            hkWorkoutID: UUID(),
            date: now.addingTimeInterval(-1800),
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
            buckets: [bucket1, bucket2, bucket3]
        )

        let spec = PlannedSessionSpec(
            kind: "run",
            intent: .train,
            title: "Zone 2 Easy Aerobic Base",
            minutesLow: 30,
            minutesHigh: 45,
            paceBand: "5:30 - 6:00 /km",
            hrCap: "HR: < 152 BPM",
            cadenceFloor: 162
        )

        bridge.publishContext(
            runs: [run],
            spec: spec,
            now: now
        )

        guard let context = bridge.lastPublishedContext else {
            XCTFail("Expected non-nil lastPublishedContext")
            return
        }

        XCTAssertEqual(context.profile.maxHR, 196.0)
        XCTAssertFalse(context.profile.isFallback)
        XCTAssertEqual(context.intent.targetCadenceSPM, 162)
        XCTAssertEqual(context.intent.prescribedDurationMinutes, 45)
    }

    func testPublishContextCalibratesFromPersistedRunSignatureWithoutBuckets() {
        let bridge = WatchCalibrationBridge.shared
        defer {
            UserDefaults.standard.removeObject(forKey: "runnerAge")
            UserDefaults.standard.removeObject(forKey: "cachedRestingHRSamples")
        }
        UserDefaults.standard.set(30, forKey: "runnerAge")
        UserDefaults.standard.set([52.0, 54.0, 50.0], forKey: "cachedRestingHRSamples")

        let now = Date()
        let signature = RunSignature(
            classification: "Steady Effort",
            confidence: 0.95,
            probabilities: ["Steady Effort": 0.95],
            anomalies: [],
            cadenceFloor: 162.0,
            phaseSegments: [],
            dataSource: "wrist",
            isIndoor: false,
            needsInclineReview: false,
            splits: [],
            peakHeartRateBPM: 196.0
        )

        let run = RunRecord(
            id: UUID(),
            hkWorkoutID: UUID(),
            date: now.addingTimeInterval(-1800),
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
        run.signature = signature

        let spec = PlannedSessionSpec(
            kind: "run",
            intent: .train,
            title: "Zone 2 Easy Aerobic Base",
            minutesLow: 30,
            minutesHigh: 45,
            paceBand: "5:30 - 6:00 /km",
            hrCap: "HR: < 152 BPM",
            cadenceFloor: 162
        )

        bridge.publishContext(
            runs: [run],
            spec: spec,
            now: now
        )

        guard let context = bridge.lastPublishedContext else {
            XCTFail("Expected non-nil lastPublishedContext")
            return
        }

        XCTAssertEqual(context.profile.maxHR, 196.0)
        XCTAssertFalse(context.profile.isFallback)
        XCTAssertEqual(context.intent.targetCadenceSPM, 162)
        XCTAssertEqual(context.intent.prescribedDurationMinutes, 45)
        XCTAssertEqual(context.intent.sessionPlan?.segments.count, 1)
        XCTAssertEqual(context.intent.sessionPlan?.segments.first?.role, .mainRun)
        XCTAssertEqual(context.intent.sessionPlan?.segments.first?.durationSeconds, 2700)
        XCTAssertEqual(context.intent.sessionPlan?.segments.first?.targetCadenceSPM, 162)
    }

    func testPublishContextWithoutSpecBuildsTodayUnifiedSessionPlanFromCoreAndPreservesOnWalkingUpdate() {
        let bridge = WatchCalibrationBridge.shared
        let defaults = UserDefaults.standard
        let originalGoal = defaults.object(forKey: "trainingGoal")
        let originalUseMetric = defaults.object(forKey: "useMetricSystem")
        defer {
            if let originalGoal {
                defaults.set(originalGoal, forKey: "trainingGoal")
            } else {
                defaults.removeObject(forKey: "trainingGoal")
            }
            if let originalUseMetric {
                defaults.set(originalUseMetric, forKey: "useMetricSystem")
            } else {
                defaults.removeObject(forKey: "useMetricSystem")
            }
            defaults.removeObject(forKey: "runnerAge")
            defaults.removeObject(forKey: "cachedRestingHRSamples")
        }

        defaults.set("Base Building", forKey: "trainingGoal")
        defaults.set(true, forKey: "useMetricSystem")
        defaults.removeObject(forKey: "runnerAge")
        defaults.removeObject(forKey: "cachedRestingHRSamples")

        let now = Date()
        let yesterday = now.addingTimeInterval(-86400)
        let peakBucket = BucketData(
            startTime: yesterday,
            distanceMeters: 250.0,
            durationSeconds: 60.0,
            meanPaceSecPerKm: 360.0,
            meanCadence: 162.0,
            meanHR: 192.0
        )
        let driftRun = RunRecord(
            id: UUID(),
            hkWorkoutID: UUID(),
            date: yesterday,
            totalDistanceMeters: 5000.0,
            duration: 1800.0,
            rawAvgPace: 360.0,
            rawAvgHeartRate: 155.0,
            rawAvgCadence: 162.0,
            workingAvgPace: 360.0,
            workingAvgCadence: 162.0,
            workingAvgHeartRate: 155.0,
            paceCV: 0.05,
            paceSlope: 0.0,
            percentZone4: 0.1,
            detectedTypeRaw: "Fartlek",
            buckets: [peakBucket]
        )
        driftRun.framboiseTags = ["cardiacDrift"]

        bridge.publishContext(runs: [driftRun], now: now)

        guard let context = bridge.lastPublishedContext else {
            XCTFail("Expected non-nil lastPublishedContext")
            return
        }
        guard let plan = context.intent.sessionPlan else {
            XCTFail("Expected today's unified SessionPlan to be attached")
            return
        }

        XCTAssertEqual(plan.segments.count, 2)
        XCTAssertEqual(plan.segments[0].role, .primer)
        XCTAssertEqual(plan.segments[0].title, "Cadence Pyramids")
        XCTAssertEqual(plan.segments[0].durationSeconds, 420)
        XCTAssertEqual(plan.segments[0].steps.count, 6)

        XCTAssertEqual(plan.segments[1].role, .mainRun)
        XCTAssertEqual(plan.segments[1].title, "Zone 1 Active Recovery Flush")
        XCTAssertEqual(plan.segments[1].durationSeconds, 1200)
        XCTAssertEqual(plan.segments[1].paceBandLowerSecPerKm, 420.0)
        XCTAssertEqual(plan.segments[1].paceBandUpperSecPerKm, 450.0)
        // 192.0 * 0.72 = 138.24 -> 138 BPM
        XCTAssertEqual(plan.segments[1].hrCeilingBPM, 138)
        XCTAssertEqual(plan.segments[1].zoneLabel, "Z1 <= 138")

        bridge.updateRecentWalkingMeters(4200.0)
        XCTAssertEqual(bridge.lastPublishedContext?.intent.sessionPlan, plan)
        XCTAssertEqual(bridge.lastPublishedContext?.intent.readinessHint?.recentWalkMeters48h, 4200.0)
    }

    func testPublishDrillIntentForwardsReadinessStateForModulatedPrimerPlan() {
        let bridge = WatchCalibrationBridge.shared
        let dto = DrillPrescriptionDTO(
            title: "Cadence Pyramids",
            preRunDrillId: "cadence_pyramids",
            purpose: "Form reset",
            targetCadence: "167-172",
            previousCadence: 160,
            durationMinutes: 10,
            readinessState: "acuteFatigue",
            isIndoor: false
        )

        bridge.publishDrillIntent(dto: dto)

        guard let plan = bridge.lastPublishedContext?.intent.sessionPlan else {
            XCTFail("Expected sessionPlan on drill intent")
            return
        }
        XCTAssertEqual(plan.segments.count, 1)
        XCTAssertEqual(plan.segments[0].role, .primer)
        XCTAssertEqual(plan.segments[0].durationSeconds, 420)
        XCTAssertEqual(plan.segments[0].steps.count, 6)
    }

    func testStartTodaySessionRepublishesUnifiedSessionPlanOverDrillIntentAndLaunches() async {
        let bridge = WatchCalibrationBridge.shared
        let originalHandler = bridge.startWatchAppHandler
        let defaults = UserDefaults.standard
        let originalGoal = defaults.object(forKey: "trainingGoal")
        let originalUseMetric = defaults.object(forKey: "useMetricSystem")
        defer {
            bridge.startWatchAppHandler = originalHandler
            if let originalGoal {
                defaults.set(originalGoal, forKey: "trainingGoal")
            } else {
                defaults.removeObject(forKey: "trainingGoal")
            }
            if let originalUseMetric {
                defaults.set(originalUseMetric, forKey: "useMetricSystem")
            } else {
                defaults.removeObject(forKey: "useMetricSystem")
            }
            DailyTrainingStateStore.shared.invalidate()
        }

        defaults.set("Base Building", forKey: "trainingGoal")
        defaults.set(true, forKey: "useMetricSystem")

        let capturedLocation = OSAllocatedUnfairLock<HKWorkoutSessionLocationType?>(initialState: nil)
        bridge.startWatchAppHandler = { configuration, completion in
            let location = configuration.locationType
            capturedLocation.withLock { $0 = location }
            completion(true, nil)
        }

        // Simulate user having previously opened a standalone drill
        let drillDTO = DrillPrescriptionDTO(
            title: "Strides",
            preRunDrillId: "strides",
            purpose: "Turnover",
            targetCadence: "172-176",
            previousCadence: 162,
            durationMinutes: 15,
            isIndoor: false
        )
        bridge.publishDrillIntent(dto: drillDTO)
        XCTAssertEqual(bridge.lastPublishedContext?.intent.sessionPlan?.segments.count, 1)

        let now = Date()
        let yesterday = now.addingTimeInterval(-86400)
        let peakBucket = BucketData(
            startTime: yesterday,
            distanceMeters: 250.0,
            durationSeconds: 60.0,
            meanPaceSecPerKm: 360.0,
            meanCadence: 162.0,
            meanHR: 192.0
        )
        let driftRun = RunRecord(
            id: UUID(),
            hkWorkoutID: UUID(),
            date: yesterday,
            totalDistanceMeters: 5000.0,
            duration: 1800.0,
            rawAvgPace: 360.0,
            rawAvgHeartRate: 155.0,
            rawAvgCadence: 162.0,
            workingAvgPace: 360.0,
            workingAvgCadence: 162.0,
            workingAvgHeartRate: 155.0,
            paceCV: 0.05,
            paceSlope: 0.0,
            percentZone4: 0.1,
            detectedTypeRaw: "Fartlek",
            buckets: [peakBucket]
        )
        driftRun.framboiseTags = ["cardiacDrift"]

        let result = await bridge.startTodaySession(
            runs: [driftRun],
            activeGoal: "Base Building",
            useMetric: true,
            isIndoor: true,
            now: now
        )

        XCTAssertEqual(result, .launched)
        XCTAssertEqual(capturedLocation.withLock { $0 }, .indoor)
        XCTAssertEqual(bridge.lastPublishedContext?.isIndoorPreferred, true)
        guard let plan = bridge.lastPublishedContext?.intent.sessionPlan else {
            XCTFail("Expected unified SessionPlan after startTodaySession")
            return
        }
        XCTAssertEqual(plan.segments.count, 2)
        XCTAssertEqual(plan.segments[0].role, .primer)
        XCTAssertEqual(plan.segments[0].title, "Cadence Pyramids")
        XCTAssertEqual(plan.segments[1].role, .mainRun)
        XCTAssertEqual(plan.segments[1].title, "Zone 1 Active Recovery Flush")
        XCTAssertEqual(plan.segments[1].hrCeilingBPM, 138)
        XCTAssertEqual(plan.segments[1].zoneLabel, "Z1 <= 138")
    }

    func testStartTodaySessionDoesNotLaunchOnCompletedTodayOrRestDay() async {
        let bridge = WatchCalibrationBridge.shared
        let originalHandler = bridge.startWatchAppHandler
        defer {
            bridge.startWatchAppHandler = originalHandler
            DailyTrainingStateStore.shared.invalidate()
        }

        let launchInvocationCount = OSAllocatedUnfairLock(initialState: 0)
        bridge.startWatchAppHandler = { _, completion in
            launchInvocationCount.withLock { $0 += 1 }
            completion(true, nil)
        }

        let now = Date()
        let completedRun = RunRecord(
            id: UUID(),
            hkWorkoutID: UUID(),
            date: now.addingTimeInterval(-600),
            totalDistanceMeters: 5000.0,
            duration: 1800.0,
            rawAvgPace: 360.0,
            rawAvgHeartRate: 150.0,
            rawAvgCadence: 165.0,
            workingAvgPace: 360.0,
            workingAvgCadence: 165.0,
            workingAvgHeartRate: 150.0,
            paceCV: 0.05,
            paceSlope: 0.0,
            percentZone4: 0.1,
            detectedTypeRaw: "Easy Run",
            buckets: []
        )

        let completedResult = await bridge.startTodaySession(
            runs: [completedRun],
            activeGoal: "Base Building",
            useMetric: true,
            isIndoor: false,
            now: now
        )
        if case .launched = completedResult {
            XCTFail("Expected startTodaySession not to launch on .completedToday")
        }
        XCTAssertNil(bridge.lastPublishedContext?.intent.sessionPlan)

        let restSession = PrescribedDailySession(
            targetGoal: "Base Building",
            sessionTitle: "Rest & Structural Recovery Day",
            durationBand: "Full Rest Day",
            paceBand: "No Pacing Target",
            hrCap: "HR: Rest / < 125 BPM",
            cadenceFloor: 0,
            groundedRationale: "Rest day",
            readinessStateText: "Scheduled Structural Recovery",
            primerDrillId: .recoveryJog,
            primerDrillTitle: "Rest & Mobility",
            primerTargetCadence: "Rest",
            primerWorkDescription: "Full rest",
            primerPhasesDuration: "0 min",
            isTrimmed: true,
            microcycle: [],
            mainRunDurationMinutes: 0,
            primerDurationMinutes: 0,
            intent: .fullRest,
            dayLabel: "Today",
            isToday: true
        )
        let restResult = await bridge.startTodaySession(
            runs: [],
            isIndoor: false,
            dailyState: .preRun(session: restSession),
            now: now
        )
        if case .launched = restResult {
            XCTFail("Expected startTodaySession not to launch on rest day")
        }
        XCTAssertNil(bridge.lastPublishedContext?.intent.sessionPlan)
        XCTAssertEqual(launchInvocationCount.withLock { $0 }, 0)
    }

    func testRepublishTodaySessionPlanSupportsDistressOverrideOnProvidedDailyState() {
        let bridge = WatchCalibrationBridge.shared
        defer { DailyTrainingStateStore.shared.invalidate() }

        let now = Date()
        let peakBucket = BucketData(
            startTime: now.addingTimeInterval(-86400),
            distanceMeters: 250.0,
            durationSeconds: 60.0,
            meanPaceSecPerKm: 330.0,
            meanCadence: 165.0,
            meanHR: 192.0
        )
        let run = RunRecord(
            id: UUID(),
            hkWorkoutID: UUID(),
            date: now.addingTimeInterval(-86400),
            totalDistanceMeters: 5000.0,
            duration: 1800.0,
            rawAvgPace: 330.0,
            rawAvgHeartRate: 150.0,
            rawAvgCadence: 165.0,
            workingAvgPace: 330.0,
            workingAvgCadence: 165.0,
            workingAvgHeartRate: 150.0,
            paceCV: 0.05,
            paceSlope: 0.0,
            percentZone4: 0.1,
            detectedTypeRaw: "Easy Run",
            buckets: [peakBucket]
        )

        let hardSession = PrescribedDailySession(
            targetGoal: "10K Race",
            sessionTitle: "10K Threshold Surges",
            durationBand: "45 Min",
            paceBand: "4:30–4:45/km",
            hrCap: "HR: < 170 BPM",
            cadenceFloor: 160,
            groundedRationale: "Threshold surges",
            readinessStateText: "Productive",
            primerDrillId: .tempoSurges,
            primerDrillTitle: "Tempo Surges",
            primerTargetCadence: "168-174 SPM",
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

        _ = bridge.republishTodaySessionPlan(
            runs: [run],
            isIndoorPreferred: false,
            subjectiveDistress: true,
            dailyState: .preRun(session: hardSession),
            now: now
        )

        guard let context = bridge.lastPublishedContext,
              let plan = context.intent.sessionPlan else {
            XCTFail("Expected published context and SessionPlan")
            return
        }
        XCTAssertTrue(context.intent.subjectiveDistress)
        XCTAssertEqual(plan.segments.count, 1)
        XCTAssertEqual(plan.segments[0].role, .mainRun)
        XCTAssertEqual(plan.segments[0].hrCeilingBPM, 138)
        XCTAssertEqual(plan.segments[0].zoneLabel, "Z1 <= 138")
    }

    func testPublishContextSetsIsTodayCompletedAndSummaryLabelWhenCompletedToday() {
        let bridge = WatchCalibrationBridge.shared
        let defaults = UserDefaults.standard
        let originalUseMetric = defaults.object(forKey: "useMetricSystem")
        defer {
            if let originalUseMetric {
                defaults.set(originalUseMetric, forKey: "useMetricSystem")
            } else {
                defaults.removeObject(forKey: "useMetricSystem")
            }
            DailyTrainingStateStore.shared.invalidate()
        }
        defaults.set(true, forKey: "useMetricSystem")

        let now = Date()
        let completedSnapshot = RunRecordSnapshot(
            id: UUID(),
            date: now.addingTimeInterval(-900),
            workoutType: "Easy Run",
            durationFormatted: "30:00",
            distanceFormatted: "5.53 km",
            letterGrade: "A",
            isIndoor: false
        )
        let tomorrowSession = PrescribedDailySession(
            targetGoal: "Base Building",
            sessionTitle: "Zone 2 Aerobic Base",
            durationBand: "40 Min",
            paceBand: "5:45–6:15/km",
            hrCap: "HR: < 148 BPM",
            cadenceFloor: 158,
            groundedRationale: "Consistent aerobic volume.",
            readinessStateText: "Productive",
            primerDrillId: .strides,
            primerDrillTitle: "Strides",
            primerTargetCadence: "168-174 SPM",
            primerWorkDescription: "6 x 20 sec strides",
            primerPhasesDuration: "15 min",
            isTrimmed: false,
            microcycle: [],
            mainSessionTemplateId: .zone2Run,
            mainRunDurationMinutes: 30,
            primerDurationMinutes: 10,
            intent: .train,
            dayLabel: "Tomorrow",
            isToday: false
        )

        bridge.publishContext(
            runs: [],
            now: now,
            dailyState: .completedToday(completedRun: completedSnapshot, tomorrowSession: tomorrowSession)
        )

        guard let context = bridge.lastPublishedContext else {
            XCTFail("Expected non-nil lastPublishedContext")
            return
        }
        XCTAssertTrue(context.isTodayCompleted)
        XCTAssertEqual(context.completedSummaryLabel, "5.53 km • Easy Run")
        XCTAssertNil(context.intent.sessionPlan)

        // Ensure walking update preserves completed state and summary label
        bridge.updateRecentWalkingMeters(2800.0)
        XCTAssertEqual(bridge.lastPublishedContext?.isTodayCompleted, true)
        XCTAssertEqual(bridge.lastPublishedContext?.completedSummaryLabel, "5.53 km • Easy Run")
    }

    func testColdWakePersistedContextRestorationAndMacroProfileHydration() throws {
        let bridge = WatchCalibrationBridge.shared
        let suiteName = "com.runalyst.tests.watchbridge.\(UUID().uuidString)"
        guard let testDefaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to allocate isolated UserDefaults suite")
            return
        }
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let now = Date()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        let todayString = AthleteCalibrationCore.formatDayString(date: now, calendar: calendar)

        let calibratedProfile = AthleteCalibrationProfile(
            maxHR: 192.0,
            restingHR: 52.0,
            powerToHRTopQuartile: 1.62,
            isFallback: false
        )
        let plan = SessionPlanCore.makePlan(
            spec: PlannedSessionSpec(
                kind: "run",
                intent: .train,
                title: "10K Threshold Surges",
                minutesLow: 35,
                minutesHigh: 35,
                paceBand: "6:15–6:30/km",
                hrCap: "HR: < 165 BPM",
                cadenceFloor: 155,
                primerTitle: "Cadence Pyramids"
            ),
            profile: calibratedProfile,
            primerDurationMinutes: 10,
            mainRunDurationMinutes: 35,
            location: .indoor
        )
        let persisted = WatchPacingContext(
            profile: calibratedProfile,
            intent: PacingSessionIntent(
                targetPaceSecondsPerKm: 375,
                intent: .tempo,
                validForDay: todayString,
                prescribedDrillTitle: "Cadence Pyramids",
                prescribedDrillId: "cadencePyramids",
                targetCadenceSPM: 155,
                prescribedDurationMinutes: 35,
                sessionPlan: plan
            ),
            isIndoorPreferred: true,
            useMetricSystem: true,
            watchVoiceCuesEnabled: true,
            isTodayCompleted: true,
            completedSummaryLabel: "5.75 km • Tempo Run"
        )

        bridge.persistContext(persisted, to: testDefaults)
        let restored = bridge.restorePersistedContext(from: testDefaults)
        XCTAssertEqual(restored?.profile.isFallback, false)
        XCTAssertEqual(restored?.isTodayCompleted, true)
        XCTAssertEqual(restored?.completedSummaryLabel, "5.75 km • Tempo Run")
        XCTAssertEqual(restored?.intent.sessionPlan?.segments.count, 2)

        let hydratedFromPersisted = bridge.hydrateContextFromPersistedState(
            isIndoorPreferred: true,
            now: now,
            defaults: testDefaults
        )
        XCTAssertFalse(hydratedFromPersisted.profile.isFallback)
        XCTAssertEqual(hydratedFromPersisted.profile.maxHR, 192.0)
        XCTAssertTrue(hydratedFromPersisted.isTodayCompleted)
        XCTAssertEqual(hydratedFromPersisted.completedSummaryLabel, "5.75 km • Tempo Run")
        XCTAssertEqual(hydratedFromPersisted.intent.sessionPlan?.segments.last?.steps.count, 10)

        // When no persisted WatchPacingContext exists, hydrate from MacroProfile instead of fallbackProfile
        testDefaults.removeObject(forKey: WatchCalibrationBridge.persistedContextKey)
        let macro = MacroProfile(
            acwr: 1.12,
            acuteLoad: 210.0,
            chronicWeeklyLoad: 188.0,
            baselinePace: 375.0,
            baselineHR: 152.0,
            baselineCadence: 154.0,
            baselineEfficiencyFactor: 1.52,
            updatedAt: now
        )
        let macroData = try JSONEncoder().encode(macro)
        testDefaults.set(macroData, forKey: MacroProfile.storageKey)
        testDefaults.set([51.0, 53.0], forKey: "cachedRestingHRSamples")

        let hydratedFromMacro = bridge.hydrateContextFromPersistedState(
            isIndoorPreferred: true,
            now: now,
            defaults: testDefaults
        )
        XCTAssertFalse(hydratedFromMacro.profile.isFallback)
        XCTAssertGreaterThan(hydratedFromMacro.profile.maxHR, 180.0)
        XCTAssertEqual(hydratedFromMacro.profile.restingHR, 52.0)
        XCTAssertTrue(hydratedFromMacro.isTodayCompleted)
        XCTAssertEqual(hydratedFromMacro.intent.targetPaceSecondsPerKm, 375)
    }

    func testSubjectiveFatigueOverrideTodayPropagatesToWatchIntent() {
        let bridge = WatchCalibrationBridge.shared
        let now = Date()
        UserDefaults.standard.set(true, forKey: "subjectiveFatigueOverrideToday")
        defer {
            UserDefaults.standard.removeObject(forKey: "subjectiveFatigueOverrideToday")
            DailyTrainingStateStore.shared.invalidate()
        }

        let completedRun = RunRecord(
            id: UUID(),
            hkWorkoutID: UUID(),
            date: now.addingTimeInterval(-600),
            totalDistanceMeters: 5000.0,
            duration: 1800.0,
            rawAvgPace: 360.0,
            rawAvgHeartRate: 146.0,
            rawAvgCadence: 150.0,
            workingAvgPace: 360.0,
            workingAvgCadence: 150.0,
            workingAvgHeartRate: 146.0,
            paceCV: 0.04,
            paceSlope: 0.0,
            percentZone4: 0.0,
            detectedTypeRaw: "Easy Run",
            buckets: []
        )

        bridge.publishContext(runs: [completedRun], now: now)
        XCTAssertEqual(bridge.lastPublishedContext?.intent.subjectiveDistress, true)
    }
}
