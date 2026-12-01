import Foundation

// MARK: - Calibration Profile & Session Intent

/// Athlete cardiovascular calibration profile derived on iPhone and published to Apple Watch.
public struct AthleteCalibrationProfile: Sendable, Codable, Equatable {
    /// Sustained observed maximum heart rate (or Tanaka / default fallback).
    public let maxHR: Double
    /// Median 30-day resting heart rate, if available.
    public let restingHR: Double?
    /// 75th percentile of historical power-to-HR ratio during steady runs.
    public let powerToHRTopQuartile: Double?
    /// Whether this profile was generated from fallbacks rather than direct telemetry.
    public let isFallback: Bool

    public init(
        maxHR: Double,
        restingHR: Double? = nil,
        powerToHRTopQuartile: Double? = nil,
        isFallback: Bool = false
    ) {
        self.maxHR = maxHR
        self.restingHR = restingHR
        self.powerToHRTopQuartile = powerToHRTopQuartile
        self.isFallback = isFallback
    }
}

/// Category of workout pacing intent governing state machine trigger permissions.
public enum PacingIntentKind: String, Sendable, Codable {
    case recovery
    case easyAerobic
    case steady
    case tempo
    case progression
    case intervals
}

/// Pre-run readiness and biomechanical limiter context derived on iPhone and published to Apple Watch.
public struct WatchReadinessHint: Sendable, Codable, Equatable {
    /// Days elapsed since the last recorded running workout.
    public let daysSinceLastRun: Int?
    /// Non-running walking distance in meters accumulated over the trailing 48 hours.
    public let recentWalkMeters48h: Double?
    /// Whether recent runs exhibited late-run cadence fade (> 5 SPM).
    public let hadRecentCadenceFade: Bool
    /// Whether recent runs exhibited high vertical oscillation / bounding (> 10 cm).
    public let hadRecentBounce: Bool
    /// Calibrated minimum cadence floor in SPM, if established.
    public let calibratedCadenceFloorSPM: Int?
    /// Whether athlete readiness metrics clear the runner for quality / tempo work.
    public let isClearedForQuality: Bool

    public init(
        daysSinceLastRun: Int? = nil,
        recentWalkMeters48h: Double? = nil,
        hadRecentCadenceFade: Bool = false,
        hadRecentBounce: Bool = false,
        calibratedCadenceFloorSPM: Int? = nil,
        isClearedForQuality: Bool = true
    ) {
        self.daysSinceLastRun = daysSinceLastRun
        self.recentWalkMeters48h = recentWalkMeters48h
        self.hadRecentCadenceFade = hadRecentCadenceFade
        self.hadRecentBounce = hadRecentBounce
        self.calibratedCadenceFloorSPM = calibratedCadenceFloorSPM
        self.isClearedForQuality = isClearedForQuality
    }

    private enum CodingKeys: String, CodingKey {
        case daysSinceLastRun
        case recentWalkMeters48h
        case hadRecentCadenceFade
        case hadRecentBounce
        case calibratedCadenceFloorSPM
        case isClearedForQuality
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.daysSinceLastRun = try container.decodeIfPresent(Int.self, forKey: .daysSinceLastRun)
        self.recentWalkMeters48h = try container.decodeIfPresent(Double.self, forKey: .recentWalkMeters48h)
        self.hadRecentCadenceFade = try container.decodeIfPresent(Bool.self, forKey: .hadRecentCadenceFade) ?? false
        self.hadRecentBounce = try container.decodeIfPresent(Bool.self, forKey: .hadRecentBounce) ?? false
        self.calibratedCadenceFloorSPM = try container.decodeIfPresent(Int.self, forKey: .calibratedCadenceFloorSPM)
        self.isClearedForQuality = try container.decodeIfPresent(Bool.self, forKey: .isClearedForQuality) ?? true
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(daysSinceLastRun, forKey: .daysSinceLastRun)
        try container.encodeIfPresent(recentWalkMeters48h, forKey: .recentWalkMeters48h)
        try container.encode(hadRecentCadenceFade, forKey: .hadRecentCadenceFade)
        try container.encode(hadRecentBounce, forKey: .hadRecentBounce)
        try container.encodeIfPresent(calibratedCadenceFloorSPM, forKey: .calibratedCadenceFloorSPM)
        try container.encode(isClearedForQuality, forKey: .isClearedForQuality)
    }
}

