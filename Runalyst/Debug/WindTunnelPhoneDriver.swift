#if DEBUG
import Foundation
import OSLog
import RunalystCore
import SwiftData

private let logger = Logger(subsystem: "com.runalyzer.Runalyzer", category: "WindTunnelPhone")

/// `#if DEBUG`-only iPhone driver that seeds scenario history, monitors real `WCSession` live snapshots,
/// ingests completed virtual workouts through `HealthKitManager`/`FramboiseEngine`/`RunAnalyzerActor`,
/// and exports `Documents/wind_tunnel_report.json` graded by `WindTunnelEvaluator`.
@MainActor
public final class WindTunnelPhoneDriver {
    public static let shared = WindTunnelPhoneDriver()

    nonisolated private static func configValue(envKey: String, defaultsKey: String) -> String? {
        if let envVal = ProcessInfo.processInfo.environment[envKey]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !envVal.isEmpty {
            return envVal
        }
        if let defVal = UserDefaults.standard.string(forKey: defaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !defVal.isEmpty {
            return defVal
        }
        return nil
    }

    nonisolated public static var isActive: Bool {
        configValue(envKey: "RUNALYST_WIND_TUNNEL_SCENARIO", defaultsKey: "windTunnelScenario") != nil
    }

    private var modelContext: ModelContext?
    private var activeScenario: WindTunnelScenario?
    private var activeSeed: UInt64 = 42
    private var activeTimeScale: Double = 20.0
    private var bootstrapWallStart: Date = Date()
    private var hasBootstrapped = false
    private var completedRunKeys: Set<String> = []

    // Live snapshot telemetry collected via real WCSession
    private var liveSnapshotCount: Int = 0
    private var observedHeaderTitlesDuringMain: [String] = []
    private var observedDeviationTitles: [String] = []
    private var completedDebriefCadence: String?
    private var completedTrackAccessibilitySummary: String?
    private var todayPrescribedSessionTitle: String?
    private var todayDowngradedForStrain: Bool?

    private init() {}

    public func bootstrapIfNeeded(modelContext: ModelContext) async {
        guard !hasBootstrapped else { return }
        guard let scenarioId = Self.configValue(
            envKey: "RUNALYST_WIND_TUNNEL_SCENARIO",
            defaultsKey: "windTunnelScenario"
        ) else {
            return
        }
        hasBootstrapped = true
        self.modelContext = modelContext
        self.bootstrapWallStart = Date()

        guard let scenario = WindTunnelScenarioCatalog.scenario(id: scenarioId) else {
            logger.error("WindTunnelPhoneDriver: unknown scenario '\(scenarioId)'")
            return
        }

        let rawScaleStr = Self.configValue(
            envKey: "RUNALYST_WIND_TUNNEL_TIME_SCALE",
            defaultsKey: "windTunnelTimeScale"
        ) ?? "20.0"
        let rawScale = Double(rawScaleStr) ?? 20.0
        self.activeTimeScale = max(1.0, min(60.0, rawScale))
        let seedStr = Self.configValue(
            envKey: "RUNALYST_WIND_TUNNEL_SEED",
            defaultsKey: "windTunnelSeed"
        ) ?? "42"
        self.activeSeed = UInt64(seedStr) ?? 42
        self.activeScenario = scenario

        clearPreviousReport()
        WatchCalibrationBridge.shared.clearPersistedContext()
        seedHistory(for: scenario, in: modelContext)
        configureUserDefaults(for: scenario)
        DailyTrainingStateStore.shared.invalidate()

        let allRuns = fetchAllRuns(in: modelContext)
        let dailyState = SessionSynthesisEngine.evaluateDailyState(
            runRecords: allRuns,
            activeGoal: scenario.runnerProfile.trainingGoal,
            experienceLevel: "Intermediate",
            useMetric: true,
            userHeightCm: scenario.runnerProfile.heightCm,
            subjectiveDistress: false,
            isIndoorPreferred: scenario.environment.isIndoor,
            forceWatchTransfer: true,
            now: Date()
        )
        let session = dailyState.activeSession
        self.todayPrescribedSessionTitle = session.sessionTitle
        self.todayDowngradedForStrain = session.isTrimmed || session.intent != .train

        WatchCalibrationBridge.shared.publishContext(
            runs: allRuns,
            age: scenario.runnerProfile.age,
            spec: session.toPlannedSessionSpec(),
            subjectiveDistress: false,
            now: Date(),
            isIndoorPreferred: scenario.environment.isIndoor,
            dailyState: dailyState,
            forceTransfer: true
        )
        logger.info("WindTunnelPhoneDriver: bootstrapped scenario=\(scenario.id) runs=\(allRuns.count) today='\(session.sessionTitle)'")
    }

    public func recordLiveSnapshot(_ snapshot: WatchLiveRunSnapshot) {
        guard Self.isActive,
              hasBootstrapped,
              snapshot.updatedAtEpochSeconds >= bootstrapWallStart.timeIntervalSince1970 else {
            return
        }
        liveSnapshotCount += 1

        if snapshot.phase == .completed {
            if let cadence = snapshot.completedDebrief?.averageCadenceFormatted {
                completedDebriefCadence = cadence
            }
            if let summary = snapshot.trackSnapshot?.accessibilitySummary {
                completedTrackAccessibilitySummary = summary
            }
            return
        }

        let isMainRunSnapshot: Bool = {
            if let idx = snapshot.segmentIndexLabel, idx.hasPrefix("2/") {
                return true
            }
            if let scenario = activeScenario, !scenario.segments.contains(where: { $0.role == .primer }) {
                return true
            }
            return false
        }()

        if isMainRunSnapshot {
            let header = snapshot.headerTitle
            if !header.isEmpty && !observedHeaderTitlesDuringMain.contains(header) {
                observedHeaderTitlesDuringMain.append(header)
            }
        }

        let deviation = snapshot.deviationTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !deviation.isEmpty && deviation != "--" && !observedDeviationTitles.contains(deviation) {
            observedDeviationTitles.append(deviation)
        }
    }

    public func handleCompletedWorkoutData(_ data: Data) async {
        guard Self.isActive, hasBootstrapped else { return }
        guard let dto = try? JSONDecoder().decode(WindTunnelCompletedWorkoutDTO.self, from: data) else {
            logger.error("WindTunnelPhoneDriver: failed to decode WindTunnelCompletedWorkoutDTO")
            return
        }
        guard let context = modelContext,
              let scenario = activeScenario,
              dto.scenarioId == scenario.id,
              dto.startDateEpoch >= bootstrapWallStart.timeIntervalSince1970 else {
            logger.info("WindTunnelPhoneDriver: ignoring stale/mismatched DTO '\(dto.scenarioId)'")
            return
        }
        let dedupeKey = "\(dto.scenarioId)_\(dto.seed)"
        guard !completedRunKeys.contains(dedupeKey) else { return }
        completedRunKeys.insert(dedupeKey)

        let startDate = Date(timeIntervalSince1970: dto.startDateEpoch)
        let endDate = Date(timeIntervalSince1970: dto.endDateEpoch)
        let bucketData = dto.buckets.map { BucketData(from: $0) }

        let avgHR = average(dto.buckets.map(\.heartRateBPM).filter { $0 > 0 })
        let avgCadence = average(dto.buckets.map(\.cadenceSPM).filter { $0 > 0 })
        let vos = dto.buckets.compactMap(\.verticalOscillationCm).filter { $0 > 0 }
        let strides = dto.buckets.compactMap(\.strideLengthMeters).filter { $0 > 0 }

        let primerOverride: WorkoutBridge.PrimerSegmentMetadata? = {
            guard let endOffset = dto.primerSegmentEndOffsetSeconds, endOffset > 0 else { return nil }
            let resolvedId = dto.primerDrillId.flatMap { PreRunDrillId.resolve(from: $0) }
            return WorkoutBridge.PrimerSegmentMetadata(
                endOffsetSeconds: endOffset,
                drillId: resolvedId,
                rawDrillId: dto.primerDrillId,
                drillTitle: resolvedId?.title,
                targetCadence: dto.primerTargetCadence
            )
        }()

        let existingRuns = fetchAllRuns(in: context)
        let priorRunData: [HealthKitManager.RunBaselineData] = existingRuns
            .filter { !$0.isDeleted && $0.modelContext != nil }
            .map {
                HealthKitManager.RunBaselineData(
                    date: $0.date,
                    pace: $0.workingAvgPace > 0 ? $0.workingAvgPace : $0.rawAvgPace,
                    hr: $0.workingAvgHeartRate > 0 ? $0.workingAvgHeartRate : $0.rawAvgHeartRate,
                    cadence: $0.workingAvgCadence > 0 ? $0.workingAvgCadence : $0.rawAvgCadence,
                    duration: $0.duration,
                    isPrescribedDrill: $0.isPrimerWorkout
                )
            }

        let engine = FramboiseEngine()
        let hkID = UUID()
        do {
            let recordDTO = try await HealthKitManager.shared.extractRunRecord(
                fromPrebuiltBuckets: bucketData,
                duration: dto.totalDurationSeconds,
                distance: dto.totalDistanceMeters,
                rawAvgHeartRate: avgHR,
                rawAvgCadence: avgCadence,
                rawAvgOscillation: vos.isEmpty ? nil : average(vos),
                rawAvgStride: strides.isEmpty ? nil : average(strides),
                isIndoor: dto.isIndoor,
                isGymKitMachine: false,
                dataSource: dto.hasFootpod ? "footpod" : "wrist",
                workoutStartDate: startDate,
                workoutEndDate: endDate,
                hkWorkoutID: hkID,
                primerSegmentOverride: primerOverride,
                workout: nil,
                engine: engine,
                priorRuns: priorRunData
            )

            let newRun = RunRecord(
                hkWorkoutID: recordDTO.hkWorkoutID,
                date: recordDTO.date,
                totalDistanceMeters: recordDTO.totalDistanceMeters,
                duration: recordDTO.duration,
                rawAvgPace: recordDTO.rawAvgPace,
                rawAvgHeartRate: recordDTO.rawAvgHeartRate,
                rawAvgCadence: recordDTO.rawAvgCadence,
                workingAvgPace: recordDTO.workingAvgPace,
                workingAvgCadence: recordDTO.workingAvgCadence,
                workingAvgHeartRate: recordDTO.workingAvgHeartRate,
                workingAvgVerticalOscillation: recordDTO.workingAvgVerticalOscillation,
                rawAvgVerticalOscillation: recordDTO.rawAvgVerticalOscillation,
                rawAvgStrideLength: recordDTO.rawAvgStrideLength,
                workingAvgStrideLength: recordDTO.workingAvgStrideLength,
                workingDistanceMeters: recordDTO.workingDistanceMeters,
                workingDurationSeconds: recordDTO.workingDurationSeconds,
                isIndoor: recordDTO.isIndoor ?? false,
                paceCV: recordDTO.paceCV,
                paceSlope: recordDTO.paceSlope,
                percentZone4: recordDTO.percentZone4,
                detectedTypeRaw: recordDTO.detectedTypeRaw.isEmpty ? "Steady Effort" : recordDTO.detectedTypeRaw,
                framboiseTags: recordDTO.framboiseTags,
                dataSourceRaw: recordDTO.dataSourceRaw,
                classificationConfidence: recordDTO.classificationConfidence,
                classificationProbabilitiesData: recordDTO.classificationProbabilitiesData,
                hrCV: recordDTO.hrCV,
                cadenceSlope: recordDTO.cadenceSlope,
                needsInclineReview: recordDTO.needsInclineReview,
                runSignatureData: recordDTO.runSignatureData,
                ambientTemperatureCelsius: recordDTO.ambientTemperatureCelsius,
                ambientHumidity: recordDTO.ambientHumidity,
                classificationProvenanceRaw: recordDTO.classificationProvenanceRaw,
                primerSegmentEndOffsetSeconds: recordDTO.primerSegmentEndOffsetSeconds
            )
            context.insert(newRun)
            try? context.save()

            var promptCadenceContext: String?
            var promptDirectiveContext: String?
            if #available(iOS 26.0, *) {
                let analyzer = RunAnalyzerActor(modelContainer: context.container)
                if let contexts = await analyzer.deterministicPromptContexts(for: newRun.persistentModelID) {
                    promptCadenceContext = contexts.cadenceContext
                    promptDirectiveContext = contexts.directiveContext
                }
            }

            let lastPhaseEnd = newRun.signature?.phaseSegments.map(\.endSeconds).max() ?? 0.0
            let repCount = extractPrimerRepCount(from: newRun.framboiseTags)

            let observed = WindTunnelObservedRun(
                scenarioId: scenario.id,
                detectedType: newRun.detectedTypeRaw,
                classificationProvenance: newRun.classificationProvenanceRaw,
                workingDurationSeconds: newRun.workingDurationSeconds ?? newRun.duration,
                workingDistanceMeters: newRun.workingDistanceMeters ?? newRun.totalDistanceMeters,
                totalDurationSeconds: newRun.duration,
                totalDistanceMeters: newRun.totalDistanceMeters,
                lastPhaseEndOffsetSeconds: lastPhaseEnd,
                needsInclineReview: newRun.needsInclineReview ?? false,
                framboiseTags: newRun.framboiseTags,
                primerRepCount: repCount,
                liveSnapshotCount: liveSnapshotCount,
                observedHeaderTitlesDuringMain: observedHeaderTitlesDuringMain,
                observedDeviationTitles: observedDeviationTitles,
                completedDebriefCadence: completedDebriefCadence,
                completedTrackAccessibilitySummary: completedTrackAccessibilitySummary,
                todayPrescribedSessionTitle: todayPrescribedSessionTitle,
                todayDowngradedForStrain: todayDowngradedForStrain,
                promptCadenceContext: promptCadenceContext,
                promptDirectiveContext: promptDirectiveContext
            )

            let formatter = ISO8601DateFormatter()
            let report = WindTunnelEvaluator.evaluate(
                observed: observed,
                oracle: scenario.oracle,
                scenarioId: scenario.id,
                seed: activeSeed,
                timeScale: activeTimeScale,
                wallClockSeconds: Date().timeIntervalSince(bootstrapWallStart),
                generatedAtISO8601: formatter.string(from: Date())
            )
            writeReport(report)
            logger.info("WindTunnelPhoneDriver: exported report passed=\(report.passed) assertions=\(report.assertions.count)")
        } catch {
            logger.error("WindTunnelPhoneDriver: ingestion error \(error.localizedDescription)")
        }
    }

