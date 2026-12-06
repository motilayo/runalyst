import Foundation

// MARK: - Presentation Tokens & Feedback Specifications

/// Subconscious UI accent tokens bound to the causal pacing metric.
public enum PacingAccentToken: String, Sendable, Codable, CaseIterable, Equatable {
    /// Pace metric accent (Electric Blue).
    case electricBlue
    /// Surge / pace speedup accent.
    case surgeBlue
    /// Heart rate metric accent (Neon Pink).
    case neonPink
    /// Cadence & biomechanics metric accent (Vibrant Green).
    case vibrantGreen
    /// Recover / warning accent (Recover Orange).
    case recoverOrange
    /// Neutral / baseline accent.
    case neutral
    /// Zero-friction watch companion calibration edge aura.
    case calibratingBlue
    /// High-efficiency surge edge glow.
    case surgeTeal
    /// Cardiac drift / recovery protection edge glow.
    case recoverAmber
}

/// Abstract haptic semantic categories mapped to watchOS haptic playback.
public enum PacingHapticSemantic: String, Sendable, Codable, CaseIterable, Equatable {
    case directionUp
    case directionDown
    case retry
    case success
    case none
    case ascendingDoublePulse
    case threeQuickLightTaps
    case descendingDoublePulse
    case subtleConfirmation
}

/// Backward-compatible alias for deterministic pacing event feedback specification.
public typealias PacingFeedbackSpec = PacingEventFeedbackSpec

/// Deterministic multimodal feedback specification for a pacing event.
public struct PacingEventFeedbackSpec: Sendable, Equatable {
    public let haptic: PacingHapticSemantic
    public let voiceCueText: String?
    public let accentToken: PacingAccentToken

    public init(
        haptic: PacingHapticSemantic,
        voiceCueText: String?,
        accentToken: PacingAccentToken
    ) {
        self.haptic = haptic
        self.voiceCueText = voiceCueText
        self.accentToken = accentToken
    }

    public init(for event: PacingEvent, useMetricSystem: Bool = true) {
        switch event {
        case .calibrationStarted:
            self.init(
                haptic: .none,
                voiceCueText: "Reading baseline.",
                accentToken: .calibratingBlue
            )
        case .calibrationComplete(let target, _):
            let paceStr: String
            if useMetricSystem {
                paceStr = AdaptivePacingCore.formatSpokenDuration(target)
            } else {
                let targetMile = Int((Double(target) * 1.609344).rounded())
                paceStr = AdaptivePacingCore.formatSpokenDuration(targetMile)
            }
            self.init(
                haptic: .success,
                voiceCueText: "Target \(paceStr).",
                accentToken: .electricBlue
            )
        case .surge:
            self.init(
                haptic: .ascendingDoublePulse,
                voiceCueText: nil,
                accentToken: .surgeTeal
            )
        case .surgeLockedIn:
            self.init(
                haptic: .subtleConfirmation,
                voiceCueText: nil,
                accentToken: .surgeTeal
            )
        case .formCheck:
            self.init(
                haptic: .threeQuickLightTaps,
                voiceCueText: nil,
                accentToken: .recoverAmber
            )
        case .recover:
            self.init(
                haptic: .descendingDoublePulse,
                voiceCueText: nil,
                accentToken: .recoverAmber
            )
        case .backOnTarget:
            self.init(
                haptic: .success,
                voiceCueText: nil,
                accentToken: .neutral
            )
        case .paceDrift(let deviation, _):
            switch deviation {
            case .tooSlow:
                self.init(
                    haptic: .directionUp,
                    voiceCueText: nil,
                    accentToken: .surgeBlue
                )
            case .tooFast:
                self.init(
                    haptic: .directionDown,
                    voiceCueText: nil,
                    accentToken: .recoverOrange
                )
            case .onTarget, .unknown:
                self.init(
                    haptic: .none,
                    voiceCueText: nil,
                    accentToken: .neutral
                )
            }
        case .cadenceDrift:
            self.init(
                haptic: .retry,
                voiceCueText: nil,
                accentToken: .vibrantGreen
            )
        case .splitMilestone(let index, let pace):
            let paceText = AdaptivePacingCore.formatSpokenDuration(pace)
            let unitStr = useMetricSystem ? "Kilometer" : "Mile"
            self.init(
                haptic: .success,
                voiceCueText: "\(unitStr) \(index), \(paceText).",
                accentToken: .electricBlue
            )
        case .adaptiveBlockChanged(let blockState):
            let accent: PacingAccentToken
            switch blockState.kind {
            case .cadenceReset, .cooldownFloor:
                accent = .vibrantGreen
            case .thresholdSurge:
                accent = .surgeTeal
            case .effortEase:
                accent = .recoverAmber
            case .none:
                accent = .neutral
            }
            self.init(
                haptic: .none,
                voiceCueText: nil,
                accentToken: accent
            )
        case .stepTransition(let title, let targetCadenceSPM):
            if title == "Ramp Up" {
                self.init(
                    haptic: .directionUp,
                    voiceCueText: "Speed up the belt.",
                    accentToken: .recoverAmber
                )
            } else {
                let voiceCue: String = {
                    if let spm = targetCadenceSPM, spm > 0 {
                        return "\(title), \(spm) cadence."
                    }
                    return "\(title)."
                }()
                self.init(
                    haptic: targetCadenceSPM != nil ? .ascendingDoublePulse : .subtleConfirmation,
                    voiceCueText: voiceCue,
                    accentToken: targetCadenceSPM != nil ? .vibrantGreen : .neutral
                )
            }
        case .stepSlowDownWarning(let secondsRemaining):
            self.init(
                haptic: .directionDown,
                voiceCueText: "Slow the belt in \(secondsRemaining).",
                accentToken: .recoverAmber
            )
        case .stepReadyWarning(let nextTitle, let secondsRemaining):
            self.init(
                haptic: .subtleConfirmation,
                voiceCueText: "\(nextTitle) in \(secondsRemaining).",
                accentToken: .electricBlue
            )
        case .segmentTransition(_, let toTitle, let toDurationMinutes, let hrCeilingBPM):
            let durationPart: String = {
                guard toDurationMinutes > 0 else { return "" }
                let unit = (toDurationMinutes == 1) ? "minute" : "minutes"
                return ", \(toDurationMinutes) \(unit)"
            }()
            let hrPart: String = {
                guard let hrCeilingBPM, hrCeilingBPM > 0 else { return "" }
                return ", heart rate under \(hrCeilingBPM)"
            }()
            self.init(
                haptic: .success,
                voiceCueText: "\(toTitle)\(durationPart)\(hrPart).",
                accentToken: hrCeilingBPM != nil ? .electricBlue : .vibrantGreen
            )
        case .sessionPlanComplete(let title):
            self.init(
                haptic: .success,
                voiceCueText: "\(title) complete.",
                accentToken: .electricBlue
            )
        }
    }