/// The runner's training intent and target pace for a specific calendar day.
public struct PacingSessionIntent: Sendable, Codable, Equatable {
    /// Prescribed target pace in seconds per kilometer (e.g. 300 for 5:00 /km), or `nil` for "Just Run".
    public let targetPaceSecondsPerKm: Int?
    /// Physiological category of the session.
    public let intent: PacingIntentKind
    /// Whether subjective distress was reported, triggering safety overrides.
    public let subjectiveDistress: Bool
    /// ISO-8601 day identifier ("yyyy-MM-dd", en_US_POSIX) for which this intent is valid.
    public let validForDay: String
    /// Optional structured drill title (e.g. "Cadence Pyramids").
    public let prescribedDrillTitle: String?
    /// Optional structured drill identifier (e.g. "cadencePyramids").
    public let prescribedDrillId: String?
    /// Optional target cadence in SPM for drill execution.
    public let targetCadenceSPM: Int?
    /// Optional prescribed drill duration in minutes.
    public let prescribedDurationMinutes: Int?
    /// Optional readiness and limiter hint forwarded from iPhone.
    public let readinessHint: WatchReadinessHint?
    /// Optional unified multi-segment session plan executed sequentially on Apple Watch.
    public let sessionPlan: SessionPlan?

    public init(
        targetPaceSecondsPerKm: Int? = nil,
        intent: PacingIntentKind = .steady,
        subjectiveDistress: Bool = false,
        validForDay: String,
        prescribedDrillTitle: String? = nil,
        prescribedDrillId: String? = nil,
        targetCadenceSPM: Int? = nil,
        prescribedDurationMinutes: Int? = nil,
        readinessHint: WatchReadinessHint? = nil,
        sessionPlan: SessionPlan? = nil
    ) {
        self.targetPaceSecondsPerKm = targetPaceSecondsPerKm
        self.intent = intent
        self.subjectiveDistress = subjectiveDistress
        self.validForDay = validForDay
        self.prescribedDrillTitle = prescribedDrillTitle
        self.prescribedDrillId = prescribedDrillId
        self.targetCadenceSPM = targetCadenceSPM
        self.prescribedDurationMinutes = prescribedDurationMinutes
        self.readinessHint = readinessHint
        self.sessionPlan = sessionPlan
    }

    private enum CodingKeys: String, CodingKey {
        case targetPaceSecondsPerKm
        case intent
        case subjectiveDistress
        case validForDay
        case prescribedDrillTitle
        case prescribedDrillId
        case targetCadenceSPM
        case prescribedDurationMinutes
        case readinessHint
        case sessionPlan
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.targetPaceSecondsPerKm = try container.decodeIfPresent(Int.self, forKey: .targetPaceSecondsPerKm)
        self.intent = try container.decode(PacingIntentKind.self, forKey: .intent)
        self.subjectiveDistress = try container.decodeIfPresent(Bool.self, forKey: .subjectiveDistress) ?? false
        self.validForDay = try container.decode(String.self, forKey: .validForDay)
        self.prescribedDrillTitle = try container.decodeIfPresent(String.self, forKey: .prescribedDrillTitle)
        self.prescribedDrillId = try container.decodeIfPresent(String.self, forKey: .prescribedDrillId)
        self.targetCadenceSPM = try container.decodeIfPresent(Int.self, forKey: .targetCadenceSPM)
        self.prescribedDurationMinutes = try container.decodeIfPresent(Int.self, forKey: .prescribedDurationMinutes)
        self.readinessHint = try container.decodeIfPresent(WatchReadinessHint.self, forKey: .readinessHint)
        self.sessionPlan = try container.decodeIfPresent(SessionPlan.self, forKey: .sessionPlan)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(targetPaceSecondsPerKm, forKey: .targetPaceSecondsPerKm)
        try container.encode(intent, forKey: .intent)
        try container.encode(subjectiveDistress, forKey: .subjectiveDistress)
        try container.encode(validForDay, forKey: .validForDay)
        try container.encodeIfPresent(prescribedDrillTitle, forKey: .prescribedDrillTitle)
        try container.encodeIfPresent(prescribedDrillId, forKey: .prescribedDrillId)
        try container.encodeIfPresent(targetCadenceSPM, forKey: .targetCadenceSPM)
        try container.encodeIfPresent(prescribedDurationMinutes, forKey: .prescribedDurationMinutes)
        try container.encodeIfPresent(readinessHint, forKey: .readinessHint)
        try container.encodeIfPresent(sessionPlan, forKey: .sessionPlan)
    }
}

