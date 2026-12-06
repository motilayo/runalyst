import Foundation

// MARK: - Unified Session Plan Models

/// Role of a structured workout segment within a unified Watch session plan.
public enum SegmentRole: String, Codable, Sendable, Equatable, CaseIterable {
    case primer
    case mainRun
}

/// A discrete timed phase step inside a prescribed segment (e.g. Warm-up, Work, Walk, Cool-down).
public struct PrescribedStep: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let label: String
    public let durationSeconds: Int
    public let targetCadenceSPM: Int?

    public init(
        id: String,
        label: String,
        durationSeconds: Int,
        targetCadenceSPM: Int? = nil
    ) {
        self.id = id
        self.label = label
        self.durationSeconds = durationSeconds
        self.targetCadenceSPM = targetCadenceSPM
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case label
        case durationSeconds
        case targetCadenceSPM
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.label = try container.decode(String.self, forKey: .label)
        self.durationSeconds = try container.decode(Int.self, forKey: .durationSeconds)
        self.targetCadenceSPM = try container.decodeIfPresent(Int.self, forKey: .targetCadenceSPM)
    }
}

/// A continuous prescribed workout segment executed within a single Watch session.
public struct PrescribedSegment: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let role: SegmentRole
    public let drillId: String?
    public let durationSeconds: Int
    public let steps: [PrescribedStep]
    public let targetCadenceSPM: Int?
    public let paceBandLowerSecPerKm: Double?
    public let paceBandUpperSecPerKm: Double?
    public let hrCeilingBPM: Int?
    public let zoneLabel: String?
    public let targetCadenceBand: String?

    public init(
        id: String,
        title: String,
        role: SegmentRole,
        drillId: String? = nil,
        durationSeconds: Int,
        steps: [PrescribedStep] = [],
        targetCadenceSPM: Int? = nil,
        paceBandLowerSecPerKm: Double? = nil,
        paceBandUpperSecPerKm: Double? = nil,
        hrCeilingBPM: Int? = nil,
        zoneLabel: String? = nil,
        targetCadenceBand: String? = nil
    ) {
        self.id = id
        self.title = title
        self.role = role
        self.drillId = drillId
        self.durationSeconds = durationSeconds
        self.steps = steps
        self.targetCadenceSPM = targetCadenceSPM
        self.paceBandLowerSecPerKm = paceBandLowerSecPerKm
        self.paceBandUpperSecPerKm = paceBandUpperSecPerKm
        self.hrCeilingBPM = hrCeilingBPM
        self.zoneLabel = zoneLabel
        self.targetCadenceBand = targetCadenceBand
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case role
        case drillId
        case durationSeconds
        case steps
        case targetCadenceSPM
        case paceBandLowerSecPerKm
        case paceBandUpperSecPerKm
        case hrCeilingBPM
        case zoneLabel
        case targetCadenceBand
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.title = try container.decode(String.self, forKey: .title)
        self.role = try container.decode(SegmentRole.self, forKey: .role)
        self.drillId = try container.decodeIfPresent(String.self, forKey: .drillId)
        self.durationSeconds = try container.decode(Int.self, forKey: .durationSeconds)
        self.steps = try container.decodeIfPresent([PrescribedStep].self, forKey: .steps) ?? []
        self.targetCadenceSPM = try container.decodeIfPresent(Int.self, forKey: .targetCadenceSPM)
        self.paceBandLowerSecPerKm = try container.decodeIfPresent(Double.self, forKey: .paceBandLowerSecPerKm)
        self.paceBandUpperSecPerKm = try container.decodeIfPresent(Double.self, forKey: .paceBandUpperSecPerKm)
        self.hrCeilingBPM = try container.decodeIfPresent(Int.self, forKey: .hrCeilingBPM)
        self.zoneLabel = try container.decodeIfPresent(String.self, forKey: .zoneLabel)
        self.targetCadenceBand = try container.decodeIfPresent(String.self, forKey: .targetCadenceBand)
    }
}

/// Ordered multi-segment session plan executed sequentially within one continuous Watch workout.
public struct SessionPlan: Codable, Sendable, Equatable {
    public let segments: [PrescribedSegment]
    public let orderedSummaryText: String

