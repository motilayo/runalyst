import Foundation

// MARK: - Wind Tunnel Oracle, Observed Outputs & Grading

/// Ground-truth answer key used by `WindTunnelEvaluator` to grade a Wind Tunnel scenario.
public struct WindTunnelOracle: Codable, Sendable, Equatable {
    public let expectedClassifications: [String]?
    public let minWorkingDurationSeconds: Double?
    public let maxWorkingDurationSeconds: Double?
    public let expectedMinPhaseEndOffsetSeconds: Double?
    public let expectedInclineReviewFlag: Bool?
    public let expectedTargetCadenceTag: String?
    public let expectedMinPrimerRepCount: Int?
    public let expectedHeaderTitleDuringMain: String?
    public let forbiddenLiveDeviationTitles: [String]
    public let expectedTodayDowngraded: Bool?
    public let prohibitedPromptSubstrings: [String]
    public let expectedMinLiveSnapshots: Int

    public init(
        expectedClassifications: [String]? = nil,
        minWorkingDurationSeconds: Double? = nil,
        maxWorkingDurationSeconds: Double? = nil,
        expectedMinPhaseEndOffsetSeconds: Double? = nil,
        expectedInclineReviewFlag: Bool? = nil,
        expectedTargetCadenceTag: String? = nil,
        expectedMinPrimerRepCount: Int? = nil,
        expectedHeaderTitleDuringMain: String? = nil,
        forbiddenLiveDeviationTitles: [String] = [],
        expectedTodayDowngraded: Bool? = nil,
        prohibitedPromptSubstrings: [String] = [],
        expectedMinLiveSnapshots: Int = 3
    ) {
        self.expectedClassifications = expectedClassifications
        self.minWorkingDurationSeconds = minWorkingDurationSeconds
        self.maxWorkingDurationSeconds = maxWorkingDurationSeconds
        self.expectedMinPhaseEndOffsetSeconds = expectedMinPhaseEndOffsetSeconds
        self.expectedInclineReviewFlag = expectedInclineReviewFlag
        self.expectedTargetCadenceTag = expectedTargetCadenceTag
        self.expectedMinPrimerRepCount = expectedMinPrimerRepCount
        self.expectedHeaderTitleDuringMain = expectedHeaderTitleDuringMain
        self.forbiddenLiveDeviationTitles = forbiddenLiveDeviationTitles
        self.expectedTodayDowngraded = expectedTodayDowngraded
        self.prohibitedPromptSubstrings = prohibitedPromptSubstrings
        self.expectedMinLiveSnapshots = expectedMinLiveSnapshots
    }
}

/// Observed execution telemetry collected from Watch + iPhone during a Wind Tunnel run.
public struct WindTunnelObservedRun: Codable, Sendable, Equatable {
    public let scenarioId: String
    public let detectedType: String
    public let classificationProvenance: String?
    public let workingDurationSeconds: Double
    public let workingDistanceMeters: Double
    public let totalDurationSeconds: Double
    public let totalDistanceMeters: Double
    public let lastPhaseEndOffsetSeconds: Double
    public let needsInclineReview: Bool
    public let framboiseTags: [String]
    public let primerRepCount: Int
    public let liveSnapshotCount: Int
    public let observedHeaderTitlesDuringMain: [String]
    public let observedDeviationTitles: [String]
    public let completedDebriefCadence: String?
    public let completedTrackAccessibilitySummary: String?
    public let todayPrescribedSessionTitle: String?
    public let todayDowngradedForStrain: Bool?
    public let promptCadenceContext: String?
    public let promptDirectiveContext: String?

    public init(
        scenarioId: String,
        detectedType: String,
        classificationProvenance: String? = nil,
        workingDurationSeconds: Double,
        workingDistanceMeters: Double,
        totalDurationSeconds: Double,
        totalDistanceMeters: Double,
        lastPhaseEndOffsetSeconds: Double,
        needsInclineReview: Bool,
        framboiseTags: [String],
        primerRepCount: Int,
        liveSnapshotCount: Int,
        observedHeaderTitlesDuringMain: [String] = [],
        observedDeviationTitles: [String] = [],
        completedDebriefCadence: String? = nil,
        completedTrackAccessibilitySummary: String? = nil,
        todayPrescribedSessionTitle: String? = nil,
        todayDowngradedForStrain: Bool? = nil,
        promptCadenceContext: String? = nil,
        promptDirectiveContext: String? = nil
    ) {
        self.scenarioId = scenarioId
        self.detectedType = detectedType
        self.classificationProvenance = classificationProvenance
        self.workingDurationSeconds = workingDurationSeconds
        self.workingDistanceMeters = workingDistanceMeters
        self.totalDurationSeconds = totalDurationSeconds
        self.totalDistanceMeters = totalDistanceMeters
        self.lastPhaseEndOffsetSeconds = lastPhaseEndOffsetSeconds
        self.needsInclineReview = needsInclineReview
        self.framboiseTags = framboiseTags
        self.primerRepCount = primerRepCount
        self.liveSnapshotCount = liveSnapshotCount
        self.observedHeaderTitlesDuringMain = observedHeaderTitlesDuringMain
        self.observedDeviationTitles = observedDeviationTitles
        self.completedDebriefCadence = completedDebriefCadence
        self.completedTrackAccessibilitySummary = completedTrackAccessibilitySummary
        self.todayPrescribedSessionTitle = todayPrescribedSessionTitle
        self.todayDowngradedForStrain = todayDowngradedForStrain
        self.promptCadenceContext = promptCadenceContext
        self.promptDirectiveContext = promptDirectiveContext
    }
}