// MARK: - Athlete Calibration Core Engine

/// Pure mathematical engine for deriving athlete calibration and mapping training prescriptions.
public enum AthleteCalibrationCore {

    /// Derives an athlete's calibration profile from historical buckets and resting heart rate samples.
    ///
    /// - Parameters:
    ///   - buckets: Historical telemetry buckets across prior running sessions.
    ///   - restingHRSamples: Resting heart rate samples recorded within the trailing 30 days.
    ///   - age: Chronological age for Tanaka fallback derivation if history lacks a 60 s peak.
    ///   - windowEnd: Anchor date for temporal scoping without dynamic wall-clock dependencies.
    public static func makeProfile(
        buckets: [TelemetryBucket],
        restingHRSamples: [Double] = [],
        age: Int? = nil,
        windowEnd: Date
    ) -> AthleteCalibrationProfile {
        let window180Days: TimeInterval = 180.0 * 86400.0
        let windowStart180 = windowEnd.addingTimeInterval(-window180Days)

        // 1. Derive maxHR: sustained 60 s peak over [windowEnd - 180d, windowEnd]
        let recentBuckets = buckets.filter { $0.timestamp >= windowStart180 && $0.timestamp <= windowEnd }
        var observedPeakHR: Double?

        // Check buckets with duration >= 60s
        for bucket in recentBuckets where bucket.durationSeconds >= 60.0 && bucket.heartRateBPM > 0 {
            if let current = observedPeakHR {
                observedPeakHR = max(current, bucket.heartRateBPM)
            } else {
                observedPeakHR = bucket.heartRateBPM
            }
        }

        // Check adjacent buckets for shorter slices (e.g. 30s slices)
        let sorted = recentBuckets.sorted { $0.timestamp < $1.timestamp }
        if (observedPeakHR ?? 0) < 100.0, sorted.count >= 2 {
            for i in 0..<(sorted.count - 1) {
                let b1 = sorted[i]
                let b2 = sorted[i + 1]
                let timeGap = b2.timestamp.timeIntervalSince(b1.timestamp)
                if timeGap <= (b1.durationSeconds + 5.0) && (b1.durationSeconds + b2.durationSeconds) >= 55.0 {
                    let sustained = min(b1.heartRateBPM, b2.heartRateBPM)
                    if sustained > 0 {
                        if let current = observedPeakHR {
                            observedPeakHR = max(current, sustained)
                        } else {
                            observedPeakHR = sustained
                        }
                    }
                }
            }
        }

        let maxHR: Double
        let isFallback: Bool

        if let peak = observedPeakHR, peak >= 100.0 {
            maxHR = peak
            isFallback = false
        } else if let runnerAge = age, runnerAge > 0 {
            // Tanaka formula: 208 - 0.7 * age
            maxHR = 208.0 - 0.7 * Double(runnerAge)
            isFallback = true
        } else {
            maxHR = 190.0
            isFallback = true
        }

        // 2. Derive restingHR: median of resting HR samples
        let restingHR: Double? = {
            guard !restingHRSamples.isEmpty else { return nil }
            let sorted = restingHRSamples.filter { $0 > 0 }.sorted()
            guard !sorted.isEmpty else { return nil }
            let mid = sorted.count / 2
            if sorted.count % 2 == 1 {
                return sorted[mid]
            } else {
                return (sorted[mid - 1] + sorted[mid]) / 2.0
            }
        }()

        // 3. Derive powerToHRTopQuartile: 75th percentile of bucket power/HR
        let powerToHRTopQuartile: Double? = {
            let validRatios = recentBuckets.compactMap { bucket -> Double? in
                guard let power = bucket.powerWatts, power > 0, bucket.heartRateBPM > 0 else {
                    return nil
                }
                return power / bucket.heartRateBPM
            }.sorted()

            guard !validRatios.isEmpty else { return nil }
            let index = Int((Double(validRatios.count - 1) * 0.75).rounded())
            return validRatios[index]
        }()

        return AthleteCalibrationProfile(
            maxHR: maxHR,
            restingHR: restingHR,
            powerToHRTopQuartile: powerToHRTopQuartile,
            isFallback: isFallback
        )
    }