    public init(
        segments: [PrescribedSegment],
        orderedSummaryText: String? = nil
    ) {
        self.segments = segments
        self.orderedSummaryText = orderedSummaryText ?? SessionPlanCore.formatOrderedSummary(segments: segments)
    }

    private enum CodingKeys: String, CodingKey {
        case segments
        case orderedSummaryText
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedSegments = try container.decodeIfPresent([PrescribedSegment].self, forKey: .segments) ?? []
        self.segments = decodedSegments
        self.orderedSummaryText = try container.decodeIfPresent(String.self, forKey: .orderedSummaryText)
            ?? SessionPlanCore.formatOrderedSummary(segments: decodedSegments)
    }
}

// MARK: - Plan Builder Inputs

/// Pure specification input describing an optional pre-run primer segment.
public struct PrimerPlanInput: Sendable, Equatable {
    public let title: String
    public let drillId: String?
    public let durationMinutes: Int?
    public let targetCadenceSPM: Int?
    public let targetCadenceBand: String?
    public let readinessState: String

    public init(
        title: String,
        drillId: String? = nil,
        durationMinutes: Int? = nil,
        targetCadenceSPM: Int? = nil,
        targetCadenceBand: String? = nil,
        readinessState: String = "productive"
    ) {
        self.title = title
        self.drillId = drillId
        self.durationMinutes = durationMinutes
        self.targetCadenceSPM = targetCadenceSPM
        self.targetCadenceBand = targetCadenceBand
        self.readinessState = readinessState
    }
}

/// Pure specification input describing an optional main-run segment.
public struct MainRunPlanInput: Sendable, Equatable {
    public let title: String
    public let durationMinutes: Int
    public let intensityZone: SessionIntensityZone
    public let drillId: String?
    public let targetCadenceSPM: Int?
    public let paceBandLowerSecPerKm: Double?
    public let paceBandUpperSecPerKm: Double?
    public let hrCeilingBPM: Int?

    public init(
        title: String,
        durationMinutes: Int,
        intensityZone: SessionIntensityZone = .zone2Base,
        drillId: String? = nil,
        targetCadenceSPM: Int? = nil,
        paceBandLowerSecPerKm: Double? = nil,
        paceBandUpperSecPerKm: Double? = nil,
        hrCeilingBPM: Int? = nil
    ) {
        self.title = title
        self.durationMinutes = durationMinutes
        self.intensityZone = intensityZone
        self.drillId = drillId
        self.targetCadenceSPM = targetCadenceSPM
        self.paceBandLowerSecPerKm = paceBandLowerSecPerKm
        self.paceBandUpperSecPerKm = paceBandUpperSecPerKm
        self.hrCeilingBPM = hrCeilingBPM
    }
}

// MARK: - Session Plan Core Engine

/// Pure deterministic builder and formatter for unified multi-segment Watch session plans.
public enum SessionPlanCore {

    /// Builds an ordered `SessionPlan` from optional primer and main-run specifications.
    ///
    /// - Parameters:
    ///   - primer: Optional primer prescription. Steps are derived directly from `DrillScheduleCore.schedule`.
    ///   - mainRun: Optional main-run prescription.
    ///   - profile: Optional athlete calibration profile used to derive HR zone ceilings when omitted.
    ///   - isPrimerCompleted: When `true`, omits the primer segment and returns only `[mainRun]`.
    ///   - location: Workout environment (`outdoor` or `indoor`). Indoor locations propagate treadmill ramp steps.
    /// - Returns: A `SessionPlan` containing at least one segment, or `nil` when no runnable segment applies.
    public static func makePlan(
        primer: PrimerPlanInput?,
        mainRun: MainRunPlanInput?,
        profile: AthleteCalibrationProfile? = nil,
        isPrimerCompleted: Bool = false,
        location: PacingLocation = .outdoor
    ) -> SessionPlan? {
        var segments: [PrescribedSegment] = []

        if !isPrimerCompleted,
           let primer,
           let primerSegment = buildPrimerSegment(from: primer, profile: profile, isIndoor: location == .indoor) {
            segments.append(primerSegment)
        }

        if let mainRun, let mainSegment = buildMainRunSegment(from: mainRun, profile: profile) {
            segments.append(mainSegment)
        }

        guard !segments.isEmpty else { return nil }
        return SessionPlan(segments: segments)
    }