    public init(for event: PacingEvent) {
        self.init(for: event, useMetricSystem: true)
    }
}

extension PacingEvent {
    /// Deterministic unit-aware feedback specification (haptic, voice cue, accent token) for this event.
    public func feedbackSpec(useMetricSystem: Bool) -> PacingEventFeedbackSpec {
        PacingEventFeedbackSpec(for: self, useMetricSystem: useMetricSystem)
    }

    /// Deterministic feedback specification (haptic, voice cue, accent token) for this event.
    public var feedbackSpec: PacingEventFeedbackSpec {
        feedbackSpec(useMetricSystem: true)
    }
}

// MARK: - Display State

/// Backward-compatible alias for pure pacing display state snapshot.
public typealias AdaptivePacingDisplayState = PacingDisplayState

/// Pure, pre-rendered snapshot for hollow watchOS and iOS views.
///
/// Contains all formatted strings and presentation tokens so views perform zero inline arithmetic.
public struct PacingDisplayState: Sendable, Equatable {
    public let state: PacingState
    public let targetPaceSecondsPerKm: Int?
    public let filteredPaceSecondsPerKm: Int?
    public let filteredHeartRateBPM: Int?
    public let deviation: PaceDeviation
    public let refractorySecondsRemaining: Int
    public let lastReason: PacingReason?
    public let adjustmentsEnabled: Bool

    // Cadence
    public let filteredCadenceSPM: Int?
    public let filteredCadenceFormatted: String
    public let targetCadenceSPM: Int?
    public let targetCadenceFormatted: String

    // Precomputed presentation helpers (Zero leaked view math)
    public let targetPaceFormatted: String
    public let filteredPaceFormatted: String
    public let filteredHeartRateFormatted: String
    public let deviationTitle: String
    public let calibrationProgress: Double?
    public let calibrationProgressFormatted: String
    public let refractoryProgress: Double

    // Watch Companion Dynamic Gauge & Biometrics
    public let isCalibrating: Bool
    public let elapsedTimeFormatted: String
    public let paceGaugeNormalizedPosition: Double
    public let targetBandLowerNormalized: Double
    public let targetBandUpperNormalized: Double
    public let biometricStatusToken: PacingAccentToken
    public let biometricStatusLabel: String
    public let activeBlockBadge: String?
    public let activeBlockRemainingFormatted: String?
    public let activeTactileCue: ActiveTactileCue?
    public let totalDistanceMeters: Double?

    // Prescribed Session Segment Fields
    public let segmentTitle: String?
    public let segmentRemainingFormatted: String?
    public let segmentRemainingSeconds: Int?
    public let segmentIndexLabel: String?
    public let nextSegmentLabel: String?
    public let hrZoneSubtitle: String?
    public let bannerText: String?
    public let activeStepLabel: String?
    public let activeStepRemainingSeconds: Int?
    public let activeStepRemainingFormatted: String?
    public let activeTargetCadenceSPM: Int?