    // MARK: - Helpers

    private func seedHistory(for scenario: WindTunnelScenario, in context: ModelContext) {
        if let existing = try? context.fetch(FetchDescriptor<RunRecord>()) {
            for run in existing {
                context.delete(run)
            }
        }
        let now = Date()
        for spec in scenario.historySeedSpecs {
            let date = now.addingTimeInterval(-Double(spec.daysAgo) * 86400.0)
            var tags: [String] = []
            if spec.hadCardiacDrift { tags.append("cardiacDrift") }
            if spec.hadCadenceFade { tags.append("cadenceFade") }
            let run = RunRecord(
                hkWorkoutID: UUID(),
                date: date,
                totalDistanceMeters: spec.distanceMeters,
                duration: spec.durationSeconds,
                rawAvgPace: spec.workingAvgPaceSecPerKm,
                rawAvgHeartRate: spec.workingAvgHeartRateBPM,
                rawAvgCadence: spec.workingAvgCadenceSPM,
                workingAvgPace: spec.workingAvgPaceSecPerKm,
                workingAvgCadence: spec.workingAvgCadenceSPM,
                workingAvgHeartRate: spec.workingAvgHeartRateBPM,
                workingAvgVerticalOscillation: spec.verticalOscillationCm,
                rawAvgVerticalOscillation: spec.verticalOscillationCm,
                workingDistanceMeters: spec.distanceMeters,
                workingDurationSeconds: spec.durationSeconds,
                isIndoor: spec.isIndoor,
                paceCV: 0.05,
                paceSlope: 0.0,
                percentZone4: spec.percentZone4,
                detectedTypeRaw: spec.detectedType,
                framboiseTags: tags,
                dataSourceRaw: "wrist",
                classificationConfidence: 0.95,
                classificationProvenanceRaw: ClassificationProvenance.inferred.rawValue
            )
            context.insert(run)
        }
        try? context.save()
    }