    /// Builds a `SessionPlan` from a `PlannedSessionSpec` and optional calibration/readiness context.
    public static func makePlan(
        spec: PlannedSessionSpec?,
        profile: AthleteCalibrationProfile? = nil,
        readinessHint: WatchReadinessHint? = nil,
        readinessState: String? = nil,
        subjectiveDistress: Bool = false,
        isPrimerCompleted: Bool = false,
        primerDurationMinutes: Int? = nil,
        primerTargetCadenceSPM: Int? = nil,
        primerTargetCadenceBand: String? = nil,
        mainRunDurationMinutes: Int? = nil,
        mainRunTargetCadenceSPM: Int? = nil,
        paceRange: PaceRange? = nil,
        intensityZone: SessionIntensityZone? = nil,
        hrCeilingBPM: Int? = nil,
        location: PacingLocation = .outdoor
    ) -> SessionPlan? {
        guard let spec, spec.kind != "rest", spec.intent != .fullRest else {
            return nil
        }

        let effectiveReadinessState: String = {
            if subjectiveDistress {
                return "acuteFatigue"
            }
            if let readinessState, !readinessState.isEmpty {
                return readinessState
            }
            if spec.intent == .recoveryFlush
                || spec.adjustmentTriggers.contains("readiness_adjusted")
                || readinessHint?.isClearedForQuality == false {
                return "acuteFatigue"
            }
            return "productive"
        }()

        let primerInput: PrimerPlanInput? = {
            guard !subjectiveDistress, !isPrimerCompleted else { return nil }
            guard let rawPrimer = spec.primerTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawPrimer.isEmpty,
                  let resolvedKey = resolveKnownScheduleIdentifier(from: rawPrimer) else {
                return nil
            }
            let drillId = PrimerDrillKey(identifier: rawPrimer)?.rawValue ?? resolvedKey
            let resolvedPrimerCadence = primerTargetCadenceSPM ?? resolvePrimerTargetCadence(
                for: rawPrimer,
                spec: spec,
                readinessHint: readinessHint,
                readinessState: effectiveReadinessState
            )
            let resolvedBand = primerTargetCadenceBand ?? resolvePrimerTargetCadenceBand(
                for: rawPrimer,
                spec: spec,
                readinessHint: readinessHint,
                readinessState: effectiveReadinessState
            )
            return PrimerPlanInput(
                title: rawPrimer,
                drillId: drillId,
                durationMinutes: primerDurationMinutes,
                targetCadenceSPM: resolvedPrimerCadence,
                targetCadenceBand: resolvedBand,
                readinessState: effectiveReadinessState
            )
        }()

        let resolvedMainMinutes = mainRunDurationMinutes ?? (spec.minutesHigh > 0 ? spec.minutesHigh : spec.minutesLow)
        let mainInput: MainRunPlanInput? = {
            guard resolvedMainMinutes > 0 else { return nil }
            let zone = intensityZone ?? inferIntensityZone(spec: spec, subjectiveDistress: subjectiveDistress)
            let (parsedLower, parsedUpper): (Double?, Double?) = {
                if let paceRange {
                    return (paceRange.lowSecPerKm, paceRange.highSecPerKm)
                }
                return parsePaceBand(from: spec.paceBand)
            }()
            let resolvedCeiling: Int? = {
                if let hrCeilingBPM, hrCeilingBPM > 0 {
                    return hrCeilingBPM
                }
                if subjectiveDistress {
                    return profile.map { ceilingBPM(for: .zone1Flush, profile: $0) }
                }
                if let parsedCap = parseHRCap(from: spec.hrCap) {
                    return parsedCap
                }
                return profile.map { ceilingBPM(for: zone, profile: $0) }
            }()
            let mainCadence: Int? = {
                if let mainRunTargetCadenceSPM, mainRunTargetCadenceSPM > 0 {
                    return mainRunTargetCadenceSPM
                }
                if let floor = spec.cadenceFloor, floor > 0 {
                    return floor
                }
                if let hintFloor = readinessHint?.calibratedCadenceFloorSPM, hintFloor > 0 {
                    return hintFloor
                }
                return nil
            }()
            let mainTitle: String = {
                if subjectiveDistress && !spec.title.lowercased().contains("recovery") {
                    return "Zone 1 Recovery"
                }
                return spec.title
            }()
            return MainRunPlanInput(
                title: mainTitle,
                durationMinutes: resolvedMainMinutes,
                intensityZone: zone,
                drillId: nil,
                targetCadenceSPM: mainCadence,
                paceBandLowerSecPerKm: parsedLower,
                paceBandUpperSecPerKm: parsedUpper,
                hrCeilingBPM: resolvedCeiling
            )
        }()

        return makePlan(
            primer: primerInput,
            mainRun: mainInput,
            profile: profile,
            isPrimerCompleted: isPrimerCompleted,
            location: location
        )
    }