    public var tactileNudgeStatusLabel: String? {
        activeTactileCue?.stepLabel
    }

    public init(
        state: PacingState,
        targetPaceSecondsPerKm: Int?,
        filteredPaceSecondsPerKm: Int?,
        filteredHeartRateBPM: Int?,
        deviation: PaceDeviation,
        refractorySecondsRemaining: Int,
        lastReason: PacingReason?,
        adjustmentsEnabled: Bool,
        targetPaceFormatted: String,
        filteredPaceFormatted: String,
        filteredHeartRateFormatted: String,
        deviationTitle: String,
        calibrationProgress: Double?,
        calibrationProgressFormatted: String,
        refractoryProgress: Double,
        filteredCadenceSPM: Int? = nil,
        filteredCadenceFormatted: String = "--",
        targetCadenceSPM: Int? = nil,
        targetCadenceFormatted: String = "--",
        isCalibrating: Bool = false,
        elapsedTimeFormatted: String = "0:00",
        paceGaugeNormalizedPosition: Double = 0.5,
        targetBandLowerNormalized: Double = 0.42,
        targetBandUpperNormalized: Double = 0.58,
        biometricStatusToken: PacingAccentToken = .neutral,
        biometricStatusLabel: String = "",
        activeBlockBadge: String? = nil,
        activeBlockRemainingFormatted: String? = nil,
        activeTactileCue: ActiveTactileCue? = nil,
        totalDistanceMeters: Double? = nil,
        segmentTitle: String? = nil,
        segmentRemainingFormatted: String? = nil,
        segmentRemainingSeconds: Int? = nil,
        segmentIndexLabel: String? = nil,
        nextSegmentLabel: String? = nil,
        hrZoneSubtitle: String? = nil,
        bannerText: String? = nil,
        activeStepLabel: String? = nil,
        activeStepRemainingSeconds: Int? = nil,
        activeStepRemainingFormatted: String? = nil,
        activeTargetCadenceSPM: Int? = nil
    ) {
        self.state = state
        self.targetPaceSecondsPerKm = targetPaceSecondsPerKm
        self.filteredPaceSecondsPerKm = filteredPaceSecondsPerKm
        self.filteredHeartRateBPM = filteredHeartRateBPM
        self.deviation = deviation
        self.refractorySecondsRemaining = refractorySecondsRemaining
        self.lastReason = lastReason
        self.adjustmentsEnabled = adjustmentsEnabled
        self.targetPaceFormatted = targetPaceFormatted
        self.filteredPaceFormatted = filteredPaceFormatted
        self.filteredHeartRateFormatted = filteredHeartRateFormatted
        self.deviationTitle = deviationTitle
        self.calibrationProgress = calibrationProgress
        self.calibrationProgressFormatted = calibrationProgressFormatted
        self.refractoryProgress = refractoryProgress
        self.filteredCadenceSPM = filteredCadenceSPM
        self.filteredCadenceFormatted = filteredCadenceFormatted
        self.targetCadenceSPM = targetCadenceSPM
        self.targetCadenceFormatted = targetCadenceFormatted
        self.isCalibrating = isCalibrating
        self.elapsedTimeFormatted = elapsedTimeFormatted
        self.paceGaugeNormalizedPosition = paceGaugeNormalizedPosition
        self.targetBandLowerNormalized = targetBandLowerNormalized
        self.targetBandUpperNormalized = targetBandUpperNormalized
        self.biometricStatusToken = biometricStatusToken
        self.biometricStatusLabel = biometricStatusLabel
        self.activeBlockBadge = activeBlockBadge
        self.activeBlockRemainingFormatted = activeBlockRemainingFormatted
        self.activeTactileCue = activeTactileCue
        self.totalDistanceMeters = totalDistanceMeters
        self.segmentTitle = segmentTitle
        self.segmentRemainingFormatted = segmentRemainingFormatted
        self.segmentRemainingSeconds = segmentRemainingSeconds
        self.segmentIndexLabel = segmentIndexLabel
        self.nextSegmentLabel = nextSegmentLabel
        self.hrZoneSubtitle = hrZoneSubtitle
        self.bannerText = bannerText
        self.activeStepLabel = activeStepLabel
        self.activeStepRemainingSeconds = activeStepRemainingSeconds
        self.activeStepRemainingFormatted = activeStepRemainingFormatted
        self.activeTargetCadenceSPM = activeTargetCadenceSPM
    }
}

// MARK: - PacingDisplayState Presentation Extensions

extension PacingDisplayState {
    /// User-facing descriptive state title.
    public var stateTitle: String {
        switch state {
        case .calibrating:
            return "Calibrating"
        case .tracking:
            return adjustmentsEnabled ? "Adaptive Pacing" : "Monitor Only"
        case .surge:
            return "Surge"
        case .recover:
            return "Recover"
        }
    }

    /// Formatted refractory countdown string (e.g. "1:30", or empty if not in refractory).
    public var refractoryCountdownFormatted: String {
        guard refractorySecondsRemaining > 0 else { return "" }
        return AdaptivePacingCore.formatMinutesSeconds(refractorySecondsRemaining)
    }