    /// Hydrates a calibrated profile from persisted `MacroProfile` longitudinal metrics after a cold background wake.
    /// Falls back to `fallbackProfile(age:)` when no persisted baseline HR history is available.
    public static func hydrateFromMacroProfile(
        baselineHR: Double?,
        restingHRSamples: [Double] = [],
        age: Int? = nil
    ) -> AthleteCalibrationProfile {
        guard let avgHR = baselineHR, avgHR > 100.0 else {
            return fallbackProfile(age: age)
        }
        let estimatedMaxHR = min(215.0, max(150.0, avgHR / 0.78))
        let sortedRHR = restingHRSamples.filter { $0 > 0.0 }.sorted()
        let restingHR: Double? = {
            guard !sortedRHR.isEmpty else { return nil }
            let mid = sortedRHR.count / 2
            return (sortedRHR.count % 2 == 1)
                ? sortedRHR[mid]
                : (sortedRHR[mid - 1] + sortedRHR[mid]) / 2.0
        }()
        return AthleteCalibrationProfile(
            maxHR: estimatedMaxHR,
            restingHR: restingHR,
            powerToHRTopQuartile: nil,
            isFallback: false
        )
    }

    /// Generates a safe fallback profile when no historical telemetry is available on-device.
    public static func fallbackProfile(age: Int? = nil) -> AthleteCalibrationProfile {
        let maxHR: Double = {
            if let runnerAge = age, runnerAge > 0 {
                return 208.0 - 0.7 * Double(runnerAge)
            }
            return 190.0
        }()

        return AthleteCalibrationProfile(
            maxHR: maxHR,
            restingHR: nil,
            powerToHRTopQuartile: nil,
            isFallback: true
        )
    }

    // MARK: - Prescription Mapping