    /// Rebuilds drill (`role == .primer`) steps to match a runtime `PacingLocation` override
    /// (for example, toggling Indoor/Outdoor on Apple Watch) while keeping non-primer segments intact.
    public static func adaptingLocation(_ plan: SessionPlan, to location: PacingLocation) -> SessionPlan {
        let isIndoor = (location == .indoor)
        let adaptedSegments = plan.segments.map { segment -> PrescribedSegment in
            guard segment.role == .primer else { return segment }
            let scheduleKey = resolveScheduleIdentifier(drillId: segment.drillId, title: segment.title)
            if !isHeartRateTargetedDrill(scheduleKey), !segment.steps.isEmpty {
                let alreadyHasRamp = segment.steps.contains { $0.label == "Ramp Up" }
                if alreadyHasRamp == isIndoor {
                    return segment
                }
            }

            let workCadence = segment.targetCadenceSPM
                ?? segment.steps.first(where: { $0.targetCadenceSPM != nil })?.targetCadenceSPM
            let durationMinutes = max(1, Int((Double(segment.durationSeconds) / 60.0).rounded()))
            let primerInput = PrimerPlanInput(
                title: segment.title,
                drillId: segment.drillId,
                durationMinutes: durationMinutes,
                targetCadenceSPM: workCadence,
                targetCadenceBand: segment.targetCadenceBand,
                readinessState: "productive"
            )
            guard let rebuilt = buildPrimerSegment(from: primerInput, profile: nil, isIndoor: isIndoor) else {
                return segment
            }
            return PrescribedSegment(
                id: segment.id,
                title: segment.title,
                role: segment.role,
                drillId: segment.drillId ?? rebuilt.drillId,
                durationSeconds: rebuilt.durationSeconds,
                steps: rebuilt.steps,
                targetCadenceSPM: workCadence,
                paceBandLowerSecPerKm: segment.paceBandLowerSecPerKm,
                paceBandUpperSecPerKm: segment.paceBandUpperSecPerKm,
                hrCeilingBPM: segment.hrCeilingBPM,
                zoneLabel: segment.zoneLabel,
                targetCadenceBand: segment.targetCadenceBand ?? rebuilt.targetCadenceBand
            )
        }
        return SessionPlan(segments: adaptedSegments)
    }

    // MARK: - Formatting & Resolution Helpers

    /// Formats ordered segments into a compact summary string (e.g. `"7m Cadence Pyramids → 20m Zone 1 Recovery"`).
    public static func formatOrderedSummary(segments: [PrescribedSegment]) -> String {
        segments.map { segment in
            let durPrefix = formatCompactDuration(seconds: segment.durationSeconds)
            if durPrefix.isEmpty {
                return segment.title
            }
            return "\(durPrefix) \(segment.title)"
        }.joined(separator: " → ")
    }

    /// Formats a Core HR zone label (e.g. `"Z1 <= 138"`).
    public static func formatZoneLabel(zone: SessionIntensityZone, hrCeilingBPM: Int?) -> String? {
        let prefix: String
        switch zone {
        case .rest:
            return nil
        case .zone1Flush:
            prefix = "Z1"
        case .zone2Base:
            prefix = "Z2"
        case .zone3Steady:
            prefix = "Z3"
        case .zone4Tempo:
            prefix = "Z4"
        case .zone5Interval:
            prefix = "Z5"
        }
        if let hrCeilingBPM, hrCeilingBPM > 0 {
            return "\(prefix) <= \(hrCeilingBPM)"
        }
        return prefix
    }