    /// Active presentation accent token bound to the current pacing state and causal reason.
    public var accentToken: PacingAccentToken {
        switch state {
        case .calibrating, .tracking:
            return .neutral
        case .surge:
            return .electricBlue
        case .recover:
            switch lastReason {
            case .formBreakdown:
                return .vibrantGreen
            case .efficiencyDrift, .heartRateCeiling, .compound, .reservesAvailable, .none:
                return .neonPink
            }
        }
    }

    // MARK: - Unit-Aware Pace Formatting

    private func formatPaceValue(
        _ secondsPerKm: Int?,
        useMetric: Bool,
        includeUnit: Bool
    ) -> String {
        guard let secondsPerKm, secondsPerKm > 0 else { return "--:--" }
        let displaySeconds: Int = useMetric
            ? secondsPerKm
            : Int((Double(secondsPerKm) * 1.609344).rounded())
        let minutes = displaySeconds / 60
        let seconds = displaySeconds % 60
        if includeUnit {
            let unit = useMetric ? "/km" : "/mi"
            return String(format: "%d:%02d %@", minutes, seconds, unit)
        } else {
            return String(format: "%d:%02d", minutes, seconds)
        }
    }

    /// Formats the current filtered pace in metric (`/km`) or imperial (`/mi`).
    ///
    /// - Parameter useMetric: When `true`, formats seconds per kilometer; when `false`, converts to seconds per mile.
    /// - Returns: Pre-formatted pace string such as `"5:02 /km"`, `"8:06 /mi"`, or `"--:--"`.
    public func filteredPaceFormatted(useMetric: Bool) -> String {
        formatPaceValue(filteredPaceSecondsPerKm, useMetric: useMetric, includeUnit: true)
    }

    /// Formats the active target pace in metric (`/km`) or imperial (`/mi`).
    ///
    /// - Parameter useMetric: When `true`, formats seconds per kilometer; when `false`, converts to seconds per mile.
    /// - Returns: Pre-formatted pace string such as `"5:00 /km"`, `"8:03 /mi"`, or `"--:--"`.
    public func targetPaceFormatted(useMetric: Bool) -> String {
        formatPaceValue(targetPaceSecondsPerKm, useMetric: useMetric, includeUnit: true)
    }

    /// Pure compact representation of current filtered pace (e.g. "5:02" or "--:--") in metric or imperial.
    ///
    /// - Parameter useMetric: When `true`, formats in metric; when `false`, converts to imperial.
    /// - Returns: Compact pace string such as `"5:02"` or `"--:--"`.
    public func compactFilteredPaceValue(useMetric: Bool) -> String {
        formatPaceValue(filteredPaceSecondsPerKm, useMetric: useMetric, includeUnit: false)
    }

    /// Pure compact representation of current target pace (e.g. "5:00" or "--:--") in metric or imperial.
    ///
    /// - Parameter useMetric: When `true`, formats in metric; when `false`, converts to imperial.
    /// - Returns: Compact pace string such as `"5:00"` or `"--:--"`.
    public func compactTargetPaceValue(useMetric: Bool) -> String {
        formatPaceValue(targetPaceSecondsPerKm, useMetric: useMetric, includeUnit: false)
    }

    /// Uppercase pace unit suffix (`"/KM"` when metric, `"/MI"` when imperial) for secondary label rendering.
    public func paceUnitLabel(useMetric: Bool) -> String {
        useMetric ? "/KM" : "/MI"
    }

    // MARK: - Compact Metrics

    private func formatCompactPace(_ seconds: Int?) -> String {
        formatPaceValue(seconds, useMetric: true, includeUnit: false)
    }

    /// Pure compact representation of current filtered pace (e.g. "5:02" or "--:--").
    public var compactFilteredPaceValue: String {
        compactFilteredPaceValue(useMetric: true)
    }

    /// Pure compact representation of current target pace (e.g. "5:00" or "--:--").
    public var compactTargetPaceValue: String {
        compactTargetPaceValue(useMetric: true)
    }

    /// Pure compact representation of current filtered heart rate (e.g. "148" or "--").
    public var compactHeartRateValue: String {
        filteredHeartRateBPM.map { "\($0)" } ?? "--"
    }

    /// Pure compact representation of current filtered cadence (e.g. "172" or "--").
    public var compactCadenceValue: String {
        filteredCadenceSPM.map { "\($0)" } ?? "--"
    }

    // MARK: - Split Progress & Bezel Geometry