/// Single evaluated oracle assertion result.
public struct WindTunnelAssertionResult: Codable, Sendable, Equatable {
    public let name: String
    public let passed: Bool
    public let expected: String
    public let actual: String

    public init(name: String, passed: Bool, expected: String, actual: String) {
        self.name = name
        self.passed = passed
        self.expected = expected
        self.actual = actual
    }
}

/// Final graded report exported by `WindTunnelPhoneDriver` to `Documents/wind_tunnel_report.json`.
public struct WindTunnelReport: Codable, Sendable, Equatable {
    public let scenarioId: String
    public let seed: UInt64
    public let timeScale: Double
    public let passed: Bool
    public let wallClockSeconds: Double
    public let assertions: [WindTunnelAssertionResult]
    public let observed: WindTunnelObservedRun
    public let generatedAtISO8601: String

    public init(
        scenarioId: String,
        seed: UInt64,
        timeScale: Double,
        passed: Bool,
        wallClockSeconds: Double,
        assertions: [WindTunnelAssertionResult],
        observed: WindTunnelObservedRun,
        generatedAtISO8601: String
    ) {
        self.scenarioId = scenarioId
        self.seed = seed
        self.timeScale = timeScale
        self.passed = passed
        self.wallClockSeconds = wallClockSeconds
        self.assertions = assertions
        self.observed = observed
        self.generatedAtISO8601 = generatedAtISO8601
    }
}

/// Codable completed workout transfer payload sent over `WCSession` from Watch to iPhone in `#if DEBUG` Wind Tunnel runs.
public struct WindTunnelCompletedWorkoutDTO: Codable, Sendable, Equatable {
    public let scenarioId: String
    public let seed: UInt64
    public let startDateEpoch: TimeInterval
    public let endDateEpoch: TimeInterval
    public let totalDistanceMeters: Double
    public let totalDurationSeconds: TimeInterval
    public let isIndoor: Bool
    public let hasFootpod: Bool
    public let primerSegmentEndOffsetSeconds: TimeInterval?
    public let primerDrillId: String?
    public let primerTargetCadence: String?
    public let buckets: [TelemetryBucket]

    public init(
        scenarioId: String,
        seed: UInt64,
        startDateEpoch: TimeInterval,
        endDateEpoch: TimeInterval,
        totalDistanceMeters: Double,
        totalDurationSeconds: TimeInterval,
        isIndoor: Bool,
        hasFootpod: Bool,
        primerSegmentEndOffsetSeconds: TimeInterval?,
        primerDrillId: String?,
        primerTargetCadence: String?,
        buckets: [TelemetryBucket]
    ) {
        self.scenarioId = scenarioId
        self.seed = seed
        self.startDateEpoch = startDateEpoch
        self.endDateEpoch = endDateEpoch
        self.totalDistanceMeters = totalDistanceMeters
        self.totalDurationSeconds = totalDurationSeconds
        self.isIndoor = isIndoor
        self.hasFootpod = hasFootpod
        self.primerSegmentEndOffsetSeconds = primerSegmentEndOffsetSeconds
        self.primerDrillId = primerDrillId
        self.primerTargetCadence = primerTargetCadence
        self.buckets = buckets
    }
}

/// Deterministic evaluator comparing observed run outputs against scenario oracle rules.
public enum WindTunnelEvaluator {