    /// Resolves the athlete's calibrated HR ceiling BPM for a given intensity zone.
    public static func ceilingBPM(
        for zone: SessionIntensityZone,
        profile: AthleteCalibrationProfile
    ) -> Int {
        let ceilings = profile.zoneCeilings()
        switch zone {
        case .rest, .zone1Flush:
            return ceilings.zone1RecoveryBPM
        case .zone2Base:
            return ceilings.zone2BaseBPM
        case .zone3Steady:
            return ceilings.zone3SteadyBPM
        case .zone4Tempo:
            return ceilings.zone4TempoBPM
        case .zone5Interval:
            return ceilings.zone5IntervalBPM
        }
    }

    /// Parses a metric or imperial pace band string (e.g. `"5:30–5:50/km"`, `"5:15 - 5:35 /km"`, `"8:51–9:23/mi"`)
    /// into seconds per kilometer bounds.
    public static func parsePaceBand(from paceBand: String?) -> (lowerSecPerKm: Double?, upperSecPerKm: Double?) {
        guard let paceBand else { return (nil, nil) }
        let trimmed = paceBand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (nil, nil) }

        let isMiles = trimmed.lowercased().contains("/mi")
        let normalized = trimmed
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")

        func toSecPerKm(_ raw: Double) -> Double {
            isMiles ? (raw / 1.609344) : raw
        }

        if normalized.contains("-") {
            let parts = normalized.split(separator: "-")
            if parts.count == 2,
               let p1 = WorkoutMathCalculatorCore.parsePaceSeconds(from: String(parts[0])),
               let p2 = WorkoutMathCalculatorCore.parsePaceSeconds(from: String(parts[1])) {
                let s1 = toSecPerKm(p1)
                let s2 = toSecPerKm(p2)
                return (min(s1, s2), max(s1, s2))
            }
        }

        if let single = WorkoutMathCalculatorCore.parsePaceSeconds(from: normalized) {
            let s = toSecPerKm(single)
            return (s, s)
        }