    /// Fraction of current split (kilometer or mile) completed based on distance, or calibration progress.
    ///
    /// - Parameter useMetric: When `true`, progress is measured toward 1,000 meters; when `false`, toward 1 mile (1,609.344 meters).
    /// - Returns: Progress value clamped to `0.0...1.0`.
    public func splitProgressFraction(useMetric: Bool) -> Double {
        if let distance = totalDistanceMeters, distance > 0.0 {
            let unitMeters = useMetric ? 1000.0 : 1609.344
            let remainder = distance.truncatingRemainder(dividingBy: unitMeters)
            return min(1.0, max(0.0, remainder / unitMeters))
        } else if isCalibrating, let cal = calibrationProgress {
            return min(1.0, max(0.0, cal))
        } else {
            return 0.0
        }
    }

    /// Computes the clockwise (x, y) coordinates along a rounded-rectangular bezel perimeter.
    ///
    /// - Parameters:
    ///   - progress: Fraction of the lap or interval completed in the range `0.0...1.0`. Starts at 12 o'clock.
    ///   - width: Total bezel container width.
    ///   - height: Total bezel container height.
    ///   - cornerRadius: Corner radius of the rounded bezel outline.
    ///   - inset: Inset distance from the outer boundary.
    /// - Returns: Absolute (x, y) coordinates for rendering a progress indicator or bead along the bezel.
    public static func bezelPerimeterPoint(
        progress: Double,
        width: Double,
        height: Double,
        cornerRadius: Double = 38.0,
        inset: Double = 2.5
    ) -> (x: Double, y: Double) {
        let clamped = min(1.0, max(0.0, progress))
        let bounds = BezelBounds(width: width, height: height, cornerRadius: cornerRadius, inset: inset)

        let segments = buildBezelSegments(bounds: bounds)
        let totalLength = segments.reduce(0.0) { $0 + $1.length }
        guard totalLength > 0.0 else { return (bounds.midX, bounds.minY) }

        var targetDistance = clamped * totalLength
        for segment in segments {
            if targetDistance <= segment.length {
                let frac = segment.length > 0 ? (targetDistance / segment.length) : 0.0
                return segment.point(fraction: frac)
            }
            targetDistance -= segment.length
        }

        return segments.last?.point(fraction: 1.0) ?? (bounds.midX, bounds.minY)
    }

    private static func buildBezelSegments(bounds: BezelBounds) -> [BezelSegment] {
        let r = bounds.radius
        let halfTopLen = max(0.0, (bounds.maxX - r) - bounds.midX)
        let arcLen = 0.5 * .pi * r
        let sideLen = max(0.0, (bounds.maxY - r) - (bounds.minY + r))
        let bottomLen = max(0.0, (bounds.maxX - r) - (bounds.minX + r))

        return [
            .line(x1: bounds.midX, y1: bounds.minY, x2: bounds.maxX - r, y2: bounds.minY, length: halfTopLen),
            .arc(cx: bounds.maxX - r, cy: bounds.minY + r, r: r, startAngle: -.pi * 0.5, endAngle: 0.0, length: arcLen),
            .line(x1: bounds.maxX, y1: bounds.minY + r, x2: bounds.maxX, y2: bounds.maxY - r, length: sideLen),
            .arc(cx: bounds.maxX - r, cy: bounds.maxY - r, r: r, startAngle: 0.0, endAngle: .pi * 0.5, length: arcLen),
            .line(x1: bounds.maxX - r, y1: bounds.maxY, x2: bounds.minX + r, y2: bounds.maxY, length: bottomLen),
            .arc(cx: bounds.minX + r, cy: bounds.maxY - r, r: r, startAngle: .pi * 0.5, endAngle: .pi, length: arcLen),
            .line(x1: bounds.minX, y1: bounds.maxY - r, x2: bounds.minX, y2: bounds.minY + r, length: sideLen),
            .arc(cx: bounds.minX + r, cy: bounds.minY + r, r: r, startAngle: .pi, endAngle: 1.5 * .pi, length: arcLen),
            .line(x1: bounds.minX + r, y1: bounds.minY, x2: bounds.midX, y2: bounds.minY, length: halfTopLen)
        ]
    }