    /// Maps a `SessionSynthesisCore` planned session specification to a watchOS `PacingSessionIntent`.
    public static func makeIntent(
        spec: PlannedSessionSpec?,
        subjectiveDistress: Bool = false,
        day: String,
        targetPaceSecondsPerKm: Int? = nil,
        readinessHint: WatchReadinessHint? = nil,
        profile: AthleteCalibrationProfile? = nil,
        readinessState: String? = nil,
        isPrimerCompleted: Bool = false,
        primerDurationMinutes: Int? = nil,
        mainRunDurationMinutes: Int? = nil,
        sessionPlan: SessionPlan? = nil,
        location: PacingLocation = .outdoor
    ) -> PacingSessionIntent {
        let (drillTitle, drillId): (String?, String?) = {
            guard !subjectiveDistress, !isPrimerCompleted, let spec, spec.kind != "rest" else {
                return (nil, nil)
            }
            if let primer = spec.primerTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !primer.isEmpty {
                let id = PrimerDrillKey(identifier: primer)?.rawValue ?? DrillScheduleCore.normalizeDrillIdentifier(primer)
                return (primer, id)
            }
            if let key = PrimerDrillKey(identifier: spec.title), key != .zone2Run, key != .recoveryJog {
                return (key.title, key.rawValue)
            }
            return (nil, nil)
        }()

        let (targetCadenceSPM, prescribedDurationMinutes): (Int?, Int?) = {
            guard let spec, spec.kind != "rest" else {
                return (nil, nil)
            }
            let baseCadence = (spec.cadenceFloor ?? 0) > 0 ? spec.cadenceFloor : readinessHint?.calibratedCadenceFloorSPM
            let fallbackDur = spec.minutesHigh > 0 ? spec.minutesHigh : (spec.minutesLow > 0 ? spec.minutesLow : nil)
            let duration = (isPrimerCompleted ? mainRunDurationMinutes : nil) ?? fallbackDur

            if let drill = drillTitle, let base = baseCadence {
                let isFatigued = subjectiveDistress || (readinessHint?.isClearedForQuality == false)
                let drillKey = PrimerDrillKey(identifier: drill) ?? .cadencePyramids
                let band = SessionSynthesisCore.targetCadenceBand(
                    for: drillKey,
                    isAcuteFatigue: isFatigued,
                    isDeload: false,
                    baseCadence: base
                )
                let numbers = band
                    .components(separatedBy: CharacterSet.decimalDigits.inverted)
                    .filter { !$0.isEmpty }
                    .compactMap { Int($0) }
                if numbers.count >= 2 {
                    return ((numbers[0] + numbers[1]) / 2, duration)
                } else if let first = numbers.first {
                    return (first, duration)
                }
                return (base + 7, duration)
            }

            let cadence = (spec.cadenceFloor ?? 0) > 0 ? spec.cadenceFloor : nil
            return (cadence, duration)
        }()

        let resolvedSessionPlan: SessionPlan? = {
            if let sessionPlan, !subjectiveDistress {
                return sessionPlan
            }
            return SessionPlanCore.makePlan(
                spec: spec,
                profile: profile,
                readinessHint: readinessHint,
                readinessState: readinessState,
                subjectiveDistress: subjectiveDistress,
                isPrimerCompleted: isPrimerCompleted,
                primerDurationMinutes: primerDurationMinutes,
                primerTargetCadenceSPM: drillTitle != nil ? targetCadenceSPM : nil,
                mainRunDurationMinutes: mainRunDurationMinutes,
                location: location
            )
        }()

        // Protection Mandate: Subjective distress forces recovery intent and overrides race goals
        if subjectiveDistress {
            return PacingSessionIntent(
                targetPaceSecondsPerKm: targetPaceSecondsPerKm ?? parseTargetPace(from: spec?.paceBand),
                intent: .recovery,
                subjectiveDistress: true,
                validForDay: day,
                prescribedDrillTitle: nil,
                prescribedDrillId: nil,
                targetCadenceSPM: targetCadenceSPM,
                prescribedDurationMinutes: prescribedDurationMinutes,
                readinessHint: readinessHint,
                sessionPlan: resolvedSessionPlan
            )
        }

        guard let spec else {
            return PacingSessionIntent(
                targetPaceSecondsPerKm: targetPaceSecondsPerKm,
                intent: .steady,
                subjectiveDistress: false,
                validForDay: day,
                prescribedDrillTitle: nil,
                prescribedDrillId: nil,
                targetCadenceSPM: nil,
                prescribedDurationMinutes: nil,
                readinessHint: readinessHint,
                sessionPlan: resolvedSessionPlan
            )
        }

        let resolvedIntent: PacingIntentKind = {
            if spec.intent == .fullRest || spec.intent == .recoveryFlush {
                return .recovery
            }
            let title = spec.title.lowercased()
            if title.contains("recovery") {
                return .recovery
            }
            if title.contains("interval") || title.contains("stride") || title.contains("hill repeat") {
                return .intervals
            }
            if title.contains("tempo") || title.contains("threshold") {
                return .tempo
            }
            if title.contains("progression") {
                return .progression
            }
            if title.contains("steady") {
                return .steady
            }
            if title.contains("easy") || title.contains("base") || title.contains("zone 2") {
                return .easyAerobic
            }
            return .steady
        }()

        let resolvedPace = targetPaceSecondsPerKm ?? parseTargetPace(from: spec.paceBand)

        return PacingSessionIntent(
            targetPaceSecondsPerKm: resolvedPace,
            intent: resolvedIntent,
            subjectiveDistress: false,
            validForDay: day,
            prescribedDrillTitle: drillTitle,
            prescribedDrillId: drillId,
            targetCadenceSPM: targetCadenceSPM,
            prescribedDurationMinutes: prescribedDurationMinutes,
            readinessHint: readinessHint,
            sessionPlan: resolvedSessionPlan
        )
    }

    /// Convenience alias for `makeIntent`.
    public static func intent(
        for spec: PlannedSessionSpec?,
        subjectiveDistress: Bool = false,
        day: String,
        targetPaceSecondsPerKm: Int? = nil,
        readinessHint: WatchReadinessHint? = nil,
        profile: AthleteCalibrationProfile? = nil,
        readinessState: String? = nil,
        isPrimerCompleted: Bool = false,
        primerDurationMinutes: Int? = nil,
        mainRunDurationMinutes: Int? = nil,
        sessionPlan: SessionPlan? = nil,
        location: PacingLocation = .outdoor
    ) -> PacingSessionIntent {
        makeIntent(
            spec: spec,
            subjectiveDistress: subjectiveDistress,
            day: day,
            targetPaceSecondsPerKm: targetPaceSecondsPerKm,
            readinessHint: readinessHint,
            profile: profile,
            readinessState: readinessState,
            isPrimerCompleted: isPrimerCompleted,
            primerDurationMinutes: primerDurationMinutes,
            mainRunDurationMinutes: mainRunDurationMinutes,
            sessionPlan: sessionPlan,
            location: location
        )
    }