    public static func evaluate(
        observed: WindTunnelObservedRun,
        oracle: WindTunnelOracle,
        scenarioId: String,
        seed: UInt64,
        timeScale: Double,
        wallClockSeconds: Double,
        generatedAtISO8601: String
    ) -> WindTunnelReport {
        var assertions: [WindTunnelAssertionResult] = []

        assertions.append(
            WindTunnelAssertionResult(
                name: "live_snapshots_received",
                passed: observed.liveSnapshotCount >= oracle.expectedMinLiveSnapshots,
                expected: ">= \(oracle.expectedMinLiveSnapshots)",
                actual: "\(observed.liveSnapshotCount)"
            )
        )

        if let expectedTypes = oracle.expectedClassifications {
            assertions.append(
                WindTunnelAssertionResult(
                    name: "classification",
                    passed: expectedTypes.contains(observed.detectedType),
                    expected: expectedTypes.joined(separator: " | "),
                    actual: observed.detectedType
                )
            )
        }

        if let minWork = oracle.minWorkingDurationSeconds {
            assertions.append(
                WindTunnelAssertionResult(
                    name: "min_working_duration_seconds",
                    passed: observed.workingDurationSeconds >= minWork,
                    expected: ">= \(Int(minWork))s",
                    actual: "\(Int(observed.workingDurationSeconds.rounded()))s"
                )
            )
        }

        if let maxWork = oracle.maxWorkingDurationSeconds {
            assertions.append(
                WindTunnelAssertionResult(
                    name: "max_working_duration_seconds",
                    passed: observed.workingDurationSeconds <= maxWork,
                    expected: "<= \(Int(maxWork))s",
                    actual: "\(Int(observed.workingDurationSeconds.rounded()))s"
                )
            )
        }

        if let minPhaseEnd = oracle.expectedMinPhaseEndOffsetSeconds {
            assertions.append(
                WindTunnelAssertionResult(
                    name: "min_phase_end_offset_seconds",
                    passed: observed.lastPhaseEndOffsetSeconds >= minPhaseEnd,
                    expected: ">= \(Int(minPhaseEnd))s",
                    actual: "\(Int(observed.lastPhaseEndOffsetSeconds.rounded()))s"
                )
            )
        }

        if let expectedIncline = oracle.expectedInclineReviewFlag {
            assertions.append(
                WindTunnelAssertionResult(
                    name: "needs_incline_review",
                    passed: observed.needsInclineReview == expectedIncline,
                    expected: "\(expectedIncline)",
                    actual: "\(observed.needsInclineReview)"
                )
            )
        }

        if let expectedTag = oracle.expectedTargetCadenceTag {
            let hasTag = observed.framboiseTags.contains(expectedTag)
            assertions.append(
                WindTunnelAssertionResult(
                    name: "target_cadence_tag",
                    passed: hasTag,
                    expected: expectedTag,
                    actual: observed.framboiseTags.filter { $0.hasPrefix("drillTarget:") }.joined(separator: ",")
                )
            )
        }

        if let minReps = oracle.expectedMinPrimerRepCount {
            assertions.append(
                WindTunnelAssertionResult(
                    name: "primer_rep_count",
                    passed: observed.primerRepCount >= minReps,
                    expected: ">= \(minReps)",
                    actual: "\(observed.primerRepCount)"
                )
            )
        }

        if let expectedHeader = oracle.expectedHeaderTitleDuringMain {
            let matched = observed.observedHeaderTitlesDuringMain.contains(expectedHeader)
            assertions.append(
                WindTunnelAssertionResult(
                    name: "main_run_header_title",
                    passed: matched,
                    expected: expectedHeader,
                    actual: observed.observedHeaderTitlesDuringMain.joined(separator: " | ")
                )
            )
        }

        if !oracle.forbiddenLiveDeviationTitles.isEmpty {
            let hits = observed.observedDeviationTitles.filter { title in
                oracle.forbiddenLiveDeviationTitles.contains(title)
            }
            assertions.append(
                WindTunnelAssertionResult(
                    name: "forbidden_live_deviation_titles",
                    passed: hits.isEmpty,
                    expected: "none of [\(oracle.forbiddenLiveDeviationTitles.joined(separator: ", "))]",
                    actual: hits.isEmpty ? "clean" : hits.joined(separator: ", ")
                )
            )
        }

        if let expectedDowngrade = oracle.expectedTodayDowngraded,
           let actualDowngrade = observed.todayDowngradedForStrain {
            assertions.append(
                WindTunnelAssertionResult(
                    name: "today_strain_downgrade",
                    passed: actualDowngrade == expectedDowngrade,
                    expected: "\(expectedDowngrade)",
                    actual: "\(actualDowngrade) (\(observed.todayPrescribedSessionTitle ?? "nil"))"
                )
            )
        }

        if !oracle.prohibitedPromptSubstrings.isEmpty {
            let combinedPrompt = "\(observed.promptCadenceContext ?? "")\n\(observed.promptDirectiveContext ?? "")".lowercased()
            let leaks = oracle.prohibitedPromptSubstrings.filter { combinedPrompt.contains($0.lowercased()) }
            assertions.append(
                WindTunnelAssertionResult(
                    name: "prohibited_prompt_substrings",
                    passed: leaks.isEmpty,
                    expected: "none of [\(oracle.prohibitedPromptSubstrings.joined(separator: ", "))]",
                    actual: leaks.isEmpty ? "clean" : leaks.joined(separator: ", ")
                )
            )
        }

        let allPassed = assertions.allSatisfy(\.passed)
        return WindTunnelReport(
            scenarioId: scenarioId,
            seed: seed,
            timeScale: timeScale,
            passed: allPassed,
            wallClockSeconds: wallClockSeconds,
            assertions: assertions,
            observed: observed,
            generatedAtISO8601: generatedAtISO8601
        )
    }
}