    /// Creates an initial ready-to-render display state prior to receiving any telemetry ticks.
    public static func initial(
        targetPaceSecondsPerKm: Int? = nil,
        adjustmentsEnabled: Bool = true,
        targetCadenceSPM: Int? = nil,
        sessionPlan: SessionPlan? = nil
    ) -> PacingDisplayState {
        if let plan = sessionPlan, let first = plan.segments.first {
            let firstStep = (first.steps.first?.durationSeconds ?? 0) > 0 ? first.steps.first : nil
            let firstStepCadence = firstStep?.targetCadenceSPM
            let resolvedCadence = first.steps.isEmpty ? first.targetCadenceSPM : firstStepCadence
            let activeStepLabel = firstStep?.label
            let activeStepRemainingSeconds = firstStep?.durationSeconds
            let activeStepRemainingFormatted = firstStep.map { AdaptivePacingCore.formatMinutesSeconds($0.durationSeconds) }
            let activeTargetCadence = firstStep != nil ? firstStep?.targetCadenceSPM : resolvedCadence
            let resolvedPace = AdaptivePacingCore.resolvePaceTargetSecondsPerKm(
                for: first,
                fallbackPace: targetPaceSecondsPerKm
            )
            let targetFormatted: String = {
                guard let seconds = resolvedPace, seconds > 0 else { return "--:--" }
                return "\(AdaptivePacingCore.formatMinutesSeconds(seconds)) /km"
            }()
            let targetCadFormatted = resolvedCadence.map { "\($0) SPM" } ?? "--"
            let nextLabel: String? = {
                guard plan.segments.count > 1 else { return nil }
                let next = plan.segments[1]
                let dur = SessionPlanCore.formatCompactDuration(seconds: next.durationSeconds)
                return dur.isEmpty ? "Next: \(next.title)" : "Next: \(next.title) · \(dur)"
            }()
            return PacingDisplayState(
                state: .tracking,
                targetPaceSecondsPerKm: resolvedPace,
                filteredPaceSecondsPerKm: nil,
                filteredHeartRateBPM: nil,
                deviation: .unknown,
                refractorySecondsRemaining: 0,
                lastReason: nil,
                adjustmentsEnabled: adjustmentsEnabled,
                targetPaceFormatted: targetFormatted,
                filteredPaceFormatted: "--:--",
                filteredHeartRateFormatted: "--",
                deviationTitle: "--",
                calibrationProgress: nil,
                calibrationProgressFormatted: "--",
                refractoryProgress: 0.0,
                filteredCadenceSPM: nil,
                filteredCadenceFormatted: "--",
                targetCadenceSPM: resolvedCadence,
                targetCadenceFormatted: targetCadFormatted,
                isCalibrating: false,
                elapsedTimeFormatted: "0:00",
                paceGaugeNormalizedPosition: 0.5,
                targetBandLowerNormalized: 0.42,
                targetBandUpperNormalized: 0.58,
                biometricStatusToken: .electricBlue,
                biometricStatusLabel: "Locked In",
                segmentTitle: first.title,
                segmentRemainingFormatted: AdaptivePacingCore.formatMinutesSeconds(first.durationSeconds),
                segmentRemainingSeconds: first.durationSeconds,
                segmentIndexLabel: "1/\(plan.segments.count)",
                nextSegmentLabel: nextLabel,
                hrZoneSubtitle: AdaptivePacingCore.formatHRZoneSubtitle(for: first),
                bannerText: nil,
                activeStepLabel: activeStepLabel,
                activeStepRemainingSeconds: activeStepRemainingSeconds,
                activeStepRemainingFormatted: activeStepRemainingFormatted,
                activeTargetCadenceSPM: activeTargetCadence
            )
        }

        let targetFormatted: String = {
            guard let seconds = targetPaceSecondsPerKm, seconds > 0 else { return "--:--" }
            return "\(AdaptivePacingCore.formatMinutesSeconds(seconds)) /km"
        }()

        let targetCadFormatted = targetCadenceSPM.map { "\($0) SPM" } ?? "--"

        return PacingDisplayState(
            state: .calibrating(progress: 0.0),
            targetPaceSecondsPerKm: targetPaceSecondsPerKm,
            filteredPaceSecondsPerKm: nil,
            filteredHeartRateBPM: nil,
            deviation: .unknown,
            refractorySecondsRemaining: 0,
            lastReason: nil,
            adjustmentsEnabled: adjustmentsEnabled,
            targetPaceFormatted: targetFormatted,
            filteredPaceFormatted: "--:--",
            filteredHeartRateFormatted: "--",
            deviationTitle: "--",
            calibrationProgress: 0.0,
            calibrationProgressFormatted: "0%",
            refractoryProgress: 0.0,
            filteredCadenceSPM: nil,
            filteredCadenceFormatted: "--",
            targetCadenceSPM: targetCadenceSPM,
            targetCadenceFormatted: targetCadFormatted,
            isCalibrating: true,
            elapsedTimeFormatted: "0:00",
            paceGaugeNormalizedPosition: 0.5,
            targetBandLowerNormalized: 0.42,
            targetBandUpperNormalized: 0.58,
            biometricStatusToken: .calibratingBlue,
            biometricStatusLabel: "Calibrating"
        )
    }
}

// MARK: - AdaptivePacingCore Display State Builder Extension