    /// Constructs a `PacingSessionIntent` for a structured pre-run drill or interval workout.
    public static func makeDrillIntent(
        title: String,
        drillId: String? = nil,
        targetCadence: String? = nil,
        durationMinutes: Int? = nil,
        day: String,
        subjectiveDistress: Bool = false,
        readinessHint: WatchReadinessHint? = nil,
        profile: AthleteCalibrationProfile? = nil,
        readinessState: String? = nil,
        sessionPlan: SessionPlan? = nil,
        location: PacingLocation = .outdoor
    ) -> PacingSessionIntent {
        let cadenceSPM: Int? = {
            guard let targetCadence else { return nil }
            let numbers = targetCadence
                .components(separatedBy: CharacterSet.decimalDigits.inverted)
                .filter { !$0.isEmpty }
                .compactMap { Int($0) }
            if numbers.count >= 2 {
                return (numbers[0] + numbers[1]) / 2
            }
            return numbers.first
        }()

        let resolvedPlan: SessionPlan? = {
            if let sessionPlan, !subjectiveDistress {
                return sessionPlan
            }
            guard !subjectiveDistress else { return nil }
            let resolvedState = readinessState
                ?? (readinessHint?.isClearedForQuality == false ? "acuteFatigue" : "productive")
            return SessionPlanCore.makePlan(
                primer: PrimerPlanInput(
                    title: title,
                    drillId: drillId,
                    durationMinutes: durationMinutes,
                    targetCadenceSPM: cadenceSPM,
                    readinessState: resolvedState
                ),
                mainRun: nil,
                profile: profile,
                location: location
            )
        }()

        return PacingSessionIntent(
            targetPaceSecondsPerKm: nil,
            intent: .intervals,
            subjectiveDistress: subjectiveDistress,
            validForDay: day,
            prescribedDrillTitle: title,
            prescribedDrillId: drillId,
            targetCadenceSPM: cadenceSPM,
            prescribedDurationMinutes: durationMinutes,
            readinessHint: readinessHint,
            sessionPlan: resolvedPlan
        )
    }

    // MARK: - Pure Date String Helpers