        return (nil, nil)
    }

    /// Extracts an integer HR ceiling BPM from a formatted cap string (e.g. `"HR: < 138 BPM"` -> `138`).
    public static func parseHRCap(from hrCap: String?) -> Int? {
        guard let hrCap else { return nil }
        let lower = hrCap.lowercased()
        guard !lower.contains("rest") else { return nil }
        let numbers = hrCap
            .components(separatedBy: CharacterSet.decimalDigits.inverted)
            .filter { !$0.isEmpty }
            .compactMap { Int($0) }
        return numbers.first(where: { $0 >= 80 && $0 <= 230 })
    }

    /// Default canonical primer duration in minutes matching `PreRunDrillId.defaultDuration`.
    public static func defaultPrimerDurationMinutes(for normalizedDrillId: String) -> Int {
        switch DrillScheduleCore.normalizeDrillIdentifier(normalizedDrillId) {
        case "strides":
            return 15
        default:
            return 10
        }
    }

    // MARK: - Private Builders

    private static func buildPrimerSegment(
        from primer: PrimerPlanInput,
        profile: AthleteCalibrationProfile?,
        isIndoor: Bool = false
    ) -> PrescribedSegment? {
        let trimmedTitle = primer.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty || !(primer.drillId ?? "").isEmpty else { return nil }

        let scheduleKey = resolveScheduleIdentifier(drillId: primer.drillId, title: trimmedTitle)
        let rawMinutes = primer.durationMinutes ?? defaultPrimerDurationMinutes(for: scheduleKey)
        let schedule = DrillScheduleCore.schedule(
            for: scheduleKey,
            durationMinutes: rawMinutes,
            readinessState: primer.readinessState,
            isIndoor: isIndoor
        )

        let isHRTargeted = isHeartRateTargetedDrill(scheduleKey)
        let steps: [PrescribedStep] = schedule.phases.map { phase in
            let stepCadence: Int?
            let stepLabel: String
            switch phase.kind {
            case .work, .steady:
                stepCadence = isHRTargeted ? nil : primer.targetCadenceSPM
                stepLabel = phase.name
            case .rampUp:
                stepCadence = nil
                stepLabel = "Ramp Up"
            case .warmup, .recovery, .cooldown:
                stepCadence = nil
                stepLabel = phase.name
            }
            return PrescribedStep(
                id: phase.id,
                label: stepLabel,
                durationSeconds: phase.durationSeconds,
                targetCadenceSPM: stepCadence
            )
        }

        let totalSeconds = steps.isEmpty ? schedule.totalDurationSeconds : steps.reduce(0) { $0 + $1.durationSeconds }
        guard totalSeconds > 0 else { return nil }

        let resolvedZone: SessionIntensityZone? = isHRTargeted
            ? (scheduleKey == "zone2_run" ? .zone2Base : .zone1Flush)
            : nil
        let resolvedCeiling: Int? = resolvedZone.flatMap { zone in
            profile.map { ceilingBPM(for: zone, profile: $0) }
        }
        let resolvedZoneLabel: String? = resolvedZone.flatMap { zone in
            formatZoneLabel(zone: zone, hrCeilingBPM: resolvedCeiling)
        }

        let resolvedDrillId = primer.drillId
            ?? PrimerDrillKey(identifier: trimmedTitle)?.rawValue
            ?? scheduleKey

        return PrescribedSegment(
            id: "primer",
            title: trimmedTitle.isEmpty ? schedule.displayName : trimmedTitle,
            role: .primer,
            drillId: resolvedDrillId,
            durationSeconds: totalSeconds,
            steps: steps,
            targetCadenceSPM: isHRTargeted ? nil : primer.targetCadenceSPM,
            paceBandLowerSecPerKm: nil,
            paceBandUpperSecPerKm: nil,
            hrCeilingBPM: resolvedCeiling,
            zoneLabel: resolvedZoneLabel,
            targetCadenceBand: isHRTargeted ? nil : primer.targetCadenceBand
        )
    }

    private static func buildMainRunSegment(
        from mainRun: MainRunPlanInput,
        profile: AthleteCalibrationProfile?
    ) -> PrescribedSegment? {
        guard mainRun.durationMinutes > 0, mainRun.intensityZone != .rest else {
            return nil
        }

        let resolvedCeiling = mainRun.hrCeilingBPM
            ?? profile.map { ceilingBPM(for: mainRun.intensityZone, profile: $0) }
        let zoneLabel = formatZoneLabel(zone: mainRun.intensityZone, hrCeilingBPM: resolvedCeiling)
        let steps = buildMainRunSteps(for: mainRun)
        let resolvedDuration = steps.isEmpty ? (mainRun.durationMinutes * 60) : steps.reduce(0) { $0 + $1.durationSeconds }

        return PrescribedSegment(
            id: "mainRun",
            title: mainRun.title,
            role: .mainRun,
            drillId: mainRun.drillId,
            durationSeconds: resolvedDuration,
            steps: steps,
            targetCadenceSPM: mainRun.targetCadenceSPM,
            paceBandLowerSecPerKm: mainRun.paceBandLowerSecPerKm,
            paceBandUpperSecPerKm: mainRun.paceBandUpperSecPerKm,
            hrCeilingBPM: resolvedCeiling,
            zoneLabel: zoneLabel
        )
    }

    internal static func formatCompactDuration(seconds: Int) -> String {
        guard seconds > 0 else { return "" }
        let mins = seconds / 60
        let rem = seconds % 60
        if mins == 0 {
            return "\(rem)s"
        }
        if rem == 0 {
            return "\(mins)m"
        }
        return "\(mins)m \(rem)s"
    }

    private static func resolveScheduleIdentifier(drillId: String?, title: String) -> String {
        if let drillId, !drillId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let trimmedId = drillId.trimmingCharacters(in: .whitespacesAndNewlines)
            if let resolved = resolveKnownScheduleIdentifier(from: trimmedId) {
                return resolved
            }
            return DrillScheduleCore.normalizeDrillIdentifier(trimmedId)
        }
        return resolveKnownScheduleIdentifier(from: title) ?? DrillScheduleCore.normalizeDrillIdentifier(title)
    }

    private static func resolveKnownScheduleIdentifier(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let key = PrimerDrillKey(identifier: trimmed) {
            return DrillScheduleCore.normalizeDrillIdentifier(key.rawValue)
        }

        let underscored = trimmed
            .lowercased()
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")

        let normalized = DrillScheduleCore.normalizeDrillIdentifier(underscored)
        switch normalized {
        case "cadence_pyramids",
             "rhythm_intervals",
             "tempo_surges",
             "strides",
             "neuromuscular_primer",
             "aerobic_flush",
             "fartlek_primer",
             "hill_bounds",
             "recovery_jog",
             "zone2_run":
            return normalized
        case "form_primer":
            return "neuromuscular_primer"
        case "dynamic_activation":
            return "zone2_run"
        default:
            return nil
        }
    }

    private static func isHeartRateTargetedDrill(_ normalizedDrillId: String) -> Bool {
        normalizedDrillId == "zone2_run"
            || normalizedDrillId == "aerobic_flush"
            || normalizedDrillId == "recovery_jog"
    }

    private static func resolvePrimerTargetCadenceBand(
        for primerTitle: String,
        spec: PlannedSessionSpec,
        readinessHint: WatchReadinessHint?,
        readinessState: String
    ) -> String? {
        let baseCadence = (spec.cadenceFloor ?? 0) > 0
            ? spec.cadenceFloor
            : readinessHint?.calibratedCadenceFloorSPM
        guard let base = baseCadence, base > 0 else { return nil }

        let drillKey = PrimerDrillKey(identifier: primerTitle) ?? .cadencePyramids
        let lowerState = readinessState.lowercased()
        let isAcuteFatigue = lowerState == "acutefatigue" || lowerState == "acute_fatigue"
        let isDeload = lowerState == "deload"
        let band = SessionSynthesisCore.targetCadenceBand(
            for: drillKey,
            isAcuteFatigue: isAcuteFatigue,
            isDeload: isDeload,
            baseCadence: base
        )
        return band
            .replacingOccurrences(of: " SPM", with: "")
            .replacingOccurrences(of: "–", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func resolvePrimerTargetCadence(
        for primerTitle: String,
        spec: PlannedSessionSpec,
        readinessHint: WatchReadinessHint?,
        readinessState: String
    ) -> Int? {
        guard let band = resolvePrimerTargetCadenceBand(
            for: primerTitle,
            spec: spec,
            readinessHint: readinessHint,
            readinessState: readinessState
        ) else {
            return nil
        }
        let baseCadence = (spec.cadenceFloor ?? 0) > 0
            ? spec.cadenceFloor
            : readinessHint?.calibratedCadenceFloorSPM
        let numbers = band
            .components(separatedBy: CharacterSet.decimalDigits.inverted)
            .filter { !$0.isEmpty }
            .compactMap { Int($0) }
        if numbers.count >= 2 {
            return (numbers[0] + numbers[1]) / 2
        }
        return numbers.first ?? baseCadence.map { $0 + 7 }
    }

    private static func inferIntensityZone(
        spec: PlannedSessionSpec,
        subjectiveDistress: Bool
    ) -> SessionIntensityZone {
        if subjectiveDistress || spec.intent == .recoveryFlush {
            return .zone1Flush
        }
        if spec.intent == .fullRest || spec.kind == "rest" {
            return .rest
        }
        let lower = spec.title.lowercased()
        if lower.contains("zone 1") || lower.contains("recovery") || lower.contains("flush") {
            return .zone1Flush
        }
        if lower.contains("zone 5") || lower.contains("interval") || lower.contains("stride") || lower.contains("hill repeat") {
            return .zone5Interval
        }
        if lower.contains("zone 4") || lower.contains("tempo") || lower.contains("threshold") || lower.contains("surge") {
            return .zone4Tempo
        }
        if lower.contains("zone 3") || lower.contains("steady") || lower.contains("marathon pace") || lower.contains("progression") {
            return .zone3Steady
        }
        return .zone2Base
    }
}