extension AdaptivePacingCore {
    internal func buildDisplayState(
        speedEstimate: Double?,
        hrEstimate: Double?,
        shortSpeedMean: Double?,
        resolvedCadenceSPM: Int?
    ) -> PacingDisplayState {
        let filteredPace: Int? = {
            if let shortSpeed = shortSpeedMean, shortSpeed > 0 {
                return Int((1000.0 / shortSpeed).rounded())
            }
            if let current = speedEstimate, current > 0 {
                return Int((1000.0 / current).rounded())
            }
            return nil
        }()

        let filteredCadence: Int? = resolvedCadenceSPM

        let filteredHR: Int? = hrEstimate.map { Int($0.rounded()) }
        let deviation = evaluateDeviation(target: currentTargetPaceSecondsPerKm, current: filteredPace)

        let calProgress: Double? = {
            if case .calibrating(let p) = state { return p }
            return nil
        }()

        let calProgressStr: String = {
            if let p = calProgress {
                return "\(Int((p * 100.0).rounded()))%"
            }
            return "--"
        }()

        let refractoryProg: Double = {
            guard configuration.refractoryDurationSeconds > 0 else { return 0.0 }
            return Double(refractorySecondsRemaining) / configuration.refractoryDurationSeconds
        }()

        let filteredCadFormatted: String = filteredCadence.map { "\($0) SPM" } ?? "--"
        let targetCadFormatted: String = currentTargetCadenceSPM.map { "\($0) SPM" } ?? "--"

        let isCalibrating: Bool = {
            if case .calibrating = state { return true }
            return false
        }()

        let elapsedSecs = ringBuffer.latestTick?.elapsedSeconds ?? 0.0
        let totalElapsedSeconds = max(0, Int(elapsedSecs.rounded()))
        let elapsedMinutes = totalElapsedSeconds / 60
        let elapsedRemainingSeconds = totalElapsedSeconds % 60
        let elapsedHours = elapsedMinutes / 60
        let secsStr = elapsedRemainingSeconds < 10 ? "0\(elapsedRemainingSeconds)" : "\(elapsedRemainingSeconds)"
        let elapsedTimeFormatted: String
        if elapsedHours > 0 {
            let minsRem = elapsedMinutes % 60
            let minsStr = minsRem < 10 ? "0\(minsRem)" : "\(minsRem)"
            elapsedTimeFormatted = "\(elapsedHours):\(minsStr):\(secsStr)"
        } else {
            elapsedTimeFormatted = "\(elapsedMinutes):\(secsStr)"
        }

        let gaugePosition: Double = {
            guard let target = currentTargetPaceSecondsPerKm, target > 0,
                  let current = filteredPace, current > 0 else {
                return 0.5
            }
            let delta = Double(target - current)
            let halfSpan = Double(target) * 0.25
            let normalized = 0.5 + (delta / (halfSpan * 2.0))
            return min(1.0, max(0.0, normalized))
        }()

        let (lowerBand, upperBand): (Double, Double) = {
            guard let target = currentTargetPaceSecondsPerKm, target > 0 else {
                return (0.42, 0.58)
            }
            let tolerance = max(
                configuration.backOnTargetMinToleranceSecondsPerKm,
                Int((Double(target) * configuration.backOnTargetToleranceFraction).rounded())
            )
            let halfSpan = Double(target) * 0.25
            let offset = min(0.40, Double(tolerance) / (halfSpan * 2.0))
            return (0.5 - offset, 0.5 + offset)
        }()

        let bioToken: PacingAccentToken = {
            switch state {
            case .calibrating:
                return .calibratingBlue
            case .tracking:
                switch activeBlock.kind {
                case .cadenceReset, .cooldownFloor:
                    return .vibrantGreen
                case .thresholdSurge:
                    return .surgeTeal
                case .effortEase:
                    return .recoverAmber
                case .none:
                    return .electricBlue
                }
            case .surge:
                return .surgeTeal
            case .recover:
                return .recoverAmber
            }
        }()

        let bioLabel: String = {
            switch state {
            case .calibrating:
                return "Calibrating"
            case .tracking:
                switch activeBlock.kind {
                case .cadenceReset:
                    return "Cadence Reset"
                case .thresholdSurge:
                    return "Threshold Block"
                case .cooldownFloor:
                    return "Cooldown Floor"
                case .effortEase:
                    return "Protecting Zone"
                case .none:
                    return "Locked In"
                }
            case .surge:
                return "Surge"
            case .recover:
                return "Recover"
            }
        }()

        let prescribedFields = makePrescribedDisplayFields()

        return PacingDisplayState(
            state: state,
            targetPaceSecondsPerKm: currentTargetPaceSecondsPerKm,
            filteredPaceSecondsPerKm: filteredPace,
            filteredHeartRateBPM: filteredHR,
            deviation: deviation,
            refractorySecondsRemaining: refractorySecondsRemaining,
            lastReason: lastReason,
            adjustmentsEnabled: adjustmentsEnabled,
            targetPaceFormatted: formatPace(secondsPerKm: currentTargetPaceSecondsPerKm),
            filteredPaceFormatted: formatPace(secondsPerKm: filteredPace),
            filteredHeartRateFormatted: filteredHR.map { "\($0) BPM" } ?? "--",
            deviationTitle: Self.resolveDeviationTitle(
                for: deviation,
                location: location,
                state: state,
                activeBlock: activeBlock,
                isEasyPrescribedStep: isInEasyOrRecoveryPrescribedStep
            ),
            calibrationProgress: calProgress,
            calibrationProgressFormatted: calProgressStr,
            refractoryProgress: refractoryProg,
            filteredCadenceSPM: filteredCadence,
            filteredCadenceFormatted: filteredCadFormatted,
            targetCadenceSPM: currentTargetCadenceSPM,
            targetCadenceFormatted: targetCadFormatted,
            isCalibrating: isCalibrating,
            elapsedTimeFormatted: elapsedTimeFormatted,
            paceGaugeNormalizedPosition: gaugePosition,
            targetBandLowerNormalized: lowerBand,
            targetBandUpperNormalized: upperBand,
            biometricStatusToken: bioToken,
            biometricStatusLabel: bioLabel,
            activeBlockBadge: activeBlockBadgeTitle,
            activeBlockRemainingFormatted: activeBlock.remainingFormatted,
            activeTactileCue: metronomeRamp.activeCue,
            totalDistanceMeters: latestTotalDistanceMeters,
            segmentTitle: prescribedFields.segmentTitle,
            segmentRemainingFormatted: prescribedFields.segmentRemainingFormatted,
            segmentRemainingSeconds: prescribedFields.segmentRemainingSeconds,
            segmentIndexLabel: prescribedFields.segmentIndexLabel,
            nextSegmentLabel: prescribedFields.nextSegmentLabel,
            hrZoneSubtitle: prescribedFields.hrZoneSubtitle,
            bannerText: prescribedFields.bannerText,
            activeStepLabel: prescribedFields.activeStepLabel,
            activeStepRemainingSeconds: prescribedFields.activeStepRemainingSeconds,
            activeStepRemainingFormatted: prescribedFields.activeStepRemainingFormatted,
            activeTargetCadenceSPM: prescribedFields.activeTargetCadenceSPM
        )
    }