    /// Formats a pure date into an ISO-8601 calendar day string ("yyyy-MM-dd") using explicit calendar.
    public static func formatDayString(date: Date, calendar: Calendar) -> String {
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// Validates whether a context's declared day matches the specified current day string.
    public static func isContextValidForDay(_ context: WatchPacingContext, currentDayString: String) -> Bool {
        context.intent.validForDay == currentDayString
    }

    /// Validates whether a session intent's declared day matches the specified current day string.
    public static func isContextValidForDay(_ intent: PacingSessionIntent, currentDayString: String) -> Bool {
        intent.validForDay == currentDayString
    }

    /// Resolves the watch session's calibration profile and pacing intent from local cache and current day.
    ///
    /// - Parameters:
    ///   - cachedContext: The most recently cached `WatchPacingContext` received from iPhone, if any.
    ///   - currentDayString: Today's calendar date string ("yyyy-MM-dd", en_US_POSIX) provided by the caller.
    ///   - selectedTargetPaceSecondsPerKm: Runner-selected pace option on watch (defaults to `nil` for "Just Run").
    ///   - fallbackAge: Chronological age for Tanaka derivation if no profile exists.
    ///   - localCompletedDayString: Optional ISO-8601 day string recorded locally on Watch upon workout completion.
    ///   - localCompletedSummaryLabel: Optional summary label recorded locally on Watch upon workout completion.
    /// - Returns: A resolved session configuration indicating whether a pace picker is required.
    public static func resolveWatchSession(
        cachedContext: WatchPacingContext?,
        currentDayString: String,
        selectedTargetPaceSecondsPerKm: Int? = nil,
        fallbackAge: Int? = nil,
        localCompletedDayString: String? = nil,
        localCompletedSummaryLabel: String? = nil
    ) -> WatchResolvedSessionConfig {
        let isLocalCompletedToday = (localCompletedDayString == currentDayString)
        let localSummary = isLocalCompletedToday ? localCompletedSummaryLabel : nil

        guard let cachedContext, cachedContext.isSupportedSchema else {
            // Case 1: No cached context or unsupported schema -> Fallback profile + picker required
            let maxHR: Double = {
                if let age = fallbackAge, age > 0 {
                    return 208.0 - (0.7 * Double(age))
                }
                return 190.0
            }()
            let fallbackProfile = AthleteCalibrationProfile(
                maxHR: maxHR,
                restingHR: nil,
                powerToHRTopQuartile: nil,
                isFallback: true
            )
            let intent = PacingSessionIntent(
                targetPaceSecondsPerKm: selectedTargetPaceSecondsPerKm,
                intent: .steady,
                subjectiveDistress: false,
                validForDay: currentDayString,
                readinessHint: nil
            )
            return WatchResolvedSessionConfig(
                profile: fallbackProfile,
                intent: intent,
                requiresTargetPacePicker: true,
                isIndoorPreferred: false,
                isPhoneSessionSynced: false,
                isTodayCompleted: isLocalCompletedToday,
                completedSummaryLabel: localSummary
            )
        }

        let isSyncedToday = (cachedContext.intent.validForDay == currentDayString)
        let resolvedIsTodayCompleted = (isSyncedToday && cachedContext.isTodayCompleted) || isLocalCompletedToday
        let resolvedSummary = (isSyncedToday ? cachedContext.completedSummaryLabel : nil) ?? localSummary

        if isSyncedToday {
            // Case 2: Fresh context for today -> Use profile & intent directly
            let finalTarget = selectedTargetPaceSecondsPerKm ?? cachedContext.intent.targetPaceSecondsPerKm
            let resolvedIntent = PacingSessionIntent(
                targetPaceSecondsPerKm: finalTarget,
                intent: cachedContext.intent.intent,
                subjectiveDistress: cachedContext.intent.subjectiveDistress,
                validForDay: cachedContext.intent.validForDay,
                prescribedDrillTitle: cachedContext.intent.prescribedDrillTitle,
                prescribedDrillId: cachedContext.intent.prescribedDrillId,
                targetCadenceSPM: cachedContext.intent.targetCadenceSPM,
                prescribedDurationMinutes: cachedContext.intent.prescribedDurationMinutes,
                readinessHint: cachedContext.intent.readinessHint,
                sessionPlan: cachedContext.intent.sessionPlan
            )
            let hasSessionSegments = !(cachedContext.intent.sessionPlan?.segments.isEmpty ?? true)
            let needsPicker = cachedContext.intent.prescribedDrillTitle == nil
                && cachedContext.intent.targetPaceSecondsPerKm == nil
                && !hasSessionSegments
            return WatchResolvedSessionConfig(
                profile: cachedContext.profile,
                intent: resolvedIntent,
                requiresTargetPacePicker: needsPicker,
                isIndoorPreferred: cachedContext.isIndoorPreferred ?? false,
                isPhoneSessionSynced: true,
                isTodayCompleted: resolvedIsTodayCompleted,
                completedSummaryLabel: resolvedSummary
            )
        } else {
            // Case 3: Stale intent from prior day -> Reuse profile, reset to steady intent + require picker
            let intent = PacingSessionIntent(
                targetPaceSecondsPerKm: selectedTargetPaceSecondsPerKm,
                intent: .steady,
                subjectiveDistress: false,
                validForDay: currentDayString,
                readinessHint: nil
            )
            return WatchResolvedSessionConfig(
                profile: cachedContext.profile,
                intent: intent,
                requiresTargetPacePicker: true,
                isIndoorPreferred: cachedContext.isIndoorPreferred ?? false,
                isPhoneSessionSynced: false,
                isTodayCompleted: resolvedIsTodayCompleted,
                completedSummaryLabel: resolvedSummary
            )
        }
    }

    // MARK: - Private Helpers

    private static func parseTargetPace(from paceBand: String?) -> Int? {
        let (lower, upper) = SessionPlanCore.parsePaceBand(from: paceBand)
        if let lower, let upper {
            return Int(((lower + upper) / 2.0).rounded())
        }
        return lower.map { Int($0.rounded()) }
    }
}