    private func configureUserDefaults(for scenario: WindTunnelScenario) {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "lastDismissedWatchSnapshotEpoch")
        defaults.set(true, forKey: "hasCompletedOnboarding")
        defaults.set(true, forKey: "hasCompletedOnboardingAssessment")
        defaults.set(true, forKey: "useMetricSystem")
        defaults.set(scenario.runnerProfile.age, forKey: "runnerAge")
        defaults.set(scenario.runnerProfile.heightCm, forKey: "userHeightCm")
        defaults.set(scenario.runnerProfile.trainingGoal, forKey: "trainingGoal")
        defaults.set(scenario.environment.isIndoor, forKey: "preferredWorkoutIsIndoor")
    }

    private func fetchAllRuns(in context: ModelContext) -> [RunRecord] {
        (try? context.fetch(FetchDescriptor<RunRecord>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
    }

    private func extractPrimerRepCount(from tags: [String]) -> Int {
        guard let raw = tags.first(where: { $0.hasPrefix("drillIntervals:") }) else { return 0 }
        let suffix = raw.replacingOccurrences(of: "drillIntervals:", with: "")
        let parts = suffix.split(separator: "/")
        if parts.count == 2, let total = Int(parts[1]) {
            return total
        }
        return 0
    }

    private func reportURL() -> URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("wind_tunnel_report.json")
    }

    private func clearPreviousReport() {
        guard let url = reportURL() else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func writeReport(_ report: WindTunnelReport) {
        guard let url = reportURL() else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(report) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func average(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0.0 }
        return values.reduce(0.0, +) / Double(values.count)
    }
}
#endif