    /// Returns a display snapshot reflecting the current core state without ingesting a new tick.
    public func currentDisplayState() -> PacingDisplayState {
        let shortMeans = phaseScopedSpeedAndCadenceMeans()
        let resolvedCadenceSPM = Self.resolveCadenceSPM(
            shortCadenceMean: shortMeans.cadenceMean,
            latestTickCadenceSPM: ringBuffer.latestTick?.cadenceSPM
        )
        return buildDisplayState(
            speedEstimate: kalmanSpeed.currentEstimate,
            hrEstimate: kalmanHR.currentEstimate,
            shortSpeedMean: shortMeans.speedMean,
            resolvedCadenceSPM: resolvedCadenceSPM
        )
    }

    private func formatPace(secondsPerKm: Int?) -> String {
        guard let seconds = secondsPerKm, seconds > 0 else { return "--:--" }
        return "\(AdaptivePacingCore.formatMinutesSeconds(seconds)) /km"
    }

    /// Resolves live pace-deviation badge text, suppressing speed deviation warnings indoors,
    /// during active `.recover` protection, `.effortEase` / `.cooldownFloor` blocks, and easy/recovery steps.
    internal static func resolveDeviationTitle(
        for deviation: PaceDeviation,
        location: PacingLocation,
        state: PacingState,
        activeBlock: AdaptiveBlockState,
        isEasyPrescribedStep: Bool = false
    ) -> String {
        if location == .indoor
            || state == .recover
            || activeBlock.kind == .effortEase
            || activeBlock.kind == .cooldownFloor
            || isEasyPrescribedStep {
            return ""
        }
        switch deviation {
        case .onTarget: return "On Target"
        case .tooFast: return "Too Fast"
        case .tooSlow: return "Too Slow"
        case .unknown: return "--"
        }
    }
}

// MARK: - Bezel Perimeter Modeling

private struct BezelBounds {
    let minX: Double
    let maxX: Double
    let minY: Double
    let maxY: Double
    let midX: Double
    let radius: Double

    init(width: Double, height: Double, cornerRadius: Double, inset: Double) {
        let minX = inset
        let maxX = max(minX, width - inset)
        let minY = inset
        let maxY = max(minY, height - inset)
        let w = maxX - minX
        let h = maxY - minY
        self.minX = minX
        self.maxX = maxX
        self.minY = minY
        self.maxY = maxY
        self.midX = minX + w * 0.5
        self.radius = max(0.0, min(cornerRadius, min(w, h) * 0.5))
    }
}

private enum BezelSegment {
    case line(x1: Double, y1: Double, x2: Double, y2: Double, length: Double)
    case arc(cx: Double, cy: Double, r: Double, startAngle: Double, endAngle: Double, length: Double)

    var length: Double {
        switch self {
        case .line(_, _, _, _, let len): return len
        case .arc(_, _, _, _, _, let len): return len
        }
    }

    func point(fraction: Double) -> (x: Double, y: Double) {
        let clamped = min(1.0, max(0.0, fraction))
        switch self {
        case .line(let x1, let y1, let x2, let y2, _):
            return (x1 + clamped * (x2 - x1), y1 + clamped * (y2 - y1))
        case .arc(let cx, let cy, let r, let startAngle, let endAngle, _):
            let angle = startAngle + clamped * (endAngle - startAngle)
            return (cx + r * cos(angle), cy + r * sin(angle))
        }
    }
}
